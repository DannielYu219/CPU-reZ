#define _DARWIN_C_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include "FrequencyLine.h"
#include <grp.h>
#include <pwd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#define SOCKET_PATH "/var/run/local.cpu-rez.mac.admin.sock"

static int send_all(int fd, const char *text) {
    size_t left = strlen(text);
    while (left > 0) {
        ssize_t sent = send(fd, text, left, 0);
        if (sent <= 0) return -1;
        text += sent; left -= (size_t)sent;
    }
    return 0;
}

static int user_is_admin(uid_t uid) {
    struct passwd *account = getpwuid(uid);
    struct group *admin = getgrnam("admin");
    if (!account || !admin) return 0;
    for (char **member = admin->gr_mem; *member; ++member)
        if (strcmp(*member, account->pw_name) == 0) return 1;
    int groups[1024];
    int count = (int)(sizeof(groups) / sizeof(groups[0]));
    if (getgrouplist(account->pw_name, account->pw_gid, groups, &count) >= 0)
        for (int i = 0; i < count; ++i) if ((gid_t)groups[i] == admin->gr_gid) return 1;
    return 0;
}

// Watch the reader as well as the pipe. A quiet or unsupported sampler
// must not outlive the window or occupy the only service connection.
static void forward_frequencies(int client, int output) {
    struct pollfd fds[] = {{client, POLLIN, 0}, {output, POLLIN, 0}};
    char block[4096], line[1024];
    size_t used = 0;
    for (;;) {
        int rc = poll(fds, 2, 6000);
        if (rc < 0 && errno == EINTR) continue;
        if (rc <= 0 || fds[0].revents || !(fds[1].revents & POLLIN)) return;
        ssize_t n = read(output, block, sizeof block);
        if (n <= 0) return;
        for (ssize_t i = 0; i < n; i++) {
            if (used < sizeof line - 1) line[used++] = block[i];
            if (block[i] != '\n') continue;
            line[used] = '\0';
            if (line[used - 1] == '\n' && is_frequency_line(line) && send_all(client, line)) return;
            used = 0;
        }
    }
}

static void run_stream(int client) {
    int pipefd[2];
    if (pipe(pipefd) != 0) { send_all(client, "ERROR stream unavailable\n"); return; }
    pid_t child = fork();
    if (child == 0) {
        if (dup2(pipefd[1], STDOUT_FILENO) < 0) _exit(127);
        close(pipefd[0]); close(pipefd[1]);
        char *const args[] = {"/usr/bin/powermetrics", "-s", "cpu_power,gpu_power", "-i", "1000", "-b", "1", NULL};
        execv(args[0], args);
        _exit(127);
    }
    close(pipefd[1]);
    if (child < 0) { close(pipefd[0]); send_all(client, "ERROR stream unavailable\n"); return; }
    forward_frequencies(client, pipefd[0]);
    close(pipefd[0]);
    kill(child, SIGTERM);
    while (waitpid(child, NULL, 0) < 0 && errno == EINTR) {}
}

int main(void) {
    signal(SIGPIPE, SIG_IGN);
    struct stat existing;
    if (lstat(SOCKET_PATH, &existing) == 0) {
        if (!S_ISSOCK(existing.st_mode) || existing.st_uid != 0) return 3;
        unlink(SOCKET_PATH);
    }
    int server = socket(AF_UNIX, SOCK_STREAM, 0);
    if (server < 0 || fcntl(server, F_SETFD, FD_CLOEXEC) < 0) return 4;
    struct group *admin = getgrnam("admin");
    if (!admin) return 5;
    struct sockaddr_un address = {0}; address.sun_family = AF_UNIX;
    strlcpy(address.sun_path, SOCKET_PATH, sizeof(address.sun_path));
    if (bind(server, (struct sockaddr *)&address, sizeof(address)) != 0 ||
        chown(SOCKET_PATH, 0, admin->gr_gid) != 0 ||
        chmod(SOCKET_PATH, 0660) != 0 || listen(server, 8) != 0) {
        close(server); unlink(SOCKET_PATH); return 5;
    }
    for (;;) {
        int client = accept(server, NULL, NULL);
        if (client < 0) { if (errno == EINTR) continue; break; }
        struct timeval timeout = {.tv_sec = 5};
        if (fcntl(client, F_SETFD, FD_CLOEXEC) < 0 ||
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout) != 0 ||
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof timeout) != 0) {
            close(client); continue;
        }
        uid_t peer_uid; gid_t peer_gid;
        if (getpeereid(client, &peer_uid, &peer_gid) != 0 || !user_is_admin(peer_uid)) {
            send_all(client, "ERROR unauthorized\nEND\n"); close(client); continue;
        }
        static const char command[] = "stream\n";
        char request[sizeof(command) - 1];
        ssize_t count = recv(client, request, sizeof request, MSG_WAITALL);
        if (count == (ssize_t)sizeof request && memcmp(request, command, sizeof request) == 0)
            run_stream(client);
        else
            send_all(client, "ERROR invalid request\n");
        close(client);
    }
    close(server); unlink(SOCKET_PATH); return 0;
}

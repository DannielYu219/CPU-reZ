#pragma once
#include <ctype.h>
#include <strings.h>

static inline int is_frequency_line(const char *line) {
    static const char gpu[] = "GPU HW active frequency:";
    while (isblank((unsigned char)*line)) line++;
    if (strncasecmp(line, gpu, sizeof(gpu) - 1) == 0) return 1;
    if (strncasecmp(line, "CPU ", 4) != 0) return 0;
    line += 4;
    while (isblank((unsigned char)*line)) line++;
    if (!isdigit((unsigned char)*line)) return 0;
    while (isdigit((unsigned char)*line)) line++;
    if (!isblank((unsigned char)*line)) return 0;
    while (isblank((unsigned char)*line)) line++;
    static const char cpu[] = "frequency:";
    return strncasecmp(line, cpu, sizeof(cpu) - 1) == 0;
}

#include "cpuz_bench_neon.h"
#include <stdio.h>
#include <string.h>
#include <pthread.h>

static float table[4096];
static void *verify(void *arg) {
    const int thread = *(int *)arg;
    unsigned char scalar[64 * 8 * 4], neon[64 * 8 * 4];
    for (int i = 0; i < 50; i++) {
        float x = (float)(thread * 13 + i) * 0.03125f;
        float y = (float)(thread * 7 + i) * 0.015625f;
        cpuz_tile_rgba_scalar(table, scalar, 64, 8, 64 * 4, x, y, CPUZ_F_INV1024 * CPUZ_F_40);
        cpuz_tile_rgba_neon(table, neon, 64, 8, 64 * 4, x, y, CPUZ_F_INV1024 * CPUZ_F_40);
        if (memcmp(scalar, neon, sizeof scalar) != 0) return (void *)1;
    }
    return NULL;
}
int main(void) {
    cpuz_sin_table_init(table);
    pthread_t threads[4]; int ids[4] = {0, 1, 2, 3};
    for (int i = 0; i < 4; i++) if (pthread_create(&threads[i], NULL, verify, &ids[i])) return 2;
    for (int i = 0; i < 4; i++) { void *result; pthread_join(threads[i], &result); if (result) { puts("NEON MISMATCH"); return 1; } }
    puts("NEON: 200/200 scalar comparisons passed (4 threads x 50 tiles)");
    return 0;
}

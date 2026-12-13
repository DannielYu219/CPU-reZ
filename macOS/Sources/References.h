#pragma once
#include "cpuz_bench_ref.h"

// The upstream WoA list ends at Altra Max. Keep its indices stable even
// when a local copy of cpuz_bench_ref.h has extra, unrelated entries.
enum { REZ_WOA_COUNT = 13 };
_Static_assert(sizeof CPUZ_REFS / sizeof CPUZ_REFS[0] >= REZ_WOA_COUNT, "Incomplete WoA table");

// Windows CPU-Z 3.02.1, Bench 17.01.SSE. See BENCHMARK.md for provenance.
static const cpuz_ref_t REZ_X86_REFS[] = {
    {"Intel Core Ultra 7 270K Plus", 24, 865.0f, 18900.0f},
    {"Intel Core Ultra 9 285K", 24, 898.0f, 18855.0f},
    {"Intel Core i9-14900K", 32, 931.0f, 16700.0f},
    {"Intel Core i9-13900K", 32, 902.0f, 16680.0f},
    {"AMD Ryzen 9 7950X", 32, 767.0f, 15728.0f},
    {"AMD Ryzen 9 5950X", 32, 648.0f, 11906.0f},
    {"Intel Core i9-12900K", 24, 831.0f, 11440.0f},
    {"AMD Ryzen 9 3950X", 32, 530.0f, 10900.0f},
    {"Intel Core i5-14600K", 20, 868.0f, 10249.0f},
    {"Intel Core i9-7980XE", 36, 509.0f, 8899.0f},
    {"AMD Ryzen Threadripper 1950X", 32, 406.0f, 8696.0f},
    {"Intel Core Ultra 7 155H", 22, 740.0f, 8050.0f},
    {"Intel Core i9-10900K", 20, 582.0f, 7361.0f},
    {"Intel Core i9-10850K", 20, 557.0f, 7200.0f},
    {"Intel Core i9-11900K", 16, 695.0f, 6522.0f},
    {"AMD Ryzen 5 9600X", 12, 857.0f, 6497.0f},
    {"Intel Core i7-10700", 16, 568.0f, 5625.0f},
    {"AMD Ryzen 7 3700X", 16, 511.0f, 5433.0f},
    {"Intel Core i9-7900X", 20, 480.0f, 5416.0f},
    {"Intel Core i9-9900KF", 16, 543.0f, 5423.0f},
    {"Intel Core i7-6950X", 20, 430.0f, 5142.0f},
    {"AMD Ryzen 7 2700X", 16, 488.0f, 4935.0f},
    {"AMD Ryzen 7 1800X", 16, 400.0f, 4542.0f},
    {"AMD Ryzen 7 1700X", 16, 385.0f, 4271.0f},
    {"AMD Ryzen 7 1700", 16, 359.0f, 3905.0f},
    {"Intel Core i7-8700K", 12, 550.0f, 3701.0f},
    {"Intel Core i7-5960X", 16, 360.0f, 3518.0f},
    {"AMD Ryzen 5 1600", 12, 364.0f, 3108.0f},
    {"Intel Core i7-7700K", 8, 492.0f, 2648.0f},
    {"Intel Core i7-6700K", 8, 474.0f, 2377.0f},
    {"Intel Core i7-4790K", 8, 451.0f, 2301.0f},
    {"AMD FX-9590", 8, 266.0f, 1733.0f},
    {"Intel Core i7-2600K", 8, 345.0f, 1686.0f},
    {"AMD FX-8350", 8, 242.0f, 1566.0f},
    {"Intel Core i5-7600K", 4, 480.0f, 1837.0f},
    {"AMD A10-7850K", 4, 225.0f, 757.0f},
    {"Intel Core 2 Duo E8500", 2, 272.0f, 530.0f},
};

static inline int rez_reference_count(void) {
    return REZ_WOA_COUNT + (int)(sizeof REZ_X86_REFS / sizeof REZ_X86_REFS[0]);
}
static inline int rez_default_reference(void) { return CPUZ_REF_DEFAULT; }
static inline cpuz_ref_t rez_reference(int index) {
    if (index < 0 || index >= rez_reference_count()) index = CPUZ_REF_DEFAULT;
    return index < REZ_WOA_COUNT ? CPUZ_REFS[index] : REZ_X86_REFS[index - REZ_WOA_COUNT];
}

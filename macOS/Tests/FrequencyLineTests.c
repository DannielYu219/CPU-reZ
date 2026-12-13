#include "FrequencyLine.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(is_frequency_line(" GPU HW active frequency: 1398 MHz\n"));
    assert(is_frequency_line("CPU 12   frequency: 0 MHz\n"));
    assert(!is_frequency_line("GPU HW active residency: 0%\n"));
    assert(!is_frequency_line("CPU power: 1 mW\n"));
    assert(!is_frequency_line("CPU cluster frequency: 1500 MHz\n"));
    puts("Frequency line filters passed");
    return 0;
}

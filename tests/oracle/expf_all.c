#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
/* the library's C unit against the native expf, bits and errno, on the 2^26
   inputs of shard argv[1], 0 to 63: the first differing inputs, then the
   counts of inputs and of those differing. native only */
#define expf unit_expf
#include "../../frontend/lib/mathf.c"
#undef expf

int main(int argc, char **argv) {
    uint32_t top = argc > 1 ? (uint32_t)atoi(argv[1]) : 0;
    unsigned long n = 0, bad = 0;
    for (uint32_t i = 0; i < 1u << 26; i++) {
        union __lib_castf x;
        x.__lib_i = top << 26 | i;
        volatile float v = x.__lib_f;
        errno = 0;
        uint32_t want = __lib_bitsf(expf(v));
        int e = errno;
        errno = 0;
        uint32_t got = __lib_bitsf(unit_expf(v));
        int g = errno;
        n++;
        if ((got != want || g != e) && bad++ < 5)
            printf("%08x: unit %08x %d, native %08x %d\n", x.__lib_i, got, g, want, e);
    }
    printf("%lu %lu\n", n, bad);
    return 0;
}

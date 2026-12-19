/* mirrors Public-Tests/B01_organic/bitwriter_add_lib/runner/src/main.rs */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lib.h"

static long long rd_int(void) {
    long long x;
    if (scanf("%lld", &x) != 1) exit(2);
    return x;
}

static unsigned long long rd_uint(void) {
    unsigned long long x;
    if (scanf("%llu", &x) != 1) exit(2);
    return x;
}

int main(void) {
    unsigned long s_s_val;
    s_s_val = (unsigned long)rd_uint();
    unsigned int s_s_bits;
    s_s_bits = (unsigned int)rd_uint();
    unsigned int s_s_tot;
    s_s_tot = (unsigned int)rd_uint();
    unsigned int s_bits;
    s_bits = (unsigned int)rd_uint();
    unsigned long s_val;
    s_val = (unsigned long)rd_uint();
    int s_returns;
    s_returns = (int)rd_int();
    /* the buffer, one int */
    int z = 0;
    tflac_bitwriter l_s;
    l_s.val = s_s_val;
    l_s.bits = s_s_bits;
    l_s.pos = 0;
    l_s.len = 0;
    l_s.tot = s_s_tot;
    l_s.buffer = (tflac_u8 *)&z;
    s_returns = bitwriter_add(&l_s, s_bits, s_val);
    s_s_val = l_s.val;
    s_s_bits = l_s.bits;
    s_s_tot = l_s.tot;
    printf("== state\n");
    printf("%llu", (unsigned long long)s_s_val);
    printf("\n");
    printf("%llu", (unsigned long long)s_s_bits);
    printf("\n");
    printf("%llu", (unsigned long long)s_s_tot);
    printf("\n");
    printf("%llu", (unsigned long long)s_bits);
    printf("\n");
    printf("%llu", (unsigned long long)s_val);
    printf("\n");
    printf("%lld", (long long)s_returns);
    printf("\n");
    return 0;
}

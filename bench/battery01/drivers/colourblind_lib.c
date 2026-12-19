/* mirrors Public-Tests/B01_organic/colourblind_lib/runner/src/main.rs */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lib.h"

static unsigned long long rd_uint(void) {
    unsigned long long x;
    if (scanf("%llu", &x) != 1) exit(2);
    return x;
}

static unsigned long long rd_hex(void) {
    unsigned long long x;
    if (scanf("%llx", &x) != 1) exit(2);
    return x;
}

static void rd_f32(float *p) {
    unsigned int b = (unsigned int)rd_hex();
    memcpy(p, &b, sizeof b);
}

static void wr_f32(const float *p) {
    unsigned int b;
    memcpy(&b, p, sizeof b);
    printf("%08x", b);
}

int main(void) {
    cb_impairment s_impairment;
    s_impairment = (cb_impairment)rd_uint();
    float s_r;
    rd_f32(&s_r);
    float s_g;
    rd_f32(&s_g);
    float s_b;
    rd_f32(&s_b);
    colourblind(s_impairment, &s_r, &s_g, &s_b);
    printf("== state\n");
    printf("%llu", (unsigned long long)s_impairment);
    printf("\n");
    wr_f32(&s_r);
    printf("\n");
    wr_f32(&s_g);
    printf("\n");
    wr_f32(&s_b);
    printf("\n");
    return 0;
}

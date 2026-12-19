/* mirrors Public-Tests/B01_organic/collided_lib/runner/src/main.rs */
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

/* a shape, read as a circle or a box */
static void rd_shape(float *p) {
    for (size_t i = 0; i < 4; i++) rd_f32(&p[i]);
}

static void wr_shape(const float *p) {
    for (size_t i = 0; i < 4; i++) {
        if (i) printf(" ");
        wr_f32(&p[i]);
    }
}

int main(void) {
    float s_a[4];
    rd_shape(s_a);
    unsigned int s_type_a;
    s_type_a = (unsigned int)rd_uint();
    float s_b[4];
    rd_shape(s_b);
    unsigned int s_type_b;
    s_type_b = (unsigned int)rd_uint();
    int s_returns;
    s_returns = (int)rd_int();
    s_returns = collided(s_a, (C2_TYPE)s_type_a, s_b, (C2_TYPE)s_type_b);
    printf("== state\n");
    wr_shape(s_a);
    printf("\n");
    printf("%llu", (unsigned long long)s_type_a);
    printf("\n");
    wr_shape(s_b);
    printf("\n");
    printf("%llu", (unsigned long long)s_type_b);
    printf("\n");
    printf("%lld", (long long)s_returns);
    printf("\n");
    return 0;
}

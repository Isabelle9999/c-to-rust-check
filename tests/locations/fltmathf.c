/* math.h's exact functions in float (C11 7.12.7, 7.12.9, 7.12.10, 7.12.13),
   run by runFltMathf: c prints one of them on operands given by their bits */
#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static float set(unsigned u) {
    float x;
    memcpy(&x, &u, sizeof x);
    return x;
}

/* the result's bits, errno */
int c(int op, unsigned a, unsigned b, unsigned d) {
    float x = set(a), y = set(b), z = set(d), r = 0;
    unsigned u;
    errno = 0;
    switch (op) {
    case 0: r = fabsf(x); break;
    case 1: r = sqrtf(x); break;
    case 2: r = floorf(x); break;
    case 3: r = ceilf(x); break;
    case 4: r = truncf(x); break;
    case 5: r = roundf(x); break;
    case 6: r = fmodf(x, y); break;
    case 7: r = fmaf(x, y, z); break;
    }
    int n = errno;
    memcpy(&u, &r, sizeof u);
    return printf("%08x %d\n", u, n);
}

static float apply(float (*g)(float), float x) {
    return g(x);
}

int f(int k) {
    /* a double and an int argument, converted by the prototype: 2^24 + 1 is
       no float */
    if (k == 0) {
        double a = 2.25, b = 16777217;
        return (int)(sqrtf(a) * 100) + (floorf(b) == 16777216.0f);
    }
    if (k == 1) {
        int i = -7;
        return (int)fmodf(i, 4) * 100 + (int)fmaf(i, i, 1.5);
    }
    /* through pointers */
    if (k == 2) {
        float (*p)(float) = floorf;
        float (*t[])(float) = {ceilf, truncf, &roundf};
        int r = (int)p(-1.5f);
        for (int i = 0; i < 3; i++)
            r = r * 10 + (int)t[i](-1.5f);
        return r;
    }
    if (k == 3) {
        float (*p)(float, float, float) = fmaf;
        float (*q)(float, float) = fmodf;
        return (int)p(2, 3, 4) * 100 + (int)q(17, 5) * 10 + (int)apply(fabsf, -3);
    }
    /* errno as found, then set, through a pointer too */
    if (k == 4) {
        errno = 5;
        float s = sqrtf(4) + fmodf(7, 2) + fmaf(1e30f, 1e30f, 1) + floorf(-0.0f);
        int a = errno;
        s = apply(sqrtf, -s);
        return a * 100 + errno + (s != s);
    }
    /* nested, an operand of each other */
    if (k == 5)
        return (int)roundf(sqrtf(fabsf(floorf(-99.5f))) * ceilf(0.25f));
    return -1;
}

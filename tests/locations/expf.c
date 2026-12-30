/* math.h's expf (C11 7.12.6.1), a C unit of the library, run by runExpf: c
   prints it on an operand given by its bits */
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
int c(unsigned a) {
    unsigned u;
    errno = 0;
    float r = expf(set(a));
    int n = errno;
    memcpy(&u, &r, sizeof u);
    return printf("%08x %d\n", u, n);
}

static float apply(float (*g)(float), float x) {
    return g(x);
}

int f(int k) {
    /* int and double arguments, converted by the prototype */
    if (k == 0) {
        int b = 3;
        double d = 2.5;
        return (int)expf(b) * 100 + (int)expf(d);
    }
    /* 2^24 + 1 over 2^24, which no float holds */
    if (k == 1) {
        double d = 16777217.0 / 16777216;
        return expf(d) == expf(1);
    }
    /* through pointers */
    if (k == 2) {
        float (*p)(float) = expf;
        float (*t[])(float) = {sqrtf, &expf};
        return (int)p(5) * 100 + (int)t[0](49) * 10 + (int)apply(t[1], 1);
    }
    /* errno as found, by a subnormal result too, then set, through a
       pointer too */
    if (k == 3) {
        errno = 5;
        float s = apply(expf, -100) + apply(expf, -INFINITY) + apply(expf, NAN);
        int a = errno;
        s += apply(expf, 100);
        int b = errno;
        errno = 0;
        float z = apply(expf, -103.5f);
        return (a * 100 + b) * 100 + errno + (s != s) + (z > 0);
    }
    /* an operand of itself */
    if (k == 4)
        return (int)expf(expf(expf(0)));
    return -1;
}

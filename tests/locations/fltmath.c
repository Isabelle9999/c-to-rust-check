/* math.h's exact functions (C11 7.12.7, 7.12.9, 7.12.10, 7.12.13), run by
   runFltMath: c prints one of them on operands given by their bits */
#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static double set(unsigned long long u) {
    double x;
    memcpy(&x, &u, sizeof x);
    return x;
}

/* the result's bits, errno */
int c(int op, unsigned long long a, unsigned long long b, unsigned long long d) {
    double x = set(a), y = set(b), z = set(d), r = 0;
    unsigned long long u;
    errno = 0;
    switch (op) {
    case 0: r = fabs(x); break;
    case 1: r = sqrt(x); break;
    case 2: r = floor(x); break;
    case 3: r = ceil(x); break;
    case 4: r = trunc(x); break;
    case 5: r = round(x); break;
    case 6: r = fmod(x, y); break;
    case 7: r = fma(x, y, z); break;
    }
    int n = errno;
    memcpy(&u, &r, sizeof u);
    return printf("%016llx %d\n", u, n);
}

static double apply(double (*g)(double), double x) {
    return g(x);
}

int f(int k) {
    /* a float and an int argument, converted by the prototype */
    if (k == 0) {
        float a = 2.25f;
        return (int)(sqrt(a) * 100);
    }
    if (k == 1) {
        int i = -7;
        return (int)fmod(i, 4) * 100 + (int)fma(i, i, 1.5f);
    }
    /* through pointers */
    if (k == 2) {
        double (*p)(double) = floor;
        double (*t[])(double) = {ceil, trunc, &round};
        int r = (int)p(-1.5);
        for (int i = 0; i < 3; i++)
            r = r * 10 + (int)t[i](-1.5);
        return r;
    }
    if (k == 3) {
        double (*p)(double, double, double) = fma;
        double (*q)(double, double) = fmod;
        return (int)p(2, 3, 4) * 100 + (int)q(17, 5) * 10 + (int)apply(fabs, -3);
    }
    /* errno as found, then set, through a pointer too */
    if (k == 4) {
        errno = 5;
        double s = sqrt(4) + fmod(7, 2) + fma(1e300, 1e300, 1) + floor(-0.0);
        int a = errno;
        s = apply(sqrt, -s);
        return a * 100 + errno + (s != s);
    }
    /* nested, an operand of each other */
    if (k == 5)
        return (int)round(sqrt(fabs(floor(-99.5))) * ceil(0.25));
    return -1;
}

/* math.h's pow (C11 7.12.7.4), a C unit of the library, run by runPow: c
   prints it on operands given by their bits */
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
int c(unsigned long long a, unsigned long long b) {
    unsigned long long u;
    errno = 0;
    double r = pow(set(a), set(b));
    int n = errno;
    memcpy(&u, &r, sizeof u);
    return printf("%016llx %d\n", u, n);
}

static double apply(double (*g)(double, double), double x, double y) {
    return g(x, y);
}

int f(int k) {
    /* int and float arguments, converted by the prototype */
    if (k == 0) {
        int b = -3, e = 5;
        return (int)pow(b, e) + (int)pow(2.5f, 2);
    }
    /* through pointers */
    if (k == 1) {
        double (*p)(double, double) = pow;
        double (*t[])(double, double) = {fmod, &pow};
        return (int)p(2, 10) * 100 + (int)t[0](7, 4) * 10 + (int)apply(t[1], 3, 2);
    }
    /* errno as found, then set, through a pointer too */
    if (k == 2) {
        errno = 5;
        double s = pow(2, -1074) + pow(INFINITY, -1) + pow(NAN, 0);
        int a = errno;
        s += apply(pow, 10, 400);
        int b = errno;
        s += pow(-8, 1.0 / 3);
        return (a * 100 + b) * 100 + errno + (s != s);
    }
    /* nested, an operand of itself */
    if (k == 3)
        return (int)pow(pow(2, 3), pow(4, 0.5));
    return -1;
}

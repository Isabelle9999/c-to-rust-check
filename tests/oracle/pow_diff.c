#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
/* pow on the 2500 inputs of shard argv[1], 0 to 39, the first with every
   pair of 32 special values too; a line an input: the bits of x, y and
   the result, errno */

typedef unsigned long long u64;

union cast {
    double f;
    u64 i;
};

static u64 bits(double x) {
    union cast u;
    u.f = x;
    return u.i;
}

static double set(u64 i) {
    union cast u;
    u.i = i;
    return u.f;
}

static u64 state;

static u64 next(void) {
    state += 0x9e3779b97f4a7c15;
    u64 z = (state ^ (state >> 30)) * 0xbf58476d1ce4e5b9;
    z = (z ^ (z >> 27)) * 0x94d049bb133111eb;
    return z ^ (z >> 31);
}

/* 0 to n - 1 */
static int below(int n) { return (int)(next() >> 33) % n; }

/* exponent lo to lo + n - 1, any fraction */
static double scaled(int lo, int n) {
    u64 e = (u64)(1023 + lo + below(n));
    return set(e << 52 | next() >> 12);
}

/* log2 of a positive normal value, but for its last bits */
static double lg(double x) {
    int e = (int)(bits(x) >> 52) - 1023;
    double m = set((bits(x) & 0xfffffffffffff) | 0x3ff0000000000000);
    if (m > 1.5) {
        m /= 2;
        e++;
    }
    double s = (m - 1) / (m + 1), q = s * s;
    static const double c[7] = {1.0 / 15, 1.0 / 13, 1.0 / 11, 1.0 / 9, 1.0 / 7, 1.0 / 5, 1.0 / 3};
    double p = 0;
    for (int i = 0; i < 7; i++)
        p = (p + c[i]) * q;
    return e + 2 * s * (p + 1) * 0x1.71547652b82fep0;
}

static void row(double x, double y) {
    errno = 0;
    double r = pow(x, y);
    int n = errno;
    printf("%016llx %016llx %016llx %d\n", bits(x), bits(y), bits(r), n);
}

/* zeros, subnormals, normals, infinities and nans, half of them negative */
static const u64 special[16] = {
    0, 1, 0xfffffffffffff, 0x10000000000000, 0x7fefffffffffffff, 0x3fe0000000000000,
    0x3fefffffffffffff, 0x3ff0000000000000, 0x3ff0000000000001, 0x4000000000000000, 0x4008000000000000,
    0x4340000000000000, 0x43e0000000000000, 0x7ff0000000000000, 0x7ff8000000000123, 0x7ff0000000000456};

int main(int argc, char **argv) {
    int shard = argc > 1 ? atoi(argv[1]) : 0;
    u64 sign = 0x8000000000000000;
    state = 0x706f77 + (u64)shard * 0x100000001;
    if (shard == 0)
        for (int i = 0; i < 32; i++)
            for (int j = 0; j < 32; j++)
                row(set(special[i % 16] | (i < 16 ? 0 : sign)), set(special[j % 16] | (j < 16 ? 0 : sign)));
    for (int i = 0; i < 1000; i++) {
        double x = set(next());
        row(x, set(next()));
    }
    /* 2^-1074 to 2^1024, every other x any normal value */
    for (int i = 0; i < 1000; i++) {
        double x = i % 2 ? scaled(-1022, 2046) : scaled(-8, 16);
        row(x, (scaled(0, 1) * 2098 - 3172) / lg(x));
    }
    /* y some last places from overflow, the least normal, the least
       subnormal or half of it */
    for (int i = 0; i < 250; i++) {
        static const int at[4] = {1024, -1022, -1074, -1075};
        double x = i % 8 < 4 ? scaled(-1022, 2046) : scaled(-8, 16);
        u64 y = bits(at[i % 4] / lg(x));
        u64 d = next();
        d >>= 20 + below(44);
        row(x, set(i % 16 < 8 ? y + d : y - d));
    }
    /* x beside 1, or x negative and y an integer */
    for (int i = 0; i < 250; i++) {
        if (i % 2) {
            u64 d = next();
            d = (d >> (12 + below(52))) + 1;
            double x = set(i % 4 == 1 ? 0x3ff0000000000000 + d : 0x3ff0000000000000 - d);
            row(x, (scaled(0, 1) * 2098 - 3172) / lg(x));
        } else {
            double x = -scaled(-4, 8);
            row(x, below(601) - 300);
        }
    }
    return 0;
}

#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
/* expf on the 2650 inputs of shard argv[1], 0 to 39, the first with special
   values of both signs and the two inputs that need r fused, with their
   neighbours, too; a line an input: the bits of x and the result, errno */

typedef unsigned long long u64;

union cast {
    float f;
    unsigned i;
};

static unsigned bits(float x) {
    union cast u;
    u.f = x;
    return u.i;
}

static float set(unsigned i) {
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

static void row(unsigned i) {
    errno = 0;
    float r = expf(set(i));
    int n = errno;
    printf("%08x %08x %d\n", i, bits(r), n);
}

/* some last places from i, on either side */
static void beside(unsigned i) {
    unsigned d = (unsigned)(next() >> 40);
    d >>= 4 + below(20);
    row(next() >> 63 ? i + d : i - d);
}

/* zeros, subnormals, normals, infinities and nans */
static const unsigned special[16] = {
    0, 1, 0x7fffff, 0x800000, 0x7f7fffff, 0x3f000000, 0x3f7fffff, 0x3f800000,
    0x3f800001, 0x40000000, 0x40400000, 0x41200000, 0x4b800000, 0x7f800000, 0x7fc00123, 0x7f800456};

/* 88, the first overflow, the first ERANGE below zero, the first zero, the
   least normal result; -88 */
static const unsigned at[6] = {0x42b00000, 0x42b17218, 0xc2ce8ed0, 0xc2cff1b5, 0xc2aeac50, 0xc2b00000};

int main(int argc, char **argv) {
    int shard = argc > 1 ? atoi(argv[1]) : 0;
    state = 0x65787066 + (u64)shard * 0x100000001;
    if (shard == 0) {
        for (int i = 0; i < 32; i++)
            row(special[i % 16] | (i < 16 ? 0 : 0x80000000));
        for (unsigned i = 0; i < 17; i++) {
            row(0x4202422f - 8 + i);
            row(0xc27c65d9 - 8 + i);
        }
    }
    for (int i = 0; i < 850; i++)
        row((unsigned)(next() >> 32));
    /* finite results: -104 to 88.7 evenly, or any exponent from 2^-29 on */
    for (int i = 0; i < 1000; i++) {
        u64 d = next();
        if (i % 2)
            row(bits((float)((double)(d >> 11) * 0x1p-53 * 192.7 - 104)));
        else
            row((unsigned)(d >> 63) << 31 | (unsigned)(98 + below(35)) << 23 | (unsigned)(d & 0x7fffff));
    }
    for (int i = 0; i < 300; i++)
        beside(at[i % 6]);
    /* the table index changes at the odd multiples of ln2/64, halfway
       between those of ln2/32 */
    for (int i = 0; i < 500; i++)
        beside(bits((float)((below(17792) - 9600) * 0x1.62e42fefa39efp-7)));
    return 0;
}

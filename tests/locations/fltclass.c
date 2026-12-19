/* C11 7.12p3 to p5, 7.12.3: math.h's constants and classification macros;
   each case a macro's value, or a constant's bits */
#include <math.h>
#include <string.h>

/* each zero, 1 and -1, the least and greatest subnormal and normal, the
   least subnormal and greatest normal negated, each infinity, quiet and
   signaling NaNs of either sign */
static const unsigned fs[16] = {
    0x00000000, 0x80000000, 0x3f800000, 0xbf800000, 0x00000001, 0x007fffff,
    0x00800000, 0x7f7fffff, 0x80000001, 0xff7fffff, 0x7f800000, 0xff800000,
    0x7fc00001, 0xffc00123, 0x7fa00002, 0xff800001,
};
static const unsigned long long ds[16] = {
    0x0000000000000000, 0x8000000000000000, 0x3ff0000000000000, 0xbff0000000000000,
    0x0000000000000001, 0x000fffffffffffff, 0x0010000000000000, 0x7fefffffffffffff,
    0x8000000000000001, 0xffefffffffffffff, 0x7ff0000000000000, 0xfff0000000000000,
    0x7ff8000000000001, 0xfff8000000000123, 0x7ff4000000000002, 0xfff0000000000001,
};

/* macro k % 4 of value k / 4 */
int fcls(int k) {
    float x;
    int r = 0;
    memcpy(&x, &fs[k / 4], sizeof x);
    switch (k % 4) {
    case 0: r = isnan(x); break;
    case 1: r = isinf(x); break;
    case 2: r = isfinite(x); break;
    case 3: r = signbit(x); break;
    }
    return r;
}

int dcls(int k) {
    double x;
    int r = 0;
    memcpy(&x, &ds[k / 4], sizeof x);
    switch (k % 4) {
    case 0: r = isnan(x); break;
    case 1: r = isinf(x); break;
    case 2: r = isfinite(x); break;
    case 3: r = signbit(x); break;
    }
    return r;
}

unsigned fbits(float f) {
    unsigned u;
    memcpy(&u, &f, sizeof u);
    return u;
}

unsigned long long dbits(double d) {
    unsigned long long u;
    memcpy(&u, &d, sizeof u);
    return u;
}

static double s_huge = HUGE_VAL;
static float s_inf = INFINITY;
static float s_nan = NAN;
static float s_ninf = -INFINITY;
static double s_dnan = (double)NAN;
static double s_nnan = -NAN;
static double s_inv = INFINITY - INFINITY;
static double s_prop = 1 - NAN;

/* the constants' bits, at run time, then in a static's initializer */
unsigned long long consts(int k) {
    unsigned long long r = 0;
    switch (k) {
    case 0: r = dbits(HUGE_VAL); break;
    case 1: r = fbits(INFINITY); break;
    case 2: r = fbits(NAN); break;
    case 3: r = fbits(-INFINITY); break;
    case 4: r = dbits((double)NAN); break;
    case 5: r = dbits(-NAN); break;
    case 6: r = dbits(s_huge); break;
    case 7: r = fbits(s_inf); break;
    case 8: r = fbits(s_nan); break;
    case 9: r = fbits(s_ninf); break;
    case 10: r = dbits(s_dnan); break;
    case 11: r = dbits(s_nnan); break;
    case 12: r = dbits(s_inv); break;
    case 13: r = dbits(s_prop); break;
    /* double, float, float and int */
    case 14: r = sizeof HUGE_VAL * 1000 + sizeof INFINITY * 100 + sizeof NAN * 10 + sizeof isnan(s_huge); break;
    }
    return r;
}

static int i_nan = isnan(NAN);
static int i_inf = isinf(-INFINITY);
static int i_fin = isfinite(1.0);
static int i_sgn = signbit(-0.0);
static int i_all[] = {
    isnan(1.0), isnan(-NAN), isinf(HUGE_VAL), isinf(1.5f), isinf(NAN), isfinite(INFINITY),
    isfinite(NAN), signbit(0.0f), signbit(-NAN), !isnan(0.0) + 1, isinf(-HUGE_VAL) * 3,
};

/* statics of type int, each macro in an initializer */
int statics(int k) {
    int r = 0;
    switch (k) {
    case 0: r = i_nan != 0; break;
    case 1: r = i_inf; break;
    case 2: r = i_fin != 0; break;
    case 3: r = i_sgn != 0; break;
    case 4: r = i_all[0]; break;
    case 5: r = i_all[1] != 0; break;
    case 6: r = i_all[2]; break;
    case 7: r = i_all[3]; break;
    case 8: r = i_all[4]; break;
    case 9: r = i_all[5]; break;
    case 10: r = i_all[6]; break;
    case 11: r = i_all[7]; break;
    case 12: r = i_all[8] != 0; break;
    case 13: r = i_all[9]; break;
    case 14: r = i_all[10]; break;
    }
    return r;
}

static int calls;

double g(void) {
    calls++;
    return NAN;
}

/* an operand with a side effect, run once */
int once(int k) {
    double x = 1.0;
    float a[3] = {-1.0f, INFINITY, 0.0f};
    float *p = a;
    int r = 0;
    calls = 0;
    switch (k) {
    case 0: r = isnan(x++) ? 100 : 0; r += (int)x; break;
    case 1: r = isnan(g()) ? 100 : 0; r += calls; break;
    case 2: r = isfinite(g()) ? 100 : 0; r += calls; break;
    case 3: r = signbit(*p++) ? 100 : 0; r += (int)(p - a); break;
    case 4: r = isinf(*++p) ? 100 : 0; r += (int)(p - a); break;
    case 5: r = isnan(g()) && !isnan(x) && isinf(a[1]) == 1 ? calls : 0; break;
    }
    return r;
}

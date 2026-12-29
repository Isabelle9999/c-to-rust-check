/* C11 6.5.2.2p6, p7, 6.6p6, p8, 6.7.9p4: floating parameters and results,
   a float argument promoted to double through a declaration without a
   prototype, and floating constant expressions in static initializers and
   integer constant expressions, and float.h's values; each case's bits
   or value */
#include <float.h>
#include <string.h>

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

/* no prototype */
double twice();
int ival();

float fmul(float a, float b) {
    return a * b;
}

double dmix(double a, float b, int c) {
    return a / b + c;
}

float tof(double d) {
    return d;
}

double tod(float f) {
    return f;
}

/* float and double parameters and results, an int argument converted to
   either, and a float through twice's () promoted to its double */
unsigned long long calls(int k) {
    float y = 1.5f;
    switch (k) {
    case 0: return fbits(fmul(y, 3));
    case 1: return dbits(dmix(1, y, 2));
    case 2: return dbits(dmix(y, 0.1f, -7));
    case 3: return dbits(twice(y));
    case 4: return dbits(twice(0.1f));
    case 5: return dbits(twice(fmul(y, 1e-45f)));
    case 6: return fbits(tof(1e40));
    case 7: return fbits(tof(1.0 / 3));
    case 8: return dbits(tod(y / 3));
    case 9: return dbits(twice(fbits(y) * 1.0));
    }
    return 0;
}

/* undefined: a float to an int parameter, and an int to a double one,
   through a declaration without a prototype */
int bad(int k) {
    float y = 1.5f;
    if (k == 0) return ival(y);
    if (k == 1) return (int)twice(3);
    return 0;
}

double twice(double x) {
    return x * 2;
}

int ival(int x) {
    return x;
}

/* arithmetic constant expressions (6.6p8) */
static double sd = 1.0 / 3;
static float sf = 2;
static int si = 2.5 * 2;
static float sn = 0.1;
static double sover = 1e308 * 10;
static unsigned su = 3e9;
static long sl = -2.5e18 / 3;
static float sz = -0x1p-150;
static double sc = (1.5 < 2.5) + 0.25 * (1.0 == 1.0) + !0.0;
static int sk = (int)2.5 + (int)-2.5 + (char)66.9;
static double sa[3] = {1.5f, 2 / 3.0, (float)(1.0 / 3)};
static struct {
    int i;
    float f;
} st = {(int)7.5, 1e-3};
static float smax = 0x1.fffffefp+127;
static double snan = 0.0 / 0.0;
static double snneg = -(0.0 / 0.0);
static double snadd = 0.0 / 0.0 + 1;
static float snf = 0.0f / 0.0f;
static float snw = (float)(0.0 / 0.0);
static double sninf = 1e308 * 10 - 1e308 * 10;
/* ?: in them (6.6p3, p8): the arms' common type, the arm not chosen not
   evaluated */
static double sq = 1 ? 0.5 : 2.0;
static float sqf = 0 ? 1 : 2.5f;
static int sqi = 0.5 + 0.0 ? 7.9 * 1 : 1;
static double sqm = -0.0 - 0.0 ? 1.0f : 2;
static long sqx = (1 < 2.5 ? 3.5 : 1) * 2;
static int sqo = 1 ? 2 : 1e10 * 1;
static double sqn = 0.0 ? 1 : 0.0 / 0.0;

unsigned long long statics(int k) {
    switch (k) {
    case 0: return dbits(sd);
    case 1: return fbits(sf);
    case 2: return (unsigned long long)si;
    case 3: return fbits(sn);
    case 4: return dbits(sover);
    case 5: return su;
    case 6: return (unsigned long long)sl;
    case 7: return fbits(sz);
    case 8: return dbits(sc);
    case 9: return (unsigned long long)sk;
    case 10: return dbits(sa[0]);
    case 11: return dbits(sa[1]);
    case 12: return dbits(sa[2]);
    case 13: return (unsigned long long)st.i;
    case 14: return fbits(st.f);
    case 15: return fbits(smax);
    case 16: return dbits(snan);
    case 17: return dbits(snneg);
    case 18: return dbits(snadd);
    case 19: return fbits(snf);
    case 20: return fbits(snw);
    case 21: return dbits(sninf);
    case 22: {
        static double sb = 0.0 * (1e308 * 10);
        return dbits(sb);
    }
    case 23: return dbits(sq);
    case 24: return fbits(sqf);
    case 25: return (unsigned long long)sqi;
    case 26: return dbits(sqm);
    case 27: return (unsigned long long)sqx;
    case 28: return (unsigned long long)sqo;
    case 29: return dbits(sqn);
    case 30: {
        static float sbq = 1e308 * 10 > 0 ? 1.5f : 0;
        return fbits(sbq);
    }
    }
    return 0;
}

/* integer constant expressions (6.6p6): a floating constant as a cast's
   immediate operand */
enum { E1 = (int)7.9, E2 = (long)1e18 / 1000000000000000 };
int arr[(int)2.5];
struct bf {
    unsigned x : (int)3.5;
};
_Static_assert((int)2.5 == 2 && (_Bool)0.5, "a floating constant cast");

int consts(int k) {
    struct bf b = {0};
    switch (k) {
    case 0: return (int)sizeof arr;
    case (unsigned char)1.5: return 15;
    case 2: return E1;
    case (int)3.9: return 39;
    case 4:
        b.x = (unsigned)k + 5;
        return (int)b.x;
    case 5: return E2;
    case (_Bool)0.5 + 5: return (int)1e9 / (int)0.5e1;
    }
    return -1;
}

/* float.h's values, the floating ones' bits */
unsigned long long limits(int k) {
    switch (k) {
    case 0: return FLT_RADIX;
    case 1: return FLT_ROUNDS;
    case 2: return FLT_EVAL_METHOD;
    case 3: return DECIMAL_DIG;
    case 4: return FLT_MANT_DIG;
    case 5: return FLT_DIG;
    case 6: return FLT_DECIMAL_DIG;
    case 7: return (unsigned long long)FLT_MIN_EXP;
    case 8: return (unsigned long long)FLT_MIN_10_EXP;
    case 9: return FLT_MAX_EXP;
    case 10: return FLT_MAX_10_EXP;
    case 11: return fbits(FLT_MAX);
    case 12: return fbits(FLT_EPSILON);
    case 13: return fbits(FLT_MIN);
    case 14: return fbits(FLT_TRUE_MIN);
    case 15: return FLT_HAS_SUBNORM;
    case 16: return DBL_MANT_DIG;
    case 17: return DBL_DIG;
    case 18: return DBL_DECIMAL_DIG;
    case 19: return (unsigned long long)DBL_MIN_EXP;
    case 20: return (unsigned long long)DBL_MIN_10_EXP;
    case 21: return DBL_MAX_EXP;
    case 22: return DBL_MAX_10_EXP;
    case 23: return dbits(DBL_MAX);
    case 24: return dbits(DBL_EPSILON);
    case 25: return dbits(DBL_MIN);
    case 26: return dbits(DBL_TRUE_MIN);
    case 27: return DBL_HAS_SUBNORM;
    case 28: return sizeof FLT_MAX + sizeof DBL_MAX * 10;
    }
    return 0;
}

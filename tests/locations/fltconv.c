/* C11 6.3.1.4, 6.3.1.5, 6.3.1.2: conversions between integer and floating
   types, implicit and by cast; each case's bits or value */
#include <limits.h>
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

float fof(unsigned u) {
    float f;
    memcpy(&f, &u, sizeof f);
    return f;
}

double dof(unsigned long long u) {
    double d;
    memcpy(&d, &u, sizeof d);
    return d;
}

/* each integer type's least and greatest values, 0, 1 and -1, to float
   as an argument, to double by a cast */
unsigned long long ints(int k) {
    int j = k % 10 / 2;
    int d = k % 2;
    switch (k / 10) {
    case 0: { _Bool a[5] = {0, 1, 0, 1, (_Bool)-1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 1: { char a[5] = {CHAR_MIN, CHAR_MAX, 0, 1, -1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 2: { signed char a[5] = {SCHAR_MIN, SCHAR_MAX, 0, 1, -1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 3: { unsigned char a[5] = {0, UCHAR_MAX, 0, 1, (unsigned char)-1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 4: { short a[5] = {SHRT_MIN, SHRT_MAX, 0, 1, -1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 5: { unsigned short a[5] = {0, USHRT_MAX, 0, 1, (unsigned short)-1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 6: { int a[5] = {INT_MIN, INT_MAX, 0, 1, -1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 7: { unsigned a[5] = {0, UINT_MAX, 0, 1, (unsigned)-1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 8: { long a[5] = {LONG_MIN, LONG_MAX, 0, 1, -1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 9: { unsigned long a[5] = {0, ULONG_MAX, 0, 1, (unsigned long)-1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 10: { long long a[5] = {LLONG_MIN, LLONG_MAX, 0, 1, -1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    case 11: { unsigned long long a[5] = {0, ULLONG_MAX, 0, 1, (unsigned long long)-1}; return d ? dbits((double)a[j]) : fbits(a[j]); }
    }
    return 0;
}

float tof(long long x) { return x; }

/* rounded once, to nearest even, straight to the type: through double
   the unsigned long long 0x8000008000000001 would round to 0x5f000000 */
unsigned long long rounds(int k) {
    long long a = 16777217;
    long long b = 9007199254740993;
    unsigned long long c = 0x8000008000000001ull;
    float f;
    double d;
    switch (k) {
    case 0: f = a; return fbits(f);
    case 1: d = b; return dbits(d);
    case 2: return fbits((float)c);
    case 3: return dbits(c);
    case 4: { int i = 16777219; float g = i; return fbits(g); }
    case 5: return fbits(tof(-b));
    case 6: return fbits(tof(a + 2));
    case 7: { unsigned long long u = ULLONG_MAX; return fbits(u); }
    case 8: return dbits((double)(b + 2));
    }
    return 0;
}

/* float values, normal, subnormal, an infinity, -0 and NaNs with payloads */
unsigned ftab(int k) {
    switch (k) {
    case 0: return 0x3f800000u;
    case 1: return 0x00000001u;
    case 2: return 0x007fffffu;
    case 3: return 0x7f7fffffu;
    case 4: return 0xff800000u;
    case 5: return 0x80000000u;
    case 6: return 0x7fa00001u;
    case 7: return 0xffc00123u;
    case 8: return 0x3dcccccdu;
    }
    return 0;
}

/* float to double, exact */
unsigned long long f2d(int k) {
    double d = fof(ftab(k));
    return dbits(d);
}

/* float to double and back */
unsigned fdf(int k) {
    double d = fof(ftab(k));
    return fbits((float)d);
}

/* double to float, rounded: the greatest double to an infinity, a double
   subnormal to 0, ties to even, NaN payloads */
unsigned d2f(int k) {
    unsigned long long u = 0;
    switch (k) {
    case 0: u = 0x3ff0000000000000ull; break;
    case 1: u = 0x7fefffffffffffffull; break;
    case 2: u = 0x0000000000000001ull; break;
    case 3: u = 0x36a0000000000000ull; break;
    case 4: u = 0x3690000000000000ull; break;
    case 5: u = 0x3698000000000000ull; break;
    case 6: u = 0x3fb999999999999aull; break;
    case 7: u = 0x3ff0000010000000ull; break;
    case 8: u = 0x3ff0000030000000ull; break;
    case 9: u = 0x47efffffe0000000ull; break;
    case 10: u = 0x47efffffdfffffffull; break;
    case 11: u = 0xfff0000000000000ull; break;
    case 12: u = 0x7ff4000000000123ull; break;
    case 13: u = 0xfff8000123456789ull; break;
    case 14: u = 0x8000000000000000ull; break;
    case 15: u = 0x000fffffffffffffull; break;
    }
    double d = dof(u);
    float f;
    f = d;
    return fbits(f);
}

/* to _Bool: 0 only for either zero */
int tobool(int k) {
    switch (k) {
    case 0: return (_Bool)fof(0x00000000u);
    case 1: return (_Bool)fof(0x80000000u);
    case 2: return (_Bool)fof(0x7fc00000u);
    case 3: return (_Bool)fof(0x00000001u);
    case 4: return (_Bool)fof(0xff800000u);
    case 5: { _Bool b = dof(0x0000000000000000ull); return b; }
    case 6: { _Bool b = dof(0x8000000000000000ull); return b; }
    case 7: { _Bool b = dof(0xfff8000000000001ull); return b; }
    case 8: { _Bool b = dof(0x0000000000000001ull); return b; }
    case 9: { _Bool b = dof(0x7ff0000000000000ull); return b; }
    }
    return 2;
}

/* the doubles converted to integer types: in range, at the edges, out of
   range, infinities and a NaN */
double dsrc(int k) {
    switch (k) {
    case 0: return dof(0xc007333333333333ull); /* -2.9 */
    case 1: return 2.9;
    case 2: return 2147483647.9;
    case 3: return dof(0xc1e00000001ccccdull); /* -2147483648.9 */
    case 4: return 4294967295.5;
    case 5: return 2147483648.0;
    case 6: return dof(0xc1e0000000200000ull); /* -2147483649 */
    case 7: return 18446744073709551616.0;
    case 8: return dof(0xbff0000000000000ull); /* -1 */
    case 9: return 1e10;
    case 10: return 9223372036854775808.0;
    case 11: return dof(0xc3e0000000000000ull); /* -2^63 */
    case 12: return 255.9;
    case 13: return dof(0xc060100000000000ull); /* -128.5 */
    case 14: return 65535.5;
    case 15: return 32768.0;
    case 16: return dof(0x7ff0000000000000ull);
    case 17: return dof(0xfff0000000000000ull);
    case 18: return dof(0x7ff8000000000000ull);
    case 19: return dof(0x000fffffffffffffull);
    case 20: return 18446744073709549568.0;
    case 21: return 1e30;
    }
    return 0.0;
}

signed char to_sc(double d) { return d; }
unsigned char to_uc(double d) { unsigned char x = d; return x; }
char to_c(double d) { char x; x = d; return x; }
short to_s(double d) { return (short)d; }
unsigned short to_us(double d) { return d; }
int to_i(double d) { int x = d; return x; }
unsigned to_u(double d) { unsigned x; x = d; return x; }
long id_l(long x) { return x; }
unsigned long to_ul(double d) { return d; }
long long to_ll(double d) { long long x = d; return x; }
unsigned long long to_ull(double d) { unsigned long long x; x = d; return x; }

/* each double of dsrc to each integer type, by return, initialization,
   assignment, cast and argument */
unsigned long long d2i(int k) {
    double d = dsrc(k / 11);
    switch (k % 11) {
    case 0: return to_sc(d);
    case 1: return to_uc(d);
    case 2: return to_c(d);
    case 3: return to_s(d);
    case 4: return to_us(d);
    case 5: return to_i(d);
    case 6: return to_u(d);
    case 7: return id_l(d);
    case 8: return to_ul(d);
    case 9: return to_ll(d);
    case 10: return to_ull(d);
    }
    return 0;
}

/* the floats converted to integer types */
unsigned fsrc(int k) {
    switch (k) {
    case 0: return 0xc039999au;  /* -2.9 */
    case 1: return 0x4f000000u;  /* 2^31 */
    case 2: return 0xcf000001u;  /* -2147483904 */
    case 3: return 0x4f800000u;  /* 2^32 */
    case 4: return 0x501502f9u;  /* 1e10 */
    case 5: return 0xbf800000u;  /* -1 */
    case 6: return 0x5f000000u;  /* 2^63 */
    case 7: return 0x5f800000u;  /* 2^64 */
    case 8: return 0x7f800000u;
    case 9: return 0xffc00000u;
    case 10: return 0x47800000u; /* 65536 */
    case 11: return 0xc7000100u; /* -32769 */
    case 12: return 0x00000001u;
    case 13: return 0x5f400000u; /* 1.5 * 2^63 */
    }
    return 0;
}

/* each float of fsrc to each integer type, by cast */
unsigned long long f2i(int k) {
    float f = fof(fsrc(k / 11));
    switch (k % 11) {
    case 0: return (signed char)f;
    case 1: return (unsigned char)f;
    case 2: return (char)f;
    case 3: return (short)f;
    case 4: return (unsigned short)f;
    case 5: return (int)f;
    case 6: return (unsigned)f;
    case 7: return (long)f;
    case 8: return (unsigned long)f;
    case 9: return (long long)f;
    case 10: return (unsigned long long)f;
    }
    return 0;
}

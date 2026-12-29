/* C11 6.2.5p10, 6.2.6.1, 6.5p7: float and double objects, their bytes
   and their effective types; each case one function of k */
#include <stddef.h>
#include <string.h>

/* 1.0f, a signaling NaN with a payload, -0.0f, -inf */
static const unsigned fbits[4] = {0x3f800000u, 0x7fa00001u, 0x80000000u, 0xff800000u};
/* 1.0, a signaling NaN with a payload, -0.0, the largest subnormal */
static const unsigned long long dbits[4] = {0x3ff0000000000000ull, 0x7ff4000000000123ull,
                                            0x8000000000000000ull, 0x000fffffffffffffull};

struct cdf {
    char c;
    double d;
    float f;
};

union fu {
    float f;
    unsigned u;
};

union du {
    double d;
    unsigned long long u;
};

static float idf(float x) {
    return x;
}

static double idd(double x) {
    return x;
}

static double second(double a, double b) {
    double c = a;
    c = b;
    return c;
}

/* a copy is no arithmetic: the bits come back, a NaN's payload too */
unsigned copy_f(int k) {
    float f;
    memcpy(&f, &fbits[k], sizeof f);
    float g = f;
    unsigned v;
    memcpy(&v, &g, sizeof v);
    return v;
}

unsigned long long copy_d(int k) {
    double d;
    memcpy(&d, &dbits[k], sizeof d);
    double e;
    e = d;
    unsigned long long v;
    memcpy(&v, &e, sizeof v);
    return v;
}

unsigned call_f(int k) {
    float f;
    memcpy(&f, &fbits[k], sizeof f);
    float g = idf(f);
    unsigned v;
    memcpy(&v, &g, sizeof v);
    return v;
}

unsigned long long call_d(int k) {
    double d;
    double z;
    memcpy(&d, &dbits[k], sizeof d);
    memcpy(&z, &dbits[0], sizeof z);
    double e = second(z, idd(d));
    unsigned long long v;
    memcpy(&v, &e, sizeof v);
    return v;
}

/* an array of double, reversed by assignment */
unsigned long long array_d(int k) {
    double a[4];
    double b[4];
    for (int i = 0; i < 4; i++)
        memcpy(&a[i], &dbits[i], sizeof a[i]);
    for (int i = 0; i < 4; i++)
        b[3 - i] = a[i];
    double *p = b;
    unsigned long long v;
    memcpy(&v, p + k, sizeof v);
    return v;
}

/* the ABI's layout: double at 8, float at 16, size 24, alignment 8 */
int layout(int k) {
    switch (k) {
    case 0: return (int)sizeof(struct cdf);
    case 1: return (int)_Alignof(struct cdf);
    case 2: return (int)offsetof(struct cdf, d);
    case 3: return (int)offsetof(struct cdf, f);
    case 4: return (int)sizeof(float);
    case 5: return (int)_Alignof(float);
    case 6: return (int)sizeof(double);
    case 7: return (int)_Alignof(double);
    }
    return -1;
}

/* members set by memcpy, the struct copied whole, read back */
unsigned long long member(int k) {
    struct cdf s;
    s.c = 'a';
    memcpy(&s.d, &dbits[k], sizeof s.d);
    memcpy(&s.f, &fbits[k], sizeof s.f);
    struct cdf t = s;
    struct cdf *p = &t;
    float g = p->f;
    unsigned long long v;
    unsigned w;
    memcpy(&v, &p->d, sizeof v);
    memcpy(&w, &g, sizeof w);
    return v ^ w ^ (unsigned long long)t.c;
}

/* each byte through a character type, little-endian */
int bytes_f(int k) {
    float f;
    unsigned u = 0x3fc00001u;
    memcpy(&f, &u, sizeof f);
    unsigned char *p = (unsigned char *)&f;
    return p[k];
}

int bytes_d(int k) {
    double d;
    unsigned long long u = 0x400921fb54442d18ull;
    memcpy(&d, &u, sizeof d);
    unsigned char *p = (unsigned char *)&d;
    return p[k];
}

/* written through one member, read through the other */
unsigned union_f(int k) {
    union fu x;
    x.u = fbits[k];
    float g = x.f;
    union fu y;
    y.f = g;
    return y.u;
}

unsigned long long union_d(int k) {
    union du x;
    x.u = dbits[k];
    union du y;
    y.d = x.d;
    return y.u;
}

/* a float object read through unsigned int and double lvalues, which
   6.5p7 does not allow, and through unsigned char, which it does; 16
   bytes, so 16-aligned (ABI 3.1.2) and a double read of it aligned */
int alias(int k) {
    float fa[4];
    memcpy(&fa[0], &fbits[0], sizeof fa[0]);
    memcpy(&fa[1], &fbits[2], sizeof fa[1]);
    if (k == 0)
        return (int)(*(unsigned *)&fa[0] >> 16);
    if (k == 1) {
        double d = *(double *)fa;
        unsigned long long v;
        memcpy(&v, &d, sizeof v);
        return (int)(v >> 48);
    }
    return *((unsigned char *)&fa[1] + 3);
}

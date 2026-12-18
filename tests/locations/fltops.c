/* C11 6.5.3.3, 6.5.5 to 6.5.16, F.3, F.9: floating operators, comparisons,
   conditions, ++, -- and compound assignment; each case's bits or value */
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

/* each zero, 1, -1.5, 2^24 (2^53 in dv), 3, 0.1, each infinity, NaNs
   with payloads, quiet and signaling, either sign, the least subnormal
   and the greatest finite value */
float fv(int i) {
    switch (i) {
    case 0: return fof(0x00000000u);
    case 1: return fof(0x80000000u);
    case 2: return 1.0f;
    case 3: return -1.5f;
    case 4: return 16777216.0f;
    case 5: return 3.0f;
    case 6: return 0.1f;
    case 7: return fof(0x7f800000u);
    case 8: return fof(0xff800000u);
    case 9: return fof(0x7fc00001u);
    case 10: return fof(0xffc00123u);
    case 11: return fof(0x7fa00002u);
    case 12: return fof(0x00000001u);
    case 13: return fof(0x7f7fffffu);
    }
    return 0.0f;
}

double dv(int i) {
    switch (i) {
    case 0: return dof(0x0000000000000000ull);
    case 1: return dof(0x8000000000000000ull);
    case 2: return 1.0;
    case 3: return -1.5;
    case 4: return 9007199254740992.0;
    case 5: return 3.0;
    case 6: return 0.1;
    case 7: return dof(0x7ff0000000000000ull);
    case 8: return dof(0xfff0000000000000ull);
    case 9: return dof(0x7ff8000000000001ull);
    case 10: return dof(0xfff8000000000123ull);
    case 11: return dof(0x7ff4000000000002ull);
    case 12: return dof(0x0000000000000001ull);
    case 13: return dof(0x7fefffffffffffffull);
    }
    return 0.0;
}

/* + - * / on every pair of fv's values, k = (i * 14 + j) * 4 + op */
unsigned fops(int k) {
    float a = fv(k / 56);
    float b = fv(k / 4 % 14);
    switch (k % 4) {
    case 0: return fbits(a + b);
    case 1: return fbits(a - b);
    case 2: return fbits(a * b);
    case 3: return fbits(a / b);
    }
    return 0;
}

unsigned long long dops(int k) {
    double a = dv(k / 56);
    double b = dv(k / 4 % 14);
    switch (k % 4) {
    case 0: return dbits(a + b);
    case 1: return dbits(a - b);
    case 2: return dbits(a * b);
    case 3: return dbits(a / b);
    }
    return 0;
}

/* the six comparisons on every pair, k = i * 14 + j, one bit each */
int fcmp(int k) {
    float a = fv(k / 14);
    float b = fv(k % 14);
    return (a < b) + (a <= b) * 2 + (a > b) * 4 + (a >= b) * 8 + (a == b) * 16 + (a != b) * 32;
}

int dcmp(int k) {
    double a = dv(k / 14);
    double b = dv(k % 14);
    return (a < b) + (a <= b) * 2 + (a > b) * 4 + (a >= b) * 8 + (a == b) * 16 + (a != b) * 32;
}

/* each value as a condition of if, !, &&, ||, ?:, while, for and do */
int fcond(int k) {
    float f = fv(k);
    int r = 0;
    int n = 0;
    if (f) r += 1;
    if (!f) r += 2;
    r += (f && k >= 0) * 4;
    r += (k < 0 || f) * 8;
    r += f ? 16 : 0;
    while (f) { r += 32; break; }
    for (; f;) { r += 64; break; }
    do n++; while (f && n < 2);
    return r + n * 128;
}

int dcond(int k) {
    double d = dv(k);
    int r = 0;
    int n = 0;
    if (d) r += 1;
    if (!d) r += 2;
    r += (d && k >= 0) * 4;
    r += (k < 0 || d) * 8;
    r += d ? 16 : 0;
    while (d) { r += 32; break; }
    for (; d;) { r += 64; break; }
    do n++; while (d && n < 2);
    return r + n * 128;
}

/* operands of different types, unary - and +, ?:, ++, -- and compound
   assignment */
unsigned long long mixed(int k) {
    int c = k % 2;
    switch (k) {
    case 0: return fbits(fv(4) + 1);
    case 1: return dbits(fv(4) + 1.0);
    case 2: return fbits(1 + fv(4));
    case 3: return dbits(dv(0) * -1);
    case 4: return fbits(fv(0) * -1);
    case 5: return dbits(dv(7) - dv(7));
    case 6: return dbits(dv(0) / dv(0));
    case 7: return dbits(1 / dv(0));
    case 8: return dbits(-1 / dv(0));
    case 9: return fbits(1 / fv(1));
    case 10: return dbits(fv(11) + dv(9));
    case 11: return dbits(dv(9) * fv(11));
    case 12: return fbits(fv(11) + 2);
    case 13: { int i = 7; return dbits(i / 2.0); }
    case 14: { unsigned u = 4294967295u; return fbits(u + 0.5f); }
    case 15: { long long b = 9007199254740993; return dbits(b + 0.0); }
    case 16: { unsigned long long u = 18446744073709551615ull; return dbits(u * 1.0); }
    case 17: return fbits(-fv(9));
    case 18: return fbits(-fv(11));
    case 19: return dbits(-dv(11));
    case 20: return dbits(-dv(0));
    case 21: return fbits(+fv(11));
    case 22: return dbits(+dv(10));
    case 23: return fbits(-fv(12));
    case 24: return dbits(c ? 1 : 2.5);
    case 25: return dbits(c ? 1 : 2.5);
    case 26: return fbits(c ? 7 : fv(3));
    case 27: return dbits(c ? fv(3) : dv(5));
    case 28: return dbits(fv(9) ? 1.5 : 2);
    case 29: { float f = 1.5f; float g = f++; return fbits(g) + 4294967296ull * fbits(f); }
    case 30: { float f = 1.5f; float g = ++f; return fbits(g) + 4294967296ull * fbits(f); }
    case 31: { float f = fv(4); f++; return fbits(f); }
    case 32: { double d = 0.5; double e = d--; return dbits(e); }
    case 33: { double d = 0.5; d--; return dbits(d); }
    case 34: { double d = dv(4); --d; return dbits(d); }
    case 35: { double d = dv(11); d++; return dbits(d); }
    case 36: { float f = fv(12); f--; return fbits(f); }
    case 37: { int i = 3; i += 0.5; return i; }
    case 38: { int i = -7; i *= 2.5; return i; }
    case 39: { int i = 10; i /= 4.0; return i; }
    case 40: { float f = 1.1f; f *= 3; return fbits(f); }
    case 41: { float f = 0.1f; f += 0.2; return fbits(f); }
    case 42: { float f = 1.0f; int z = 0; f /= z; return fbits(f); }
    case 43: { double d = 1.0; d -= fv(9); return dbits(d); }
    case 44: { _Bool b = 0; b += 0.5; return b; }
    case 45: { unsigned char u = 200; u -= 0.5; return u; }
    case 46: { long l = 3; l *= fv(6); return l; }
    case 47: { int i = 16777217; return fv(4) == i; }
    case 48: { long long b = 9007199254740993; return dv(4) == b; }
    case 49: { double d = 0.1; return fv(6) == d; }
    case 50: return fv(6) < 0.1;
    case 51: return fv(9) != fv(9);
    case 52: return fv(1) == dv(0);
    case 53: return -1 < fv(12);
    case 54: { unsigned u = 1; return u > fv(3); }
    case 55: return fbits(fv(9) * fv(10));
    }
    return 0;
}

struct fd { float f; double d; };

double gd;

/* x += y and x *= y on two NaNs, x a local, a member, through a pointer,
   an array element and a static; y a call, a variable, an element and a
   conversion; the value used; - and /; x converted */
unsigned long long comp(int k) {
    int i = k % 2;
    struct fd m;
    struct fd *p = &m;
    double x[2];
    double y[2];
    double s = dv(9);
    double b = dv(10);
    double r;
    float t = fv(9);
    float g = fv(10);
    m.f = t;
    m.d = s;
    x[i] = s;
    y[i] = b;
    gd = s;
    switch (k) {
    case 0: s += dv(10); return dbits(s);
    case 1: s *= dv(10); return dbits(s);
    case 2: t += fv(10); return fbits(t);
    case 3: t *= fv(10); return fbits(t);
    case 4: s += g; return dbits(s);
    case 5: s *= g; return dbits(s);
    case 6: s += fv(10); return dbits(s);
    case 7: s *= fv(10); return dbits(s);
    case 8: x[i] += y[i]; return dbits(x[i]);
    case 9: x[i] *= y[i]; return dbits(x[i]);
    case 10: m.d += dv(10); return dbits(m.d);
    case 11: p->f *= fv(10); return fbits(m.f);
    case 12: gd += dv(10); return dbits(gd);
    case 13: gd *= y[i]; return dbits(gd);
    case 14: r = (s += dv(10)); return dbits(r);
    case 15: r = (x[i] *= dv(10)); return dbits(r);
    case 16: s += b * b; return dbits(s);
    case 17: s *= dv(11); return dbits(s);
    case 18: b += dv(9); return dbits(b);
    case 19: s -= dv(10); return dbits(s);
    case 20: s /= dv(10); return dbits(s);
    case 21: t -= fv(10); return fbits(t);
    case 22: t /= fv(10); return fbits(t);
    case 23: t += b; return fbits(t);
    case 24: t *= b; return fbits(t);
    case 25: t += dv(10); return fbits(t);
    case 26: t *= dv(10); return fbits(t);
    case 27: s += b; return dbits(s);
    case 28: s *= b; return dbits(s);
    case 29: t += g; return fbits(t);
    case 30: t *= g; return fbits(t);
    case 31: m.d += b; return dbits(m.d);
    case 32: p->f *= g; return fbits(m.f);
    case 33: x[i] += b; return dbits(x[i]);
    case 34: gd *= b; return dbits(gd);
    case 35: r = (s += b); return dbits(r);
    }
    return 0;
}

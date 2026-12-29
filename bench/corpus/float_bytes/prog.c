/* surface | float_bytes | int float_bytes(int x) */
/* hand-written: a double and a float built from x's bytes through a
   union's byte array, as a deserializer builds them, then taken apart
   through unsigned char * as an encoder or a classifier does: each one's
   exponent field, a NaN test and the sign bit. The float is also widened
   to double, and the widened bytes taken apart too. x = -1 gives a NaN of
   each type, x = 2147483647 a float NaN, x = -2147483648 a float -0. No
   value is computed with but compared and converted */
union dbytes {
    double d;
    unsigned char b[8];
};

union fbytes {
    float f;
    unsigned char b[4];
};

/* the exponent field, from the two top bytes */
static int dexp(const unsigned char *p) {
    return ((p[7] & 0x7f) << 4) | (p[6] >> 4);
}

static int fexp(const unsigned char *p) {
    return ((p[3] & 0x7f) << 1) | (p[2] >> 7);
}

int float_bytes(int x) {
    union dbytes ud;
    union fbytes uf;
    unsigned ux = (unsigned)x;
    double d, w;
    float f;
    const unsigned char *p;
    int r;
    for (int i = 0; i < 4; i++) {
        uf.b[i] = (unsigned char)(ux >> (8 * i));
        ud.b[i] = (unsigned char)(ux >> (8 * i)) ^ 0x3c;
        ud.b[i + 4] = (unsigned char)(ux >> (8 * i));
    }
    d = ud.d;
    f = uf.f;
    w = f;
    p = (const unsigned char *)&d;
    r = dexp(p) << 19;
    r |= (d != d) << 18 | (p[7] >> 7) << 17;
    p = (const unsigned char *)&f;
    r |= fexp(p) << 9;
    r |= (f != f) << 8 | (p[3] >> 7) << 7;
    p = (const unsigned char *)&w;
    r ^= dexp(p) << 3;
    r ^= (w != w) << 2 | (p[7] >> 7) << 1 | (w == 0.0);
    return r;
}

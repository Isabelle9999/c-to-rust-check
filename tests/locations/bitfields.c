/* C11 6.7.2.1p9-p12, x86-64 System V ABI 3.1.2: where a bit-field's bits
   go, read back through unsigned char; bits no named member holds are
   masked off, as padding bits are unspecified (6.2.6.1p6) but in a static
   object (6.7.9p10) */
enum col { red, green, blue };

struct adj {
    unsigned a : 3;
    unsigned b : 5;
    unsigned c : 8;
};

struct strad {
    unsigned a : 30;
    unsigned b : 4;
};

struct zero {
    unsigned a : 3;
    int : 0;
    unsigned b : 3;
};

struct pad {
    unsigned a : 3;
    int : 5;
    unsigned b : 4;
};

struct cfirst {
    char c;
    int b : 4;
    char d;
};

struct kinds {
    _Bool t : 1;
    char c : 3;
    short s : 9;
    long long l : 40;
    enum col e : 2;
};

union ub {
    unsigned a : 3;
    unsigned b : 12;
};

struct inner {
    unsigned x : 4;
    unsigned y : 4;
};

struct outer {
    char c;
    struct inner in;
    unsigned z : 7;
};

struct after {
    unsigned a : 4;
    char m;
};

struct after2 {
    unsigned a : 30;
    unsigned b : 4;
    char m;
};

struct bools {
    _Bool t : 1;
    _Bool u : 1;
};

static struct pad sp = {5, 9};

int f(int k) {
    if (k == 0) return (int)sizeof(struct adj) * 100 + (int)_Alignof(struct adj);
    /* a field that would straddle its unit starts the next */
    if (k == 1) return (int)sizeof(struct strad) * 100 + (int)_Alignof(struct strad);
    /* int : 0 ends the unit */
    if (k == 2) {
        struct zero s = {k, k};
        unsigned char *p = (unsigned char *)&s;
        return (int)sizeof(struct zero) * 100 + (p[0] & 7) * 10 + (p[4] & 7);
    }
    /* an unnamed field pads, and a list passes over it (6.7.9p9) */
    if (k == 3) {
        struct pad s = {k, k};
        unsigned char *p = (unsigned char *)&s;
        return (int)sizeof(struct pad) * 100 + (p[0] & 7) * 10 + (p[1] & 15);
    }
    /* a char member before an int field */
    if (k == 4) {
        struct cfirst s = {k, k, k};
        unsigned char *p = (unsigned char *)&s;
        int off = (int)((unsigned char *)&s.d - p);
        return off * 10000 + (int)sizeof(struct cfirst) * 1000 + p[0] * 10 + (p[1] & 15);
    }
    /* _Bool, char, short, long long and enum fields, each in its own unit */
    if (k == 5) {
        struct kinds s = {k, k, k, k, k};
        unsigned char *p = (unsigned char *)&s;
        unsigned long long v = 0;
        for (int i = 0; i < 7; i++) v = v | (unsigned long long)p[i] << (8 * i);
        return (int)(v & 1) + (int)(v >> 1 & 7) * 10 + (int)(v >> 4 & 511) * 100 +
               (int)(v >> 13 & 0xffffffffffull) * 1000 + (int)(v >> 53 & 3) * 10000;
    }
    if (k == 6) return (int)sizeof(struct kinds) * 10 + (int)_Alignof(struct kinds);
    /* a union of bit-fields, its member named */
    if (k == 7) {
        union ub u = {.b = k};
        unsigned char *p = (unsigned char *)&u;
        return (int)sizeof(union ub) * 10000 + (int)_Alignof(union ub) * 1000 + (p[0] | (p[1] & 15) << 8);
    }
    /* a static object: its padding bits too are zero */
    if (k == 8) {
        unsigned char *p = (unsigned char *)&sp;
        return p[0] | p[1] << 8 | p[2] << 16 | p[3] << 24;
    }
    /* a nested list */
    if (k == 9) {
        struct outer o = {k, {k, k + 1}, k};
        unsigned char *p = (unsigned char *)&o;
        return (int)sizeof(struct outer) * 1000000 + (p[8] & 127) * 10000 + (p[4] >> 4) * 100 + (p[4] & 15);
    }
    /* a value too wide for its field wraps (6.3.1.3p2) */
    if (k == 10) {
        struct adj s = {k * 3, k * 10, k * 30};
        unsigned char *p = (unsigned char *)&s;
        int v = p[0] | p[1] << 8;
        return (v & 7) + (v >> 3 & 31) * 10 + (v >> 8 & 255) * 1000;
    }
    /* a designated list over an unnamed field */
    if (k == 11) {
        struct pad s = {.b = k, .a = k + 1};
        unsigned char *p = (unsigned char *)&s;
        return (p[0] & 7) * 100 + (p[1] & 15);
    }
    /* a member after bit-fields starts at the next byte */
    if (k == 12) {
        struct after s = {k, (char)k};
        struct after2 t = {k, k, (char)k};
        int o1 = (int)((unsigned char *)&s.m - (unsigned char *)&s);
        int o2 = (int)((unsigned char *)&t.m - (unsigned char *)&t);
        return (int)sizeof(struct after) * 1000 + (int)sizeof(struct after2) * 100 + o1 * 10 + o2;
    }
    if (k == 13) {
        struct strad s = {k, k};
        unsigned char *p = (unsigned char *)&s;
        return (p[4] & 15) * 1000 + p[0];
    }
    /* a union's list sets its first member */
    if (k == 14) {
        union ub u = {k};
        unsigned char *p = (unsigned char *)&u;
        return p[0] & 7;
    }
    /* a _Bool field is 1 for any nonzero value */
    if (k == 15) {
        struct bools s = {k, k - 15};
        unsigned char *p = (unsigned char *)&s;
        return (int)sizeof(struct bools) * 10 + (p[0] & 3);
    }
    return 0;
}

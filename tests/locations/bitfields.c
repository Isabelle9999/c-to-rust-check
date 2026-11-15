/* C11 6.7.2.1p9-p12, x86-64 System V ABI 3.1.2: where a bit-field's bits
   go, read back through unsigned char; bits no named member holds are
   masked off, as padding bits are unspecified (6.2.6.1p6) but in a static
   object (6.7.9p10). from case 16 on, fields read and stored (6.3.1.1p2,
   6.5.16.1p2); the cases C leaves undefined come last */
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

struct sb {
    unsigned u : 3;
    int i : 4;
    _Bool t : 1;
    unsigned w : 32;
};

struct wide {
    unsigned long long x : 40;
};

struct u31 {
    unsigned u : 31;
};

union pall {
    int *p;
    struct { unsigned long a : 64; } s;
};

union phalf {
    int *p;
    struct { unsigned long lo : 8, hi : 56; } s;
};

static struct pad sp = {5, 9};

struct adj mk(int k) {
    struct adj s = {k, k, k};
    return s;
}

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
    /* a field read after a list */
    if (k == 16) {
        struct adj s = {k - 13, k, k * 2};
        return s.a * 10000 + s.b * 100 + s.c;
    }
    /* stored from k and read back, modulo 2^width */
    if (k == 17) {
        struct adj s = {0, 0, 0};
        s.b = k;
        s.a = k;
        s.c = k;
        return s.a * 10000 + s.b * 100 + s.c;
    }
    /* a field narrower than int is an int, one of int's width unsigned */
    if (k == 18) {
        struct sb s = {0, 0, 0, 0};
        s.u = k;
        s.w = k - 16;
        return (s.u - 8 < 0) * 10 + (s.w - 8 < 0);
    }
    /* a value a signed field cannot hold wraps */
    if (k == 19) {
        struct sb s = {0, 0, 0, 0};
        s.i = k - 10;
        return 100 + s.i;
    }
    /* a _Bool field is 1 for any nonzero value */
    if (k == 20) {
        struct sb s = {0, 0, 0, 0};
        s.t = (unsigned long long)k << 32;
        return s.t * 10 + s.u;
    }
    if (k == 21) {
        struct adj s = {k % 8, k, 0};
        s.a += 7;
        s.b -= k + 1;
        s.c += k;
        s.c *= 3;
        return s.a * 10000 + s.b * 100 + s.c;
    }
    /* ++ and -- wrap at the width */
    if (k == 22) {
        struct adj s = {k - 15, 0, k + 233};
        int x = s.a++;
        int y = ++s.c;
        s.b--;
        return x * 1000000 + s.a * 10000 + s.b * 100 + s.c + y;
    }
    if (k == 23) {
        struct sb t = {0, 0, 0, 0};
        t.i = k - 31;
        t.i--;
        int a = t.i;
        t.i = k - 16;
        t.i++;
        return a * 100 + t.i + 50;
    }
    /* an assignment's value is the field's after the store */
    if (k == 24) {
        struct adj s = {0, 0, 0};
        struct sb t = {0, 0, 0, 0};
        int v = (s.c = k * 20);
        int w = (t.t = k);
        return v * 10 + w;
    }
    /* two fields of one byte are two objects (6.5p2) */
    if (k == 25) {
        struct adj s = {0, 0, 0};
        int v = (s.a = k) + (s.b = k);
        return v * 1000 + s.a * 100 + s.b;
    }
    if (k == 26) {
        struct adj s = {0, 0, 0};
        struct adj *p = &s;
        p->b = k;
        p->a = p->b + 1;
        return s.a * 100 + s.b;
    }
    if (k == 27) {
        struct adj a[3] = {{1, 2, 3}, {4, 5, 6}, {7, 8, 9}};
        a[1].b = k;
        a[2].c = a[1].b * 2;
        return a[1].b * 1000 + a[2].c + a[0].b * 100;
    }
    if (k == 28) return mk(k).b + mk(k).c * 100;
    if (k == 29) {
        const struct adj s = {k % 8, k, k + 1};
        return s.a * 10000 + s.b * 100 + s.c;
    }
    /* wider than int: clang computes at the declared type, gcc at 40 bits */
    if (k == 30) {
        struct wide w;
        w.x = (1ull << 40) - 1 + (unsigned)(k - 30);
        return (int)((w.x + 1) >> 32);
    }
    /* a pointer's bytes read through a bit-field expose its block, so a
       pointer rebuilt from them is one (TS 6010 4.2.5) */
    if (k == 31) {
        int x = k + 11;
        union pall c;
        c.p = &x;
        return *(int *)c.s.a;
    }
    if (k == 32) {
        int x = k + 10;
        union phalf c;
        c.p = &x;
        c.s.lo = c.s.lo;
        return *c.p;
    }
    /* undefined: a field no store reached */
    if (k == 33) {
        struct adj s;
        s.a = 1;
        if (s.c) return 1;
        return 2;
    }
    /* undefined: a store to a const object */
    if (k == 34) {
        const struct adj s = {1, 2, 3};
        struct adj *p = (struct adj *)&s;
        p->b = k;
        return s.b;
    }
    /* undefined: one field stored twice, unordered */
    if (k == 35) {
        struct adj s = {1, 2, 3};
        struct adj *p = &s, *q = &s;
        return (p->a = 1) + (q->a = 2);
    }
    /* undefined: a 31-bit unsigned field is an int (6.3.1.1p2), so ++ at
       its largest value overflows (6.5.3.1p2) */
    if (k == 36) {
        struct u31 s = {2147483647u};
        s.u++;
        return (int)s.u;
    }
    return 0;
}

/* from case 37 on, 6.5p7 on bit-field accesses: a bit-field is no
   member of its unit's type for the aggregate bullet */
struct bf {
    unsigned lo : 4;
    unsigned hi : 28;
};

struct h {
    int n;
    unsigned f : 3;
    unsigned g : 5;
};

struct h2 {
    int n;
    unsigned f : 3;
    unsigned g : 5;
};

struct w2 {
    struct h in;
};

struct pt {
    struct h a;
};

int g(int k) {
    /* undefined: a long read through a bit-field (6.5p7) */
    if (k == 37) {
        long la[2] = {k, 2};
        struct bf *p = (struct bf *)la;
        return (int)p->lo;
    }
    /* undefined: a struct h read through another struct type */
    if (k == 38) {
        struct h x = {1, 2, 3};
        struct h2 *p = (struct h2 *)&x;
        return (int)p->g;
    }
    /* undefined: a member object read and stored as another struct's */
    if (k == 39) {
        struct pt q = {{1, 2, 3}};
        return (int)((struct w2 *)&q.a)->in.g;
    }
    if (k == 40) {
        struct pt q = {{1, 2, 3}};
        ((struct w2 *)&q.a)->in.g = 5;
        return (int)q.a.g;
    }
    /* undefined: a long stored through a bit-field */
    if (k == 43) {
        long la[2] = {k, 2};
        struct bf *p = (struct bf *)la;
        p->lo = 3;
        return (int)la[0];
    }
    /* undefined: an unsigned object read and stored through a struct of
       unsigned bit-fields, which has no unsigned member (6.7.2.1p10) */
    if (k == 41) {
        unsigned raw = 0x1234u + (unsigned)k;
        struct bf *p = (struct bf *)&raw;
        return (int)p->lo * 1000 + (int)p->hi;
    }
    if (k == 42) {
        unsigned raw = 0x1234u + (unsigned)k;
        struct bf *p = (struct bf *)&raw;
        p->lo = 9;
        return (int)raw;
    }
    /* undefined: an unsigned array read and stored through a struct of
       bit-fields */
    if (k == 44) {
        unsigned ua[2] = {0x1234u + (unsigned)k, 2};
        struct bf *p = (struct bf *)ua;
        return (int)p->hi;
    }
    if (k == 45) {
        unsigned ua[2] = {0x1234u + (unsigned)k, 2};
        struct bf *p = (struct bf *)ua;
        p->lo = 7;
        return (int)ua[0];
    }
    return 0;
}

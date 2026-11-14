/* C11 6.3.2.1p4, 6.5.3.2, 6.3.2.3p8, 6.6p9: a function designator is a
   pointer to the function, by itself, by & and by * */
int g(int x) {
    return x + 1;
}

int h(int x) {
    return x * 2;
}

struct op {
    int (*fn)(int);
    int k;
};

static int (*const tab[3])(int) = {g, &h, *g};

/* 6.5.2.2p1: a callback, and one that takes a callback */
int apply(int (*fn)(int), int x) {
    return fn(x);
}

int twice(int (*ap)(int (*)(int), int), int (*fn)(int), int x) {
    return ap(fn, ap(fn, x));
}

union pun {
    long n;
    int (*fn)(int);
};

union code {
    int (*fn)(int);
    unsigned char *b;
};

static int acc;
static int calls;

void bump(int x) {
    acc += x;
}

int (*pick(int k))(int) {
    calls++;
    return k > 18 ? h : g;
}

enum dir { up, down };
enum side { left, right };
enum dir flip(enum dir d) {
    return d == up ? down : up;
}

static int (*gp)(int) = g;
static void (*vf)(int) = bump;

void bump10(int x) {
    acc += 10 * x;
}

int retarget(int x) {
    gp = h;
    vf = bump10;
    return x;
}

int f(int k) {
    int (*p)(int) = g;
    if (k == 0) return (p == g) + (p == &g) * 2 + (p == *g) * 4 + (p == **g) * 8;
    if (k == 1) { int (*q)(int) = h; return (p == q) * 10 + (p != q); }
    if (k == 2) { int (*z)(int) = 0; return (z == 0) * 100 + (p != 0) * 10 + (z == (int (*)(int))0); }
    if (k == 3) { int (*const c)(int) = &h; return (c == h) * 10 + (c != g); }
    if (k == 4) {
        int (*t[3])(int) = {g, h, g};
        return (t[k - 4] == g) * 100 + (t[k - 3] == h) * 10 + (t[k - 2] == p);
    }
    if (k == 5) { struct op o = {h, 3}; struct op *po = &o; return (o.fn == h) * 10 + (po->fn != g) + o.k * 100; }
    /* a byte copy keeps the pointer (TS 6010) */
    if (k == 6) {
        int (*q)(int) = 0;
        unsigned char *d = (unsigned char *)&q;
        unsigned char *s = (unsigned char *)&p;
        for (int i = 0; i < (int)sizeof p; i++) d[i] = s[i];
        return (q == g) * 10 + (q != h);
    }
    if (k == 7) return (tab[0] == g) * 100 + (tab[1] == h) * 10 + (tab[2] == g);
    /* 6.3.2.3p8: there and back compares equal; void (*)(void), as
       -Wcast-function-type takes no other type without a warning */
    if (k == 8) {
        void (*v)(void) = (void (*)(void))p;
        int (*b)(int) = (int (*)(int))v;
        return (b == g) * 10 + (v != (void (*)(void))h);
    }
    if (k == 9) { int (*q)(int) = k > 8 ? g : h; int (*r)(int) = k > 9 ? g : &h; return (q == g) * 10 + (r == h); }
    /* 6.5.2.2p1, 6.5.3.2p4: fp(x) and (*fp)(x) call the function */
    if (k == 10) return p(k);
    if (k == 11) return (*p)(k) + (**p)(1);
    if (k == 12) { int (*t[2])(int) = {h, g}; return tab[1](k) + tab[2](1) + t[0](100); }
    if (k == 13) { struct op o = {h, 3}; struct op *po = &o; return o.fn(k) + po->fn(o.k); }
    if (k == 14) return (k > 13 ? g : h)(k) + (k > 20 ? g : h)(1);
    if (k == 15) return apply(h, k) + apply(g, 1);
    if (k == 16) return twice(apply, h, k);
    if (k == 17) {
        int (*q)(int) = 0;
        unsigned char *d = (unsigned char *)&q;
        unsigned char *s = (unsigned char *)&p;
        for (int i = 0; i < (int)sizeof p; i++) d[i] = s[i];
        return q(k);
    }
    if (k == 18) { void (*vb)(int) = bump; acc = 0; vb(k); (*vb)(2); return acc; }
    /* the callee's and the arguments' side effects before the call */
    if (k == 19) {
        int i = 0, j = 5;
        int (*t2[2])(int) = {g, h};
        int r = t2[i++](j++);
        return pick(k)(r) * 100 + i * 10 + j + calls;
    }
    /* 6.5.9p2: (void *)0 is a null pointer constant, either side */
    if (k == 20) {
        int (*z)(int) = 0;
        return (z == (void *)0) * 1000 + ((void *)0 == z) * 100 + (p != (void *)0) * 10 + ((void *)0 != p);
    }
    /* 6.2.1p4: a local hides a function to its block's end only */
    if (k == 21) {
        int r = 0;
        { int (*g)(int) = h; r += g(k); }
        for (int i = 0; i < 2; i++) { r += h(1); int h = 5; r += h; }
        int (*q)(int) = g;
        return r + (q != h) * 1000;
    }
    /* undefined: 6.3.2.3p8, a type the function's is not compatible with */
    if (k == 22) {
        int (*bad)(int, int) = (int (*)(int, int))p;
        return bad(k, 1);
    }
    /* undefined: an address no function is at */
    if (k == 23) {
        union pun u;
        u.n = 64;
        return u.fn(k);
    }
    /* undefined: 6.5.3.2p4, a null pointer */
    if (k == 24) {
        int (*z)(int) = 0;
        return z(k);
    }
    /* undefined: a store into a function, a fault under gcc and clang */
    if (k == 25) {
        union code u;
        u.fn = g;
        *u.b = 0;
        return u.fn(k);
    }
    /* an enum in a function's type */
    if (k == 26) {
        enum dir (*fl)(enum dir) = flip;
        return (fl(up) == down) * 100 + (int)fl(down) * 10 + (int)fl(fl(down));
    }
    /* 6.5.2.2p10 leaves the order open; gcc and clang read the callee
       before an argument's call, in each call position */
    if (k == 27) {
        gp = g;
        int r = gp(retarget(k));
        gp = g;
        r = gp(retarget(r));
        gp = g;
        r = r * 10 + gp(retarget(1));
        vf = bump;
        acc = 0;
        vf(retarget(3));
        return r * 100 + acc;
    }
    /* 6.3.1.2, 6.5.16.1p1: to _Bool, compared with null */
    if (k == 28) {
        int (*z)(int) = 0;
        _Bool a = (_Bool)p, b = p, c = z, d = 1, e = 0;
        d = z;
        e = p;
        return a * 10000 + b * 1000 + c * 100 + d * 10 + e + (_Bool)z * 5;
    }
    /* TS 6010: a read at an integer type exposes the function's block, so
       a pointer rebuilt from those bytes calls it */
    if (k == 29) {
        union pun u, v;
        u.fn = g;
        long n = u.n;
        v.n = n;
        return v.fn(k);
    }
    /* undefined: 6.5.2.2p9, another enum in the type; not trapped, as
       enums are resolved before the run */
    if (k == 30) {
        enum dir (*fs)(enum side) = (enum dir (*)(enum side))flip;
        return (int)fs(left);
    }
    /* undefined: an address past a function's own */
    if (k == 31) {
        union pun u, v;
        u.fn = g;
        long n = u.n;
        v.n = n + 1;
        return v.fn(k);
    }
    /* undefined: 6.3.2.3p8, one arity, another parameter or result type */
    if (k == 32) {
        long (*q)(long) = (long (*)(long))p;
        return (int)q(k);
    }
    if (k == 33) {
        unsigned (*q)(int) = (unsigned (*)(int))p;
        return (int)q(k);
    }
    if (k == 34) {
        int (*q)(unsigned) = (int (*)(unsigned))p;
        return q(1u);
    }
    return 0;
}

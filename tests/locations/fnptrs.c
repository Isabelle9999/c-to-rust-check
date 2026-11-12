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
    return 0;
}

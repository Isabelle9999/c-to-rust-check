/* C11 6.2.5p19, 6.3.2.2, 6.3.2.3p1 and p7: void functions, void
   expressions and pointers to void */
struct pt {
    int x;
    int y;
};

union pbytes {
    int *p;
    unsigned char b[8];
};

static int n;

static void bump(int *p) {
    *p += 1;
    n++;
}

static void early(int *p, int k) {
    for (int i = 0; i < 10; i++) {
        if (i == k) return;
        *p += 1;
    }
}

/* a generic byte routine, as memcpy's callers use one */
static void swap(void *a, void *b, int size) {
    unsigned char *x = a;
    unsigned char *y = b;
    for (int i = 0; i < size; i++) {
        unsigned char t = x[i];
        x[i] = y[i];
        y[i] = t;
    }
}

static void *pick(void *a, void *b, int k) {
    return k ? a : b;
}

int f(int k) {
    int a = k;
    int zero = k - k;
    int w[2] = {0x04030201, 0x08070605};
    if (k == 0) { bump(&a); early(&a, 3); return a * 10 + n; }
    if (k == 1) { void *v = &a; int *p = v; *p = 7; return a; }
    if (k == 2) { int b = 5; swap(&a, &b, sizeof a); return a * 10 + b; }
    if (k == 3) {
        struct pt s = {1, 2};
        struct pt t = {3, 4};
        swap(&s, &t, sizeof s);
        return s.x * 1000 + s.y * 100 + t.x * 10 + t.y;
    }
    if (k == 4) {
        (void)a;
        (void)bump(&a);
        a > 4 ? (void)bump(&a) : (void)0;
        int r = (bump(&a), a); return r * 10 + n;
    }
    if (k == 5) {
        void *p = &w[0];
        void *q = &w[1];
        return (p < q) * 100 + (p == (void *)&w[0]) * 10 + (pick(0, p, 0) == p);
    }
    if (k == 6) { const void *c = &w[1]; const unsigned char *b = c; return b[0] + b[3]; }
    if (k == 7) { int *m = (int *)((char *)w + 1); return *m; }
    if (k == 8) { int *p = pick(&a, &zero, a); const void *c = p; return c == &a; }
    if (k == 9) { int *m = (int *)((char *)w + 2); return *m; }
    if (k == 10) { (void)(k / zero); return 1; }
    /* a pointer copied byte by byte keeps its object (TS 6010) */
    if (k == 11) { int b = 9; int *p = &a; int *q = &b; swap(&p, &q, sizeof p); return *p * 10 + *q; }
    if (k == 12) {
        struct pt s = {1, 2};
        struct pt *ps = &s;
        struct pt *pz = 0;
        swap(&ps, &pz, sizeof ps);
        return pz->y * 10 + (ps == 0);
    }
    if (k == 13) {
        union pbytes u;
        union pbytes v;
        u.p = &a;
        for (int i = 0; i < 8; i++) v.b[i] = u.b[i];
        return *v.p;
    }
    /* one past the end, rebuilt, still points into w */
    if (k == 14) {
        int *e = w + 2;
        int *q = 0;
        swap(&e, &q, sizeof e);
        return *(q - 1);
    }
    if (k == 15) { void *v = (char *)w + 1; int *m = v; return *m; }
    if (k == 16) { int *q = &a; return *(k ? q : (void *)0); }
    if (k == 17) { void *v = &a; void *u = &*v; return *(int *)u; }
    return 0;
}

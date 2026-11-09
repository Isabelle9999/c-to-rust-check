/* surface | byte_swap | int byte_swap(int a, int b) */
/* hand-written: generic byte routines over void *, as callers of memcpy
   and qsort write them: a selection sort of ints and one of pointers to
   ints, each swap a byte loop, so the pointers are rebuilt from their
   bytes; a struct holding a pointer copied the same way */
struct rec {
    int *p;
    int k;
};

static void swap_bytes(void *x, void *y, unsigned long n) {
    unsigned char *p = x;
    unsigned char *q = y;
    for (unsigned long i = 0; i < n; i++) {
        unsigned char t = p[i];
        p[i] = q[i];
        q[i] = t;
    }
}

static void copy_bytes(void *dst, const void *src, unsigned long n) {
    unsigned char *d = dst;
    const unsigned char *s = src;
    for (unsigned long i = 0; i < n; i++) d[i] = s[i];
}

static int at(const void *p) {
    const int *q = p;
    return *q;
}

int byte_swap(int a, int b) {
    int v[4] = {a, b, a ^ b, a & b};
    int *ps[4] = {&v[0], &v[1], &v[2], &v[3]};
    for (int i = 0; i < 3; i++) {
        int m = i;
        for (int j = i + 1; j < 4; j++)
            if (v[j] < v[m]) m = j;
        if (m != i) swap_bytes(&v[i], &v[m], sizeof v[0]);
    }
    for (int i = 0; i < 3; i++) {
        int m = i;
        for (int j = i + 1; j < 4; j++)
            if (*ps[j] > *ps[m]) m = j;
        if (m != i) swap_bytes(&ps[i], &ps[m], sizeof ps[0]);
    }
    struct rec r = {ps[1], 7};
    struct rec c;
    copy_bytes(&c, &r, sizeof r);
    (void)r;
    void *lo = &v[0];
    void *hi = &v[3];
    unsigned h = (unsigned)(lo < hi);
    for (int i = 0; i < 4; i++) h = h * 31u + (unsigned)v[i] + 3u * (unsigned)at(ps[i]);
    h = h * 31u + (unsigned)*c.p + (unsigned)c.k + (unsigned)(c.p == ps[1]);
    return (int)(h >> 1);
}

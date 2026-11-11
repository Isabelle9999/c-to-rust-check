/* one input per trap class a validated program can reach; each is
   undefined behavior in C */
struct pt {
    int x;
    int y;
};

int fall(int k) {
    if (k > 100) {
        return k;
    }
}

/* overflows inside a call, so detection mode must reach the callee */
int scaled(int k) {
    return k * 2147483647;
}

int *dangle(int k) {
    int v = k;
    int *p = &v;
    return p;
}

int f(int k) {
    int a[3];
    int b[3];
    a[0] = k;
    b[0] = k;
    int zero = k - k;
    const int c = k;
    struct pt s;
    struct pt *np = 0;
    int u;
    if (k == 1) return k / zero;
    if (k == 2) return k % zero;
    if (k == 3) return k << (k + 40);
    if (k == 4) return (-2147483647 - 1 + k - 4) / -1;
    if (k == 5) return a[k];
    if (k == 6) return u;
    if (k == 7) return np->x;
    if (k == 8) return *dangle(k);
    if (k == 9) { struct pt *q = &s + 1; return q->x; }
    if (k == 10) { int *w = (int *)&c; *w = 1; return c; }
    if (k == 11) return s.y;
    if (k == 12) { int *q = a + 4; return q == a; }
    if (k == 13) { int *d = dangle(k); return d == a; }
    if (k == 14) return a < b;
    if (k == 15) return fall(k);
    if (k == 16) return scaled(k);
    if (k == 17) return (k - 18) << 1;
    if (k == 18) return k << 30;
    /* not a trap: an object past the 16 MiB limit ends the run */
    if (k == 19) { char big[16777217]; big[0] = 1; return big[0]; }
    if (k == 20) return k++ + k;
    if (k == 21) { char *s = "ab"; s[0] = 'x'; return s[0]; }
    if (k == 22) { int w[2] = {k, k}; int *q = (int *)((char *)w + 1); return *q; }
    if (k == 23) { _Bool t = 1; *(unsigned char *)&t = 2; return t; }
    if (k == 24) { int v = k; unsigned char n = (unsigned char)&v; return n; }
    if (k == 25) { int v = k; short *q = (short *)&v; return *q; }
    /* the alias check defers to the access's own trap: a read one past the
       end of an array, a read of a dead object through short *, and a read
       and a write starting at an array's last element but running past its
       end, which the range the check needs covers whole */
    if (k == 26) { int *q = a + 3; return *q; }
    if (k == 27) { short *q = 0; { int v = k; q = (short *)&v; } return *q; }
    if (k == 28) { int w[5]; w[4] = k; long *q = (long *)&w[4]; return (int)*q; }
    if (k == 29) { int w[5]; long *q = (long *)&w[4]; *q = 1; return w[4]; }
    return 0;
}

int id(int v) {
    return v;
}
int ret_indet(int k) {
    int y;
    int *q = &y;
    if (k == 0) *q = 0;
    return *q;
}
int f(int a[], int n, int k) {
    int x;
    int *p = &x;
    int *u;
    int **pu = &u;
    if (k == 0) { *p = 0; *pu = p; }
    int r = 0;
    if (k == 1) { if (*p) r = 1; }
    if (k == 2) { while (*p) break; }
    if (k == 3) { do { r = 1; } while (*p); }
    if (k == 4) { for (; *p; ) break; }
    if (k == 5) r = *p ? k : r;
    if (k == 6) r = *p && k;
    if (k == 7) r = *p || k;
    if (k == 8) { switch (*p) { case 1: r = 1; break; default: break; } }
    if (k == 9) r = **pu;
    if (k == 10) **pu = 1;
    if (k == 11) r = a[*p & 3];
    if (k == 12) a[*p & 3] = 1;
    if (k == 13) r = k / *p;
    if (k == 14) r = k % *p;
    if (k == 15) r = id(*p);
    if (k == 16) r = ret_indet(k);
    if (k == 17) { int t = *p; a[1] = t; }
    if (k == 18) a[1] = *p * 2 + 1;
    if (k == 19) a[1] = 1 << (*p & 7);
    if (k == 20) a[1] = (short)*p;
    if (k == 21) a[1] = *p < 3;
    if (k == 22) a[1] = k && *p;
    if (k == 23) *p = *p + 1;
    if (k == 24) a[0] = *p;
    return r + n;
}

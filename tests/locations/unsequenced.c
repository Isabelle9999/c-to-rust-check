/* C11 6.5p2: an object written by one evaluation and read or written by
   another with no order between them; the odd inputs of f are undefined
   and trap where the expression is, the even ones are defined */
struct pr {
    int x;
    int y;
};

int store_inc(int *p, int *q) {
    *p = (*q)++;
    return *p;
}

int id(int v) {
    return v;
}

int copy_next(int *p, int *q) {
    *p++ = *q++;
    return *(p - 1);
}

int f(int k) {
    int i = k;
    int x = k;
    int y = k;
    int a[4];
    a[0] = 0;
    a[1] = 1;
    a[2] = 2;
    a[3] = 3;
    if (k == 1) { i = i++ + 1; return i; }
    if (k == 2) return store_inc(&x, &y);
    if (k == 3) { i = 1; a[i] = i++; return a[1]; }
    if (k == 4) return copy_next(&x, &y);
    if (k == 5) return store_inc(&x, &x);
    if (k == 6) { i = i + 1; x = x * 2; a[i - 6] = a[i - 7]; return i + x + a[1]; }
    if (k == 7) return (x && (x = 0)) + x;
    if (k == 8) return ((k > 100) ? i++ : 0) + i;
    if (k == 9) return ((k > 1) ? i++ : 0) + i;
    if (k == 10) { int *p = &x; return (*p = 1) + y; }
    if (k == 11) { int *p = &x; return (*p = 1) + x; }
    if (k == 12) return (x = 3, x + 1) + y;
    if (k == 13) return i++ + i++;
    if (k == 14) { x = id(x++); return x; }
    if (k == 15) { x += id(x++); return x; }
    if (k == 16) { x = (x++, 5); return x; }
    if (k == 17) { x = (k > 1) ? x++ : 0; return x; }
    if (k == 18) { i = (i++ && 1); return i; }
    if (k == 19) { i = 0; a[0] = 1; return (a[i] && (i = 1)) + (a[0] = 5); }
    if (k == 20) { i = 0; a[0] = 1; return (a[i] && (i = 1)) + (a[1] = 5); }
    if (k == 21) { int j = 1; a[0] = 0; return ((j && a[0]) || (j = 0)) + (a[0] = 7); }
    if (k == 22) { int j = 0; a[0] = 0; return ((j && a[0]) || (j = 1)) + (a[0] = 7); }
    if (k == 23) { a[0] = 0; a[a[0]++]++; return a[0]; }
    if (k == 24) { a[0] = 1; a[a[0]++]++; return a[1] * 10 + a[0]; }
    if (k == 25) { a[0] = 0; return a[a[0]++]++; }
    if (k == 26) { int t; i = 0; return (t = (i ? a[1] : 0), i = 1, t) + (a[1] = 9); }
    if (k == 27) { int t; i = 1; return (t = (i ? a[1] : 0), i = 0, t) + (a[1] = 9); }
    if (k == 28) { a[1] = (k > 0) ? a[0]++ : 0; return a[0] * 10 + a[1]; }
    if (k == 29) { int t; a[0] = 0; t = a[a[0]++]; return t; }
    if (k == 30) { a[a[0]] = id(a[1] = 5); return a[0] + a[1]; }
    if (k == 31) { a[0] = 0; return a[a[0]++]; }
    if (k == 32) return (k && (a[0] = 1)) + a[1];
    if (k == 33) { int z = 0; return ((1 / z + a[k]) && (i = 1)) + (a[0] = 5); }
    if (k == 34) { struct pr s; struct pr t; t.x = k; t.y = 2; s.x = 0; s.y = 0; return (s = t).x; }
    if (k == 35) { struct pr s; struct pr t; t.x = 1; t.y = 2; s.x = 0; s.y = 0; return (s = t).x + s.y; }
    if (k == 36) { int * const p = &x; return (k > 99 ? (*p)++ : 0) + x; }
    if (k == 37) { int * const p = &x; return (k > 1 ? (*p)++ : 0) + x; }
    if (k == 38) { struct pr s; struct pr t; t.x = 1; t.y = 2; s.x = 0; s.y = 0; return (s = t).y + 1; }
    if (k == 39) { if (1 / 0) { } return 1; }
    if (k == 40) { struct pr b[2]; struct pr t; t.x = k; t.y = 2; return (b[0] = t).x; }
    if (k == 41) { struct pr b[2]; struct pr t; t.x = 1; t.y = 2; b[0].y = 0; return (b[0] = t).x + b[0].y; }
    if (k == 42) return (k ? *a : 0) + (a[1] = 5);
    if (k == 43) { long la[1]; int lb[2]; long *p = la; int *q = lb; lb[0] = 0; la[0] = 0; return p[k - 42] + (q[0] = 1); }
    return 0;
}

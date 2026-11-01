/* C11 6.5p2: an object written by one evaluation and read or written by
   another with no order between them; the odd inputs of f are undefined
   and trap where the expression is, the even ones are defined */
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
    return 0;
}

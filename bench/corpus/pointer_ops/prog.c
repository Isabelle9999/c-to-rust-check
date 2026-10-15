/* surface | pointer_ops | int pointer_ops(int n) */
/* hand-written: pointers to locals and to a parameter, passed to and
   returned from functions, stored through, compared, and converted to
   _Bool; a pointer to a pointer and to a const object; one object per
   loop iteration */
int swap(int *a, int *b) {
    int t = *a;
    *a = *b;
    *b = t;
    return t;
}

int *pick(int *a, int *b, int c) {
    return c ? a : b;
}

int bump(int **pp, int d) {
    **pp += d;
    return d;
}

int twice(int v) {
    int *p = &v;
    *p *= 2;
    return v;
}

int pointer_ops(int n) {
    int x = n;
    int y = 3;
    int *p = &x;
    int *q = &y;
    swap(p, q);
    *pick(p, q, n > 0) += 10;
    bump(&p, 2);
    const int k = 7;
    const int *cp = pick(&x, &y, n % 2);
    int s = *cp + twice(n) + *&k;
    for (int i = 0; i < 3; i++) {
        int z = i * n;
        int *r = &z;
        (*r)++;
        s += *r;
    }
    _Bool b = q;
    int e = (p == &x) + 2 * (q != 0) + 4 * !p + 8 * (cp == &y);
    return x * 1000 + y * 10 + s + b + e * 100000;
}

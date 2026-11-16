/* surface | fn_sort | int fn_sort(int a, int b) */
/* hand-written: an insertion sort taking its comparator through a
   parameter, as callers of qsort write one, over a small local array
   filled from b; ascending or descending as a's sign chooses, the
   checksum weighting each element by its place */
static int asc(const int *x, const int *y) {
    return (*x > *y) - (*x < *y);
}

static int desc(const int *x, const int *y) {
    return (*y > *x) - (*y < *x);
}

static void isort(int *v, int n, int (*cmp)(const int *, const int *)) {
    for (int i = 1; i < n; i++) {
        int x = v[i];
        int j = i;
        while (j > 0 && cmp(&v[j - 1], &x) > 0) {
            v[j] = v[j - 1];
            j--;
        }
        v[j] = x;
    }
}

int fn_sort(int a, int b) {
    int v[7];
    unsigned s = (unsigned)b;
    for (int i = 0; i < 7; i++) {
        s = s * 1103515245u + 12345u;
        v[i] = (int)(s >> 16) % 100 - 50;
    }
    isort(v, 7, a < 0 ? desc : asc);
    unsigned h = 0;
    for (int i = 0; i < 7; i++) h = h * 31u + (unsigned)v[i] * (unsigned)(i + 1);
    return (int)(h >> 1);
}

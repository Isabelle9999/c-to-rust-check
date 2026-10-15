#include <stdio.h>
/* reads one int k and prints f(k): cases 1-10 and 18 are undefined (an
   index past its array, pointer arithmetic or a read outside the block,
   an indeterminate element, a dangling pointer, a row past the array) and
   some sanitizer build reports each; the others are defined; f is
   tests/locations/arrays.c's */
enum hue { RED, GREEN, BLUE };
int sum(const int *p, int n) {
    int s = 0;
    for (int i = 0; i < n; i++)
        s += p[i];
    return s;
}
int row(int m[][3], int i) {
    return m[i][0] + m[i][2];
}
int first(int *pa[]) {
    return *pa[0] + *pa[1];
}
int setfirst(int *const p, int n) {
    p[0] = n;
    return p[0];
}
int f(int k) {
    int a[2][3];
    int v[3];
    int *b[2];
    int *d = v;
    for (int i = 0; i < 3; i++) {
        v[i] = i + 1;
        a[0][i] = i;
        a[1][i] = 10 * i;
    }
    b[0] = &v[0];
    b[1] = &v[2];
    if (k >= 9) { int t[2]; d = t; }
    int r = 0;
    if (k == 1) r = a[1][k + 2];
    if (k == 2) r = a[k][0];
    if (k == 3) a[0][k - 4] = 1;
    if (k == 4) r = *(v + k);
    if (k == 5) r = *(v + (k - 2));
    if (k == 6) r = row(a, k - 4);
    if (k == 7) r = *&v[k - 3];
    if (k == 8) { int u[2]; u[0] = 1; if (u[k - 7]) r = 1; }
    if (k == 9) r = *(d + 1);
    if (k == 10) r = *d;
    if (k == 11) r = sum(v, 3);
    if (k == 12) r = row(a, 1);
    if (k == 13) r = first(b);
    if (k == 14) { v[1] += 5; v[1]++; r = v[1]; }
    if (k == 15) r = sum(a[1], 3);
    if (k == 16) { int (*m)[3] = a; r = m[1][1] + (*m)[2]; }
    if (k == 17) { int (*rp)[3] = a + 1; r = (*rp == 0) + 2 * (*rp != 0); }
    if (k == 18) { int (*rp)[3] = a + 2; r = (*rp)[k - 18]; }
    if (k == 19) { enum hue c[3]; c[1] = BLUE; r = c[1]; }
    if (k == 20) r = setfirst(v, 9);
    return r;
}
int main(void) {
    int k;
    if (scanf("%d", &k) != 1) return 1;
    printf("%d\n", f(k));
    return 0;
}

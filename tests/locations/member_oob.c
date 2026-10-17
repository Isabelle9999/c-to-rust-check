struct pair { int x; int y; };
int f(int k) {
    struct pair a[2];
    a[0].x = k; a[1].x = k;
    struct pair *p = a + 2;
    int *q = &p->y;
    return q == q ? k : 0;
}

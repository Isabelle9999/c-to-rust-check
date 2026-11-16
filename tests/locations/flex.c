/* C11 6.7.2.1p18: flexible array members. sizeof leaves the array out,
   with the padding after it; an allocation gives it room; a declared object
   has none past its size. cases 0 to 6 are defined, 7 and 8 undefined */
void *malloc(unsigned long);
void *realloc(void *, unsigned long);
void free(void *);
struct a {
    int n;
    char a[];
};
struct b {
    char c;
    int a[];
};
struct c {
    long n;
    char c;
    int a[];
};
int f(int k) {
    /* sizeof, the member's offset and _Alignof */
    if (k == 0) {
        struct a s;
        s.n = k;
        unsigned char *p = (unsigned char *)&s;
        return (int)sizeof(struct a) * 100 + (int)((unsigned char *)s.a - p) * 10 + (int)_Alignof(struct a);
    }
    if (k == 1) {
        struct b s;
        s.c = 1;
        unsigned char *p = (unsigned char *)&s;
        return (int)sizeof(struct b) * 100 + (int)((unsigned char *)s.a - p) * 10 + (int)_Alignof(struct b);
    }
    if (k == 2) {
        struct c s;
        s.n = k;
        unsigned char *p = (unsigned char *)&s;
        return (int)sizeof(struct c) * 100 + (int)((unsigned char *)s.a - p) * 10 + (int)_Alignof(struct c);
    }
    /* room for n elements, filled and summed */
    if (k == 3) {
        int n = k + 2;
        struct c *p = malloc(sizeof(struct c) + n * sizeof(int));
        p->n = n;
        p->c = 'x';
        for (int i = 0; i < n; i++)
            p->a[i] = i * i + 1;
        int s = 0;
        for (int i = 0; i < p->n; i++)
            s += p->a[i];
        s += (int)p->n * 100 + p->c;
        free(p);
        return s;
    }
    /* a copy leaves the array out */
    if (k == 4) {
        struct a *p = malloc(sizeof(struct a) + 2);
        struct a *q = malloc(sizeof(struct a) + 2);
        p->n = 7;
        p->a[0] = 3;
        p->a[1] = 4;
        q->n = 0;
        q->a[0] = 5;
        q->a[1] = 6;
        *q = *p;
        int r = q->n * 100 + q->a[0] * 10 + q->a[1];
        free(p);
        free(q);
        return r;
    }
    /* realloc grows one */
    if (k == 5) {
        struct b *p = malloc(sizeof(struct b) + 2 * sizeof(int));
        p->c = 2;
        p->a[0] = 1;
        p->a[1] = 2;
        p = realloc(p, sizeof(struct b) + 4 * sizeof(int));
        p->a[2] = 3;
        p->a[3] = 4;
        p->c = 4;
        int r = p->c * 100 + p->a[0] + p->a[1] * 2 + p->a[2] * 3 + p->a[3] * 4;
        free(p);
        return r;
    }
    /* an element in a declared object's padding after the member */
    if (k == 6) {
        struct c s;
        s.n = 1;
        s.c = 2;
        s.a[0] = k;
        int *q = s.a;
        return (int)s.n * 100 + s.c * 10 + *q;
    }
    /* past the allocation */
    if (k == 7) {
        int n = k - 5;
        struct b *p = malloc(sizeof(struct b) + n * sizeof(int));
        p->c = 1;
        p->a[0] = 1;
        p->a[1] = 2;
        return p->a[n];
    }
    /* past a declared object's block */
    if (k == 8) {
        struct a s;
        s.n = k;
        char *q = s.a;
        return q[k - 8];
    }
    return 0;
}

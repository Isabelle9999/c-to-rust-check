/* C11 7.22.3: malloc, calloc, realloc and free. Cases 0 to 10 are the ones
   C defines the same way everywhere, so a native build runs them, case 10
   keeping its block for the leak report; case 11 is defined but
   implementation-defined (7.22.3.5); 12 to 17 and 35 to 37 are the ones C
   leaves undefined; 18 to 34, 38 and 39 are defined, placed last so no line moves */
void *malloc(unsigned long);
void *calloc(unsigned long, unsigned long);
void *realloc(void *, unsigned long);
void free(void *);
struct m { char tag; int v; };
struct pt {
    int x;
    int y;
};
struct o { struct pt a; int z; }; struct s1 { int a[2]; }; struct nd { char t; long v; };
/* a buffer grown as it is filled, as a growable array grows */
static int grown(int n) {
    int *b = 0;
    int cap = 0;
    int s = 0;
    for (int i = 0; i < n; i++) {
        if (i == cap) {
            cap = cap ? cap * 2 : 1;
            b = realloc(b, (unsigned long)cap * sizeof(int));
        }
        b[i] = i + 1;
    }
    for (int i = 0; i < n; i++) s += b[i];
    free(b);
    return s;
}
union u { int i; short s; }; union w { struct pt s; long l; }; union ar { int a[2]; short s[4]; }; union u2 { int a[2]; short s[2][2]; };
int f(int k) {
    /* a block written and read */
    if (k == 0) { int *p = malloc(sizeof(int)); *p = k + 1; int r = *p; free(p); return r; }
    /* calloc's bytes are zero */
    if (k == 1) {
        unsigned char *c = calloc(4, 1);
        int r = c[0] + c[1] + c[2] + c[3] + k;
        free(c);
        return r;
    }
    /* realloc keeps the first elements and grows */
    if (k == 2) {
        int *p = malloc(2 * sizeof(int));
        p[0] = 3;
        p[1] = 4;
        p = realloc(p, 4 * sizeof(int));
        p[2] = 5;
        p[3] = 6;
        int r = p[0] + p[1] + p[2] + p[3];
        free(p);
        return r;
    }
    /* a buffer grown in a loop and freed */
    if (k == 3) return grown(5);
    /* realloc of a null pointer allocates */
    if (k == 4) { int *p = realloc(0, sizeof(int)); *p = k + 1; int r = *p; free(p); return r; }
    /* a zero size gives a pointer that frees */
    if (k == 5) { void *p = malloc(0); int r = (p != 0) + k; free(p); return r; }
    /* free of a null pointer does nothing */
    if (k == 6) { free(0); return k; }
    /* the bytes of a block read through unsigned char * */
    if (k == 7) {
        int *p = malloc(sizeof(int));
        *p = 0x04030201;
        unsigned char *b = (unsigned char *)p;
        int r = b[0] + b[3];
        free(p);
        return r;
    }
    /* a struct in an allocated block, one member written through a pointer
       to it and read back through the member */
    if (k == 8) {
        struct pt *p = malloc(sizeof(struct pt));
        int *q = &p->x;
        *q = k;
        p->y = k + 1;
        int r = p->x * 10 + p->y;
        free(p);
        return r;
    }
    /* a block's pointer through unsigned long and back (TS 6010 4.3) */
    if (k == 9) {
        int *p = malloc(sizeof(int));
        *p = k + 1;
        unsigned long a = (unsigned long)p;
        int *q = (int *)a;
        int r = *q;
        free(q);
        return r;
    }
    /* the one case that leaves its block allocated */
    if (k == 10) { int *p = malloc(sizeof(int)); *p = k + 1; return *p; }
    /* realloc to zero frees and gives a null pointer, as this allocator
       does; C11 leaves the answer to the implementation */
    if (k == 11) { int *p = malloc(sizeof(int)); p[0] = k; return realloc(p, 0) == 0; }
    /* a read after free */
    if (k == 12) { int *p = malloc(sizeof(int)); *p = k; free(p); return *p; }
    /* a second free */
    if (k == 13) { int *p = malloc(sizeof(int)); free(p); free(p); return k; }
    /* free of a local's address */
    if (k == 14) { int v = k; free(&v); return v; }
    /* free of an interior pointer */
    if (k == 15) { int *p = malloc(2 * sizeof(int)); free(p + 1); return k; }
    /* a write one past the block */
    if (k == 16) { int *p = malloc(sizeof(int)); p[1] = k; free(p); return k; }
    /* an allocated int read through short * (6.5p7) */
    if (k == 17) {
        int *p = malloc(sizeof(int));
        *p = k;
        short *q = (short *)p;
        int r = *q;
        free(p);
        return r;
    }
    /* a short copied byte by byte over a stored int, then read through
       short *: a character store leaves the bytes it writes untyped (6.5p6) */
    if (k == 18) {
        int *p = malloc(sizeof(int));
        *p = k;
        short s = k + 2;
        unsigned char *d = (unsigned char *)p;
        unsigned char *c = (unsigned char *)&s;
        for (int i = 0; i < 2; i++) d[i] = c[i];
        short *q = (short *)p;
        int r = *q;
        free(p);
        return r;
    }
    /* a calloc'd struct with only its second member stored, copied whole:
       its first member's bytes have no effective type (6.5p6) */
    if (k == 19) {
        struct pt *p = calloc(1, sizeof *p);
        p->y = k;
        struct pt t = *p;
        free(p);
        return t.x + t.y;
    }
    /* a struct whose first member is a char, built member by member and
       copied: a character store types nothing */
    if (k == 20) {
        struct m *p = malloc(sizeof *p);
        p->tag = 'a';
        p->v = k;
        struct m t = *p;
        free(p);
        return t.tag + t.v;
    }
    /* elements of a calloc'd array of structs, only their second members
       stored, each copied whole */
    if (k == 21) {
        struct pt *a = calloc(4, sizeof *a);
        for (int i = 0; i < 4; i++) a[i].y = i;
        int r = 0;
        for (int i = 0; i < 4; i++) { struct pt t = a[i]; r += t.x + t.y; }
        free(a);
        return r;
    }
    /* a struct member copied out of a calloc'd struct whose later member
       alone is stored */
    if (k == 22) {
        struct o *p = calloc(1, sizeof *p);
        p->z = k;
        struct pt t = p->a;
        int r = t.x + t.y + p->z;
        free(p);
        return r;
    }
    /* a union member read after another member was stored in allocated
       storage (6.5.2.3p3) */
    if (k == 23) {
        union u *p = malloc(sizeof *p);
        p->i = 65537;
        int r = p->s;
        free(p);
        return r;
    }
    /* untyped bytes beside a stored array element, read through short * */
    if (k == 24) {
        struct s1 *p = calloc(1, sizeof *p);
        p->a[1] = 5;
        short *q = (short *)p;
        int r = *q;
        free(p);
        return r;
    }
    if (k == 25) {
        struct s1 *p = calloc(1, sizeof *p);
        p->a[0] = 5;
        short *q = (short *)&p->a[1];
        int r = *q;
        free(p);
        return r;
    }
    /* untyped bytes inside a union beside a stored struct member */
    if (k == 26) {
        union w *p = calloc(1, sizeof *p);
        p->s.x = 1;
        short *q = (short *)((char *)p + 4);
        int r = *q;
        free(p);
        return r;
    }
    /* a member read whose bytes an int store typed, beside a short store */
    if (k == 27) {
        struct pt *p = calloc(1, sizeof *p);
        int *q = (int *)p;
        q[1] = 1;
        short *h = (short *)q;
        *h = 2;
        int r = p->y;
        free(p);
        return r;
    }
    /* a union member stored through a pointer to it, read through another */
    if (k == 28) {
        union u *p = malloc(sizeof *p);
        int *q = &p->i;
        *q = 65537;
        int r = p->s;
        free(p);
        return r;
    }
    /* an int, then a short member over its first bytes, read at short */
    if (k == 29) {
        union u *p = malloc(sizeof *p);
        int *q = (int *)p;
        *q = 5;
        p->s = 2;
        short *h = (short *)p;
        int r = *h;
        free(p);
        return r;
    }
    /* a whole union copied after a member store */
    if (k == 30) {
        union u *p = malloc(sizeof *p);
        p->s = 3;
        union u t = *p;
        int r = t.s;
        free(p);
        return r;
    }
    /* a struct built member by member, copied whole */
    if (k == 31) {
        struct pt *s = malloc(sizeof *s);
        s->x = 1;
        s->y = 2;
        struct pt t = *s;
        free(s);
        return t.x + t.y;
    }
    /* a stored long reused as a struct, member by member */
    if (k == 32) {
        long *l = malloc(8);
        *l = 5;
        struct pt *s = (struct pt *)l;
        s->x = 1;
        s->y = 2;
        int r = s->x + s->y;
        free(s);
        return r;
    }
    /* a stored long cut to four bytes by realloc, read through int * */
    if (k == 33) {
        long *l = malloc(8);
        *l = k;
        int *q = realloc(l, 4);
        int r = *q;
        free(q);
        return r;
    }
    /* a block reused at another struct type, its old int in padding */
    if (k == 34) {
        struct pt *a = malloc(16);
        a->x = 1;
        a->y = 2;
        struct nd *n = (struct nd *)a;
        n->t = 'a';
        n->v = k;
        struct nd c = *n;
        free(n);
        return c.t + (int)c.v;
    }
    /* a stored long read through long long * (6.5p7) */
    if (k == 35) {
        long *l = malloc(8);
        *l = k;
        long long *q = (long long *)l;
        int r = (int)*q;
        free(l);
        return r;
    }
    /* a union's int member stored, read through short * (6.5p7) */
    if (k == 36) {
        union u *p = malloc(sizeof *p);
        p->i = 65537;
        short *q = (short *)p;
        int r = *q;
        free(p);
        return r;
    }
    /* a short stored over a stored int's last bytes, the int read (6.5p7) */
    if (k == 37) {
        int *p = malloc(sizeof(int));
        *p = k;
        short *h = (short *)p + 1;
        *h = 0;
        int r = *p;
        free(p);
        return r;
    }
    /* a union's array member read through arithmetic on its elements, and
       through a second subscript, after another member was stored
       (6.5.2.3p3) */
    if (k == 38) {
        union ar *p = malloc(sizeof *p);
        p->a[1] = 65536 + k;
        int r = *(p->s + 2);
        free(p);
        return r;
    }
    if (k == 39) {
        union u2 *p = malloc(sizeof *p);
        p->a[0] = 65536 * 5 + 1;
        int r = p->s[0][1];
        free(p);
        return r;
    }
    return 0;
}

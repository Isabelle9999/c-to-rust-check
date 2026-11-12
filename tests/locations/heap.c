/* C11 7.22.3: malloc, calloc, realloc and free. Cases 0 to 10 are the ones
   C defines the same way everywhere, so a native build runs them, case 10
   keeping its block for the leak report; case 11 is defined but
   implementation-defined (7.22.3.5); cases 12 to 17 are the ones C leaves
   undefined; cases 18 to 23 are defined again, placed last so no line moves */
void *malloc(unsigned long);
void *calloc(unsigned long, unsigned long);
void *realloc(void *, unsigned long);
void free(void *);
struct m { char tag; int v; };
struct pt {
    int x;
    int y;
};
struct o { struct pt a; int z; };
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
union u { int i; short s; };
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
    return 0;
}

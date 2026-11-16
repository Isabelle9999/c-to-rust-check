/* surface | heap_faults | int heap_faults(int a, int b) */
/* hand-written as ub_arith is: the four faults C leaves undefined on
   allocated storage (C11 6.2.4, 7.22.3.3), one per path, so the sanitizer
   builds flag those inputs and detection mode must trap on each of them
   and on no other. The value of a selects the path, and the four selectors
   are the ends of a's sampling domain and -1 and 1, so the boundary cases
   reach every one; every other value of a fills, reads and releases what
   it allocated and is defined. Each fault goes through the helpers below,
   which keep the pointer in a slot, so none of them is visible at the call
   that commits it: the oracle compiles with -Werror, and -Wuse-after-free
   and -Wfree-nonheap-object reject a fault they can trace back to its
   allocation */
void *malloc(unsigned long);
void free(void *);

struct slot {
    unsigned *p;
    int n;
};

static void acquire(struct slot *s, int n) {
    s->p = malloc((unsigned long)n * sizeof(unsigned));
    s->n = n;
}

static void release(struct slot *s) {
    free(s->p);
}

static void store(struct slot *s, int i, unsigned v) {
    s->p[i] = v;
}

static unsigned load(const struct slot *s, int i) {
    return s->p[i];
}

int heap_faults(int a, int b) {
    struct slot s;
    unsigned h = 2166136261u;
    int n = 2 + (b & 3);
    acquire(&s, n);
    for (int i = 0; i < n; i++) store(&s, i, (unsigned)b * 2654435761u + (unsigned)i);
    for (int i = 0; i < n; i++) h = (h ^ load(&s, i)) * 16777619u;
    h = h * 31u + (unsigned)s.n;
    /* a read after free */
    if (a == -2) {
        release(&s);
        h = h * 31u + load(&s, 0);
        return (int)(h >> 1);
    }
    /* a second free */
    if (a == -1) {
        release(&s);
        release(&s);
        return (int)(h >> 1);
    }
    /* a free of an object no allocation returned */
    if (a == 1) {
        unsigned loc[2];
        struct slot t;
        loc[0] = h;
        loc[1] = h;
        t.p = loc;
        t.n = 2;
        release(&t);
        release(&s);
        return (int)(h >> 1);
    }
    /* a write one element past the block's end */
    if (a == 12) store(&s, n, h);
    release(&s);
    return (int)(h >> 1);
}

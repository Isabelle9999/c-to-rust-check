/* surface | heap_buffer | int heap_buffer(int a, int b) */
/* hand-written: a growable array as real code grows one — the first block
   from malloc, the capacity doubled by realloc on the append that fills it,
   the elements read back, the buffer trimmed to its length by a shrinking
   realloc, and freed. Every block is a few hundred bytes at most, no byte
   is read before it is written, and no address is printed, returned or
   branched on */
void *malloc(unsigned long);
void *realloc(void *, unsigned long);
void free(void *);

struct vec {
    unsigned *v;
    int len;
    int cap;
};

/* the one place that asks the allocator, as a container's reserve does */
static void reserve(struct vec *s, int cap) {
    if (s->cap == 0) s->v = malloc((unsigned long)cap * sizeof(unsigned));
    else s->v = realloc(s->v, (unsigned long)cap * sizeof(unsigned));
    s->cap = cap;
}

static void push(struct vec *s, unsigned x) {
    if (s->len == s->cap) reserve(s, s->cap ? s->cap * 2 : 2);
    s->v[s->len] = x;
    s->len++;
}

static unsigned fold(const struct vec *s, unsigned h) {
    for (int i = 0; i < s->len; i++) h = (h ^ s->v[i]) * 16777619u;
    return h;
}

int heap_buffer(int a, int b) {
    struct vec s;
    unsigned h = 2166136261u;
    int n = 9 + (b & 7);
    s.v = 0;
    s.len = 0;
    s.cap = 0;
    /* nine to sixteen appends, so the capacity doubles from two to sixteen */
    for (int i = 0; i < n; i++) push(&s, (unsigned)a * 2654435761u + (unsigned)i);
    h = fold(&s, h);
    h = h * 31u + (unsigned)s.len + 7u * (unsigned)s.cap;
    /* half the elements dropped, then trimmed to fit, as a shrink does */
    s.len = s.len / 2;
    reserve(&s, s.len);
    h = fold(&s, h);
    h = h * 31u + (unsigned)s.cap;
    free(s.v);
    return (int)(h >> 1);
}

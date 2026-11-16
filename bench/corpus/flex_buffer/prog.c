/* surface | flex_buffer | int flex_buffer(int a, int b) */
/* hand-written as heap_faults is: the length-prefixed buffer a message
   queue or an arena keeps, a struct whose last member is a flexible array
   (C11 6.7.2.1p18), allocated for the length a gives, up to 7, filled from
   b, hashed and freed. Where a is past 7, the top of a's sampling domain,
   it also reads one element past the allocation, an undefined path the
   sanitizer builds flag and detection mode must trap on; every other value
   of a is defined. The read goes through the helper below, so it is not
   visible at the allocation: the oracle compiles with -Werror */
void *malloc(unsigned long);
void free(void *);

struct buf {
    int len;
    int data[];
};

static struct buf *make(int n) {
    struct buf *p = malloc(sizeof(struct buf) + (unsigned long)n * sizeof(int));
    p->len = n;
    return p;
}

static int at(const struct buf *p, int i) {
    return p->data[i];
}

int flex_buffer(int a, int b) {
    struct buf *p = make(a < 7 ? a : 7);
    unsigned x = (unsigned)b;
    unsigned h = 2166136261u;
    for (int i = 0; i < p->len; i++) {
        x = x * 1103515245u + 12345u;
        p->data[i] = (int)(x >> 8);
    }
    for (int i = 0; i < p->len; i++) h = (h ^ (unsigned)at(p, i)) * 16777619u;
    h = h * 31u + (unsigned)p->len + (unsigned)sizeof(struct buf) * 1000u;
    /* one element past the allocation */
    if (a > 7) h = h * 31u + (unsigned)at(p, p->len);
    free(p);
    return (int)(h >> 1);
}

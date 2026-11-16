/* surface | heap_hist | int heap_hist(int n) */
/* hand-written: a histogram of counters in one calloc'd block, the commonest
   use of allocated storage — each counter read and written through the
   element's own type, which gives those bytes that type (6.5p6), while the
   stride of two leaves half the elements untyped, read at that type too and
   zero because calloc zeroed them; then the first
   element's bytes typed by a short store and typed back by an int store, so
   the read that follows is one C allows; the block freed, so nothing is left
   allocated */
void *calloc(unsigned long, unsigned long);
void free(void *);

int heap_hist(int n) {
    int *h = calloc(8, sizeof(int));
    int cnt = 12 + (n & 7);
    for (int i = 0; i < cnt; i++) {
        int k = (n + i * 2) & 7;
        h[k] += i + 1;
    }
    int s = 0;
    for (int i = 0; i < 8; i++) s += h[i] * (i + 1);
    /* the bytes of h[0] take short's type and int's back */
    short *q = (short *)h;
    *q = 1;
    h[0] = s & 255;
    s = s * 2 + h[0];
    free(h);
    return s;
}

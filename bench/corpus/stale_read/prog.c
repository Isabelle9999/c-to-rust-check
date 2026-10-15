/* surface | stale_read | int stale_read(int n) */
/* hand-written: a cached value is read before its flag is checked, so
   the first read copies an indeterminate value that nothing uses; one
   read on a path that never uses it is widened and combined first */
int stale_read(int n) {
    int have = 0;
    unsigned long cache;
    unsigned long *c = &cache;
    int s = n;
    for (int i = 0; i < 3; i++) {
        unsigned long v = *c;
        unsigned long w = v * 2u + (unsigned long)i;
        if (have) s += (int)(w % 7u);
        else {
            *c = (unsigned long)(n * n);
            have = 1;
        }
    }
    unsigned t;
    unsigned *p = &t;
    if (n > 0) *p = (unsigned)n;
    unsigned u = *p;
    return n > 0 ? s + (int)(u % 100u) : s;
}

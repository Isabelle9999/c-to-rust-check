/* surface | pair_order | int pair_order(int a, int b) */
/* hand-written: a struct ordered in place through a pointer, then read
   back by member; the subject of the first refinement proof against a
   safe Rust translation. hi - lo overflows when a and b are far apart,
   which C leaves undefined */
struct pair {
    int lo;
    int hi;
};

int order(struct pair *p) {
    if (p->lo > p->hi) {
        int t = p->lo;
        p->lo = p->hi;
        p->hi = t;
        return 1;
    }
    return 0;
}

int pair_order(int a, int b) {
    struct pair s;
    s.lo = a;
    s.hi = b;
    int sw = order(&s);
    return s.hi - s.lo + sw;
}

/* surface | struct_by_value | struct pair struct_by_value(int n) */
/* hand-written: structs passed to, returned from and assigned between
   functions by value, so a callee changes only its own copy; the result
   is a struct */
struct pair {
    int lo;
    int hi;
};

struct range {
    struct pair p;
    long len;
    unsigned char flags[2];
};

struct pair make(int a, int b) {
    struct pair r;
    r.lo = a < b ? a : b;
    r.hi = a < b ? b : a;
    return r;
}

struct range widen(struct range r, int d) {
    r.p.lo -= d;
    r.p.hi += d;
    r.len = (long)r.p.hi - r.p.lo;
    r.flags[0] = (unsigned char)(r.flags[0] + 1);
    return r;
}

struct pair struct_by_value(int n) {
    struct range r;
    r.p = make(n, 7 - n);
    r.len = 0;
    r.flags[0] = 1;
    r.flags[1] = 2;
    struct range w = widen(r, 3);
    struct range w2 = widen(w, n % 5);
    struct pair out = w2.p;
    out.lo += r.p.lo * 1000 + (int)w.len + w2.flags[0] * 100000 + r.flags[0] * 10;
    out.hi += (int)w2.len;
    return out;
}

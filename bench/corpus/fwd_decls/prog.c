/* surface | fwd_decls | int fwd_decls(int a, int b) */
/* hand-written: the declarations a C file keeps ahead of its definitions,
   a parity test by mutual recursion through a forward prototype, a helper
   declared inside the function that calls it, a weighting function
   declared with unnamed parameters, again as extern with names, and
   defined under other names, a static helper and a static inline one */
int is_odd(int);
int weigh(int, int);
extern int weigh(int x, int y);

static inline int sq(int v) {
    return v * v;
}

static int is_even(int n) {
    return n == 0 ? 1 : is_odd(n - 1);
}

int is_odd(int count) {
    return count == 0 ? 0 : is_even(count - 1);
}

int fwd_decls(int a, int b) {
    int twice(int);
    int n = a < 0 ? -a : a;
    int p = is_even(n) ? twice(b) : weigh(b, n);
    return p * 1000 + sq(b % 10) * 10 + is_odd(n + b % 3 + 2);
}

int weigh(int lo, int hi) {
    return lo * 3 - hi;
}

int twice(int v) {
    return v * 2;
}

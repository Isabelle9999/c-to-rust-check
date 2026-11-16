/* surface | fn_apply | int fn_apply(int a, int b) */
/* hand-written: the reduce and filter helpers a callback-style library
   keeps, each taking its step or predicate through a pointer, and a
   driver taking filter itself as a callback, so the predicate is passed
   on through two frames */
typedef int (*pred)(int);

static int reduce(const int *v, int n, int init, int (*step)(int, int)) {
    int acc = init;
    for (int i = 0; i < n; i++) acc = step(acc, v[i]);
    return acc;
}

static int filter(int *dst, const int *src, int n, int (*keep)(int)) {
    int m = 0;
    for (int i = 0; i < n; i++)
        if (keep(src[i])) dst[m++] = src[i];
    return m;
}

static int add(int x, int y) {
    return (x + y) % 65521;
}

static int mix(int x, int y) {
    return (x * 3 + y) % 65521;
}

static int is_odd(int x) {
    return x % 2 != 0;
}

static int is_pos(int x) {
    return x > 0;
}

static int is_small(int x) {
    return x > -20 && x < 20;
}

/* a callback that takes a callback */
static int through(int (*run)(int *, const int *, int, pred), pred keep, const int *src, int n) {
    int tmp[8];
    int m = run(tmp, src, n, keep);
    return m * 100 + reduce(tmp, m, 0, add);
}

int fn_apply(int a, int b) {
    int v[8];
    for (int i = 0; i < 8; i++) v[i] = a % 50 * (i - 3) + b % 7;
    pred ks[3] = {is_odd, is_pos, is_small};
    int r = through(filter, ks[(unsigned)b % 3u], v, 8);
    return r * 1000 + reduce(v, 8, 1, a < 0 ? add : mix);
}

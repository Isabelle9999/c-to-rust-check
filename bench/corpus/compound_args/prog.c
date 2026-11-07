/* surface | compound_args | int compound_args(int a, int b) */
/* hand-written: compound literals as code passes them: a struct by
   address and by value, an array argument, a table chosen by ?:, a table
   at file scope, and a new object each pass of a loop */
struct span {
    int lo;
    int hi;
};

static const int *steps = (const int[]){1, 2, 4, 8, 16};

static int width(const struct span *s) {
    return s->hi - s->lo;
}

static int clampw(struct span s, int v) {
    return v < s.lo ? s.lo : v > s.hi ? s.hi : v;
}

static int total(const int *a, int n) {
    int s = 0;
    for (int i = 0; i < n; i++)
        s += a[i];
    return s;
}

int compound_args(int a, int b) {
    int x = a % 1000;
    int y = b % 1000;
    int lo = x < y ? x : y;
    int hi = x < y ? y : x;
    int w = width(&(struct span){lo, hi});
    int c = clampw((struct span){.lo = -5, .hi = 5}, x);
    const int *t = x & 1 ? (const int[]){3, 1, 4} : (const int[]){2, 7, 1};
    int acc = total((int[]){x, y, w}, 3) + t[2] + steps[(unsigned)y % 5];
    for (int i = 0; i < 3; i++) {
        struct span *s = &(struct span){i, i + x};
        acc += width(s) + s->lo;
    }
    return acc + c;
}

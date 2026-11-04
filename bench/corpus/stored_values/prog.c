/* surface | stored_values | int stored_values(int a, int b) */
/* hand-written: an assignment's value is the value it stores, though a
   call later in the same expression changes the object, or the store
   changes its own index; a call returning a struct inside an arm of ?:,
   the right operand of && and a for step */
struct pr {
    int lo;
    int hi;
};

int put(int *p, int v) {
    *p = v;
    return 1;
}

struct pr mk(int lo, int hi) {
    struct pr r;
    r.lo = lo;
    r.hi = hi;
    return r;
}

int stored_values(int a, int b) {
    int x = 0;
    int y = 0;
    int i = a;
    int e[2];
    char c = 0;
    int s = 0;
    int u = (x = a) + put(&x, b);
    int v = (y += b) * 2 + put(&y, a);
    int w = (c = a + 300) + 0;
    int z = ++i + put(&i, 0);
    int t = a > b ? mk(a, b).lo : mk(a, b).hi;
    int q = (a & 1) && mk(b, a).lo;
    for (i = 0; i < 3; s += mk(i, a).hi)
        i++;
    e[0] = 0;
    e[1] = b;
    int g = (e[e[0]] = 1) * 4;
    return u + 3 * v + 5 * w + 7 * z + 11 * t + 13 * q + s + 17 * g;
}

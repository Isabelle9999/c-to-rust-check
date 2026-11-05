/* surface | static_memo | int static_memo(int n, int k) */
/* hand-written: a zero-initialized file-scope table filled by recursion,
   a hit counter, the address of a block-scope static array's element
   returned and used after its function returns, and a block-scope static
   pointing to a file-scope object declared after it by extern */
long memo[64];
int hits;

long fib(int n) {
    long a;
    long b;
    if (n < 2)
        return n;
    if (memo[n] != 0) {
        hits++;
        return memo[n];
    }
    a = fib(n - 1);
    b = fib(n - 2);
    memo[n] = a + b;
    return memo[n];
}

int *tick(void) {
    extern int ticks;
    static int *p = &ticks;
    *p = *p + 1;
    return p;
}

int ticks;

int *slot(int i) {
    static int table[4];
    return &table[i & 3];
}

int static_memo(int n, int k) {
    int *p;
    int *q;
    int *r;
    long v;
    n = n % 60;
    if (n < 0)
        n = -n;
    p = slot(k);
    *p = n;
    q = slot(k + 4);
    v = fib(n);
    tick();
    r = tick();
    return (int)(v % 1000003) + hits + *q + (p == q) + *r * ticks;
}

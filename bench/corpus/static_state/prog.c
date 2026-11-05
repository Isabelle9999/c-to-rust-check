/* surface | static_state | int static_state(int seed, int n) */
/* hand-written: file-scope objects shared by functions, zero or
   initialized by constants, a pointer initialized to the address of a
   static array's element, and a static local counting calls */
const unsigned int mult = 1103515245u;
const unsigned int inc = 12345u;
unsigned int state;
int hist[8];
int *mid = &hist[4];
int *end = hist + 8;
long total;

int next(void) {
    static int calls;
    calls++;
    state = state * mult + inc;
    return calls;
}

int bucket(void) {
    int b = (int)((state >> 16) & 7u);
    hist[b] = hist[b] + 1;
    total = total + b;
    return b;
}

int static_state(int seed, int n) {
    int i;
    int calls = 0;
    int spread = 0;
    int *p;
    state = (unsigned int)seed;
    n = n % 50;
    if (n < 0)
        n = -n;
    for (i = 0; i < n; i++) {
        calls = next();
        bucket();
    }
    for (p = hist; p != end; p++)
        if (*p > 0)
            spread++;
    return (int)(total % 1000) * 1000 + calls * 10 + spread + *mid;
}

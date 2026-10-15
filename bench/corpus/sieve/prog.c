/* surface | sieve | int sieve(int n) */
/* hand-written: a local char array marked through a pointer to its first
   element, a prime sieve counting the primes below n */
int mark(char *p, int len, int step) {
    int marked = 0;
    for (int j = step * step; j < len; j += step) {
        if (!p[j]) marked++;
        p[j] = 1;
    }
    return marked;
}

int sieve(int n) {
    char comp[200];
    if (n < 2) return 0;
    if (n > 200) n = 200;
    for (int i = 0; i < n; i++) comp[i] = 0;
    int count = 0;
    int marks = 0;
    for (int i = 2; i < n; i++) {
        if (!comp[i]) {
            count++;
            if (i * i < n) marks += mark(comp, n, i);
        }
    }
    return count * 1000 + marks;
}

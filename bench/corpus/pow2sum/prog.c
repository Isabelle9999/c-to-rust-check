/* surface | pow2sum | int pow2sum(int n) */
int twice(int x) {
    return x << 1;
}

int pow2sum(int n) {
    int total = 0;
    int p = 1;
    do {
        total += p;
        p = twice(p);
        n--;
    } while (n > 0);
    return total;
}

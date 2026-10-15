/* surface | sizeof_counts | int sizeof_counts(int n) */
/* hand-written: element counts taken as sizeof a / sizeof a[0], a byte
   buffer sized by sizeof(long), row and column counts of a
   two-dimensional array, the size of an expression's type and an
   alignment; no operand of sizeof is evaluated, so an index that would
   leave its array is never used */
int sum_bytes(const unsigned char *b, int len) {
    int s = 0;
    for (int i = 0; i < len; i++) s += b[i];
    return s;
}

int sizeof_counts(int n) {
    short t[7];
    long grid[3][4];
    unsigned char buf[sizeof(long) * 2];
    int count = (int)(sizeof t / sizeof t[0]);
    for (int i = 0; i < count; i++) t[i] = (short)(n * (i + 1));
    int rows = (int)(sizeof grid / sizeof grid[0]);
    int cols = (int)(sizeof grid[0] / sizeof grid[0][0]);
    for (int i = 0; i < (int)sizeof buf; i++) buf[i] = (unsigned char)(n + i);
    long total = 0;
    for (int i = 0; i < count; i++) total += t[i];
    long z = sizeof(t[n % 7 - 7] * 2L) + sizeof n + sizeof(char) + _Alignof(short);
    return (int)(total % 1000) + rows * 10000 + cols * 1000
        + sum_bytes(buf, (int)sizeof buf) % 100 + (int)z * 100000;
}

/* surface | partition_ptrs | int partition_ptrs(int n) */
/* hand-written: a local array partitioned in place around a pivot by two
   pointers moving toward each other while lo < hi; lengths and positions
   taken as pointer differences, a range scanned while p < end through
   pointers to const */
int count_below(const int *p, const int *end, int x) {
    int c = 0;
    for (; p < end; p++)
        if (*p < x) c++;
    return c;
}

int *split(int *lo, int *hi, int pivot) {
    while (lo < hi) {
        if (*lo < pivot) {
            lo++;
        } else {
            hi--;
            int t = *lo;
            *lo = *hi;
            *hi = t;
        }
    }
    return lo;
}

int partition_ptrs(int n) {
    int a[8];
    unsigned s = (unsigned)n;
    for (int i = 0; i < 8; i++) {
        s = s * 33u + 7u;
        a[i] = (int)((s >> 3) % 100u);
    }
    int *end = a + 8;
    int *mid = split(a, end, a[n & 7]);
    long left = mid - a;
    long right = end - mid;
    int below = count_below(a, end, mid < end && *mid > 0 ? *mid : 50);
    int ok = (mid >= a) + (mid <= end) + (left + right == 8);
    return (int)left * 1000 + below * 10 + ok;
}

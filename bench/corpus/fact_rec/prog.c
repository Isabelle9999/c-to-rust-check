/* surface | fact_rec | int fact_rec(int n) */
/* hand-written: recursive factorial, the recursive-call counterpart to the
   iterative fact already in the corpus. domain matches fact's (0..12) to
   avoid signed-overflow UB (13! exceeds INT_MAX). */
int fact_rec(int n) {
    int r;
    if (n <= 1) {
        r = 1;
    } else {
        r = n * fact_rec(n - 1);
    }
    return r;
}

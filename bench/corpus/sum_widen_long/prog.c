/* core | sum_widen_long | int sum_widen_long(int a, int b) */
/* hand-written: widens two ints to long before summing (the classic
   widen-to-avoid-overflow pattern), then narrows back; the long addition
   never overflows (|a|,|b| <= 2^31 so the sum fits easily in 64 bits), and
   the final truncating cast to int is implementation-defined, not UB. */
int sum_widen_long(int a, int b) {
    long la;
    long lb;
    long sum;
    la = (long)a;
    lb = (long)b;
    sum = la + lb;
    return (int)sum;
}

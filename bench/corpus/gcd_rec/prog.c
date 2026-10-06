/* core | gcd_rec | int gcd_rec(int a, int b) */
/* hand-written: recursive Euclidean gcd, the recursive-call counterpart to
   the iterative gcd already in the corpus; exercises the call/Frame family
   with a direct self-call bounded by fuel. */
int gcd_rec(int a, int b) {
    int r;
    if (b == 0) {
        r = a;
    } else {
        r = gcd_rec(b, a % b);
    }
    return r;
}

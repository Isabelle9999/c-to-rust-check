/* surface | ub_arith | int ub_arith(int a, int b) */
/* hand-written: the signed operations C leaves undefined on overflow
   (C11 6.5p5, 6.5.7p4) on full-range inputs, so the sanitizer builds flag
   many inputs; detection mode must trap on each of them and on no other */
int ub_arith(int a, int b) {
    int s = b & 15;
    int p = a * 3;
    int q = (a & 65535) << s;
    int n = (a >> 20) << 1;
    int r = -b;
    return p + q + n + r;
}

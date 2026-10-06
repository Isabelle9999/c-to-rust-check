/* core | mixed_width_promote | int mixed_width_promote(int a, int b) */
/* hand-written: adds a signed int to an unsigned int of the same rank,
   exercising the usual-arithmetic-conversions rule that same-rank mixed
   signedness converts the signed operand to unsigned (C11 6.3.1.8); always
   well-defined since the arithmetic that matters is unsigned. */
int mixed_width_promote(int a, int b) {
    unsigned int ub;
    unsigned int sum;
    ub = (unsigned int)b;
    sum = a + ub;
    return (int)sum;
}

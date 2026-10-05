/* core | cast_narrow_chain | int cast_narrow_chain(int x) */
/* hand-written: a chain of narrowing and widening casts (int -> short ->
   unsigned char -> int) exercising conversions across three ranks.
   out-of-range conversion to a signed type is implementation-defined (not
   UB) in C11 6.3.1.3p3, so this is DEFINED for the full int domain. */
int cast_narrow_chain(int x) {
    short s;
    unsigned char c;
    int r;
    s = (short)x;
    c = (unsigned char)s;
    r = (int)c;
    return r;
}

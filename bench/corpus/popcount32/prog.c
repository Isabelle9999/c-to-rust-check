/* core | popcount32 | int popcount32(int x) */
/* adapted; see THIRD_PARTY_NOTICES. a clear-lowest-set-bit loop for
   counting set bits; the source for-loop is rewritten as a while
   loop since this fragment has no for, and the unsigned-int
   parameter is widened to int at the signature boundary and
   narrowed back internally via cast. */
int popcount32(int x) {
    unsigned int v;
    int c;
    v = (unsigned int)x;
    c = 0;
    while (v != 0) {
        v = v & (v - 1);
        c = c + 1;
    }
    return c;
}

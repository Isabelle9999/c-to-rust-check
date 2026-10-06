/* core | popcount32 | int popcount32(int x) */
/* adapted from Bit Twiddling Hacks (Sean Eron Anderson, Stanford, public
   domain), "Counting bits set, Brian Kernighan's way": the source for-loop
   is rewritten as a while loop (this fragment has no for), and the
   unsigned-int parameter is widened to int at the signature boundary and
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

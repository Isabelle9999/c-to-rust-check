/* core | next_pow2_32 | int next_pow2_32(int x) */
/* adapted from Bit Twiddling Hacks (Sean Eron Anderson, Stanford, public
   domain), "Round up to the next highest power of 2": statements unchanged,
   the unsigned-int parameter widened to int at the signature boundary.
   domain narrowed to non-negative x <= 1000000 so the result never crosses
   the int/unsigned representation boundary on the final cast. */
int next_pow2_32(int x) {
    unsigned int v;
    v = (unsigned int)x;
    v = v - 1;
    v = v | (v >> 1);
    v = v | (v >> 2);
    v = v | (v >> 4);
    v = v | (v >> 8);
    v = v | (v >> 16);
    v = v + 1;
    return (int)v;
}

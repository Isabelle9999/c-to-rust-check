/* core | clz32 | int clz32(int x) */
/* adapted from Bit Twiddling Hacks (Sean Eron Anderson, Stanford, public
   domain), "Find the log base 2 of an integer" binary-search method,
   inverted to count leading zeros; rewritten with if-statements in place of
   the page's branchless array-indexed form, since this fragment has no
   array literals. */
int clz32(int x) {
    unsigned int v;
    int n;
    v = (unsigned int)x;
    if (v == 0) {
        return 32;
    }
    n = 0;
    if ((v & 0xFFFF0000) == 0) { n = n + 16; v = v << 16; }
    if ((v & 0xFF000000) == 0) { n = n + 8;  v = v << 8;  }
    if ((v & 0xF0000000) == 0) { n = n + 4;  v = v << 4;  }
    if ((v & 0xC0000000) == 0) { n = n + 2;  v = v << 2;  }
    if ((v & 0x80000000) == 0) { n = n + 1; }
    return n;
}

/* core | ctz32 | int ctz32(int x) */
/* adapted; see THIRD_PARTY_NOTICES. the original binary-search
   method for counting trailing zero bits; rewritten with
   if-statements in place of a branchless, array-indexed form,
   since this fragment has no array literals. */
int ctz32(int x) {
    unsigned int v;
    int c;
    v = (unsigned int)x;
    if (v == 0) {
        return 32;
    }
    c = 1;
    if ((v & 0x0000FFFF) == 0) { v = v >> 16; c = c + 16; }
    if ((v & 0x000000FF) == 0) { v = v >> 8;  c = c + 8;  }
    if ((v & 0x0000000F) == 0) { v = v >> 4;  c = c + 4;  }
    if ((v & 0x00000003) == 0) { v = v >> 2;  c = c + 2;  }
    c = c - (int)(v & 1);
    return c;
}

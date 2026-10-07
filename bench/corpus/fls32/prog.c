/* core | fls32 | int fls32(int x) */
/* adapted; see THIRD_PARTY_NOTICES. an unsigned-int binary-search,
   shift-left method for finding the last set bit; unchanged
   except for widening the original unsigned-int signature to int
   at the function boundary. */
int fls32(int x) {
    unsigned int v;
    int r;
    v = (unsigned int)x;
    if (v == 0) {
        return 0;
    }
    r = 32;
    if ((v & 0xFFFF0000) == 0) { v = v << 16; r = r - 16; }
    if ((v & 0xFF000000) == 0) { v = v << 8;  r = r - 8;  }
    if ((v & 0xF0000000) == 0) { v = v << 4;  r = r - 4;  }
    if ((v & 0xC0000000) == 0) { v = v << 2;  r = r - 2;  }
    if ((v & 0x80000000) == 0) { v = v << 1;  r = r - 1;  }
    return r;
}

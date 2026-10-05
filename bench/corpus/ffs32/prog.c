/* core | ffs32 | int ffs32(int x) */
/* adapted from NetBSD sys/sys/bitops.h, ffs32() (2-clause BSD, The NetBSD
   Foundation, commit 37caa6a62450429dc22bdf5fd7bc7c998c6db339); unsigned-int
   binary-search shift-right method, unchanged except for the int signature
   boundary. */
int ffs32(int x) {
    unsigned int v;
    int r;
    v = (unsigned int)x;
    if (v == 0) {
        return 0;
    }
    r = 1;
    if ((v & 0x0000FFFF) == 0) { v = v >> 16; r = r + 16; }
    if ((v & 0x000000FF) == 0) { v = v >> 8;  r = r + 8;  }
    if ((v & 0x0000000F) == 0) { v = v >> 4;  r = r + 4;  }
    if ((v & 0x00000003) == 0) { v = v >> 2;  r = r + 2;  }
    if ((v & 0x00000001) == 0) { v = v >> 1;  r = r + 1;  }
    return r;
}

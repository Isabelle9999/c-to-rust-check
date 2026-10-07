/* core | ffs_linear | int ffs_linear(int x) */
/* adapted; see THIRD_PARTY_NOTICES. the original linear-scan
   find-first-set-bit method, predating a later binary-search
   version (see ffs32); `mask >>= 1` rewritten as an explicit
   assignment since this fragment's compound-assignment set is
   limited to +=, -=, *=, /=, %=.
   */
int ffs_linear(int x) {
    int mask;
    int bit;
    mask = x;
    if (mask == 0) {
        return 0;
    }
    bit = 1;
    while ((mask & 1) == 0) {
        mask = mask >> 1;
        bit = bit + 1;
    }
    return bit;
}

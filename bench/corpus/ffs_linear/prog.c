/* core | ffs_linear | int ffs_linear(int x) */
/* adapted from NetBSD common/lib/libc/string/ffs.c, revision 1.1 (2005-12-20,
   commit 9382df1cc06626da662b871712677558c35959a7), the original
   linear-scan ffs() before the 2011 switch to the binary-search ffs32
   (BSD-3-Clause, The Regents of the University of California); `mask >>= 1`
   rewritten as an explicit assignment since this fragment's compound
   assignment set is limited to +=, -=, *=, /=, %=. */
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

/* surface | tag_ptrs | int tag_ptrs(int a, int b) */
/* hand-written: the tagged-pointer idiom of interpreters, garbage
   collectors and lock-free queues, which carry a pointer in an integer and
   spend its low bits on a flag. A table of ints; a second table holding
   each element's address as an integer with the low bit as a mark; the mark
   read, then cleared before the pointer is cast back and read through; and
   one xor of two addresses undone by a second xor, as an xor-linked list
   walks. Only the mark bits, the values read back and the table's
   alignment are observed, never an address */
typedef unsigned long uintptr_t;

static uintptr_t tag(uintptr_t u, uintptr_t bit) { return u | bit; }

static uintptr_t untag(uintptr_t u, uintptr_t bit) { return u & ~bit; }

static int marked(uintptr_t u, uintptr_t bit) { return (u & bit) != 0; }

int tag_ptrs(int a, int b) {
    int v[8];
    uintptr_t t[8];
    unsigned h = 0;
    v[0] = a;
    v[1] = b;
    v[2] = a ^ b;
    v[3] = a & b;
    v[4] = a | b;
    v[5] = ~a;
    v[6] = ~b;
    v[7] = a ^ ~b;
    /* an element's address kept as an integer, negative ones marked */
    for (int i = 0; i < 8; i++) {
        t[i] = (uintptr_t)&v[i];
        if (v[i] < 0) t[i] = tag(t[i], 1);
    }
    /* a sweep: read the mark, clear it, rebuild the pointer and read */
    for (int i = 0; i < 8; i++) {
        h = h * 31u + (unsigned)marked(t[i], 1);
        t[i] = untag(t[i], 1);
        int *p = (int *)t[i];
        h = h * 31u + (unsigned)*p;
    }
    /* an xor-linked list's step: each neighbour out of one link word */
    uintptr_t link = t[2] ^ t[5];
    int *back = (int *)(link ^ t[5]);
    int *fwd = (int *)(link ^ t[2]);
    h = h * 31u + (unsigned)*back + 3u * (unsigned)*fwd;
    /* the abi aligns a table of 16 bytes or more to 16 */
    h = h * 31u + (unsigned)((uintptr_t)v % 16 == 0);
    h = h * 31u + (unsigned)(sizeof t % 16 == 0);
    return (int)(h >> 1);
}

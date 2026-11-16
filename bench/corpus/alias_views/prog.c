/* surface | alias_views | int alias_views(int a, int b) */
/* hand-written: the views of one object that C11 6.5p7 allows, as hashing,
   serialization and endian code take them. A union written through one
   member and read through the others; a byte-wise checksum over an int
   array and over a struct, through each of the three character types; an
   int table read through unsigned *, its counterpart; a struct copied whole
   and a member read from the copy. Every byte read was written first, and
   only values are observed, never an address */
union word {
    int i;
    unsigned u;
    short h[2];
    unsigned char b[4];
};

struct rec {
    int k;
    unsigned n;
};

/* a char-wise checksum, as a serializer walks an object's bytes */
static unsigned sum_bytes(const unsigned char *p, int n) {
    unsigned h = 2166136261u;
    for (int i = 0; i < n; i++) h = (h ^ p[i]) * 16777619u;
    return h;
}

int alias_views(int a, int b) {
    union word w;
    int t[4];
    struct rec r;
    struct rec c;
    unsigned h = 0;
    /* written as an int, read as every other member */
    w.i = a;
    h = h * 31u + w.u;
    h = h * 31u + (unsigned)w.h[0] + 3u * (unsigned)w.h[1];
    for (int i = 0; i < 4; i++) h = h * 31u + w.b[i];
    /* written as bytes, read as the wide members */
    for (int i = 0; i < 4; i++) w.b[i] = (unsigned char)((unsigned)b >> (8 * i));
    h = h * 31u + (unsigned)w.i + w.u;
    h = h * 31u + (unsigned)w.h[1];
    /* the table, then the same bytes as unsigned and as characters */
    t[0] = a;
    t[1] = b;
    t[2] = a ^ b;
    t[3] = a & b;
    for (int i = 0; i < 4; i++) {
        unsigned *q = (unsigned *)&t[i];
        h = h * 31u + *q;
    }
    h = h * 31u + sum_bytes((const unsigned char *)t, (int)sizeof t);
    {
        char *cp = (char *)t;
        signed char *sp = (signed char *)t;
        h = h * 31u + (unsigned)(int)cp[0] + 3u * (unsigned)(int)sp[7];
    }
    /* a struct copied whole, then one member of the copy, then its bytes */
    r.k = a ^ 0x5a5a;
    r.n = (unsigned)b;
    c = r;
    h = h * 31u + (unsigned)c.k + c.n;
    h = h * 31u + sum_bytes((const unsigned char *)&c, (int)sizeof c);
    return (int)(h >> 1);
}

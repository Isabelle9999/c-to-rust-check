/* surface | packed_records | int packed_records(int a, int b) */
/* hand-written: the fixed records a wire format or an on-disk log keeps,
   declared under #pragma pack(push, 1) so no member is padded, an array of
   them filled from a and b through ->, a few members updated through . and
   ->, then a checksum over the members read back and one over the array's
   bytes through unsigned char *; the result also carries sizeof of the
   record and of its unpacked twin. no packed member's address is taken */
#pragma pack(push, 1)
struct rec {
    unsigned char kind;
    unsigned short len;
    unsigned int id;
    int value;
    unsigned char flags;
    long long stamp;
};
#pragma pack(pop)

struct loose {
    unsigned char kind;
    unsigned short len;
    unsigned int id;
    int value;
    unsigned char flags;
    long long stamp;
};

static void put(struct rec *r, unsigned k, unsigned x, unsigned y) {
    r->kind = (unsigned char)(k + 1u);
    r->len = (unsigned short)(x >> 16);
    r->id = x * 2654435761u + k;
    r->value = (int)(y % 100000u) - 50000;
    r->flags = (unsigned char)(y >> 24 ^ k);
    r->stamp = (long long)(x ^ y) * 1000 + (long long)k;
}

static unsigned fields(const struct rec *r) {
    unsigned h = r->kind;
    h = h * 31u + r->len;
    h = h * 31u + r->id;
    h = h * 31u + (unsigned)r->value;
    h = h * 31u + r->flags;
    h = h * 31u + (unsigned)(r->stamp % 1000003);
    return h;
}

static unsigned fnv(const unsigned char *p, unsigned long n) {
    unsigned h = 2166136261u;
    for (unsigned long i = 0; i < n; i++) h = (h ^ p[i]) * 16777619u;
    return h;
}

int packed_records(int a, int b) {
    struct rec rs[4];
    unsigned x = (unsigned)a;
    unsigned y = (unsigned)b;
    for (unsigned k = 0; k < 4u; k++) {
        put(&rs[k], k, x, y);
        x = x * 1103515245u + 12345u;
        y = y ^ x >> 7;
    }
    rs[1].value += rs[2].len;
    rs[3].kind = (unsigned char)(rs[0].kind + rs[3].flags);
    rs[2].stamp -= rs[1].id;
    struct rec *p = &rs[3];
    p->len = (unsigned short)(p->len + rs[0].len);
    p->flags = (unsigned char)(p->flags | rs[1].flags);
    unsigned h = 0;
    for (int k = 0; k < 4; k++) h = h * 131u + fields(&rs[k]);
    h = h ^ fnv((const unsigned char *)rs, sizeof rs);
    int sizes = (int)sizeof(struct rec) * 100 + (int)sizeof(struct loose);
    return (int)(h % 100000u) * 10000 + sizes;
}

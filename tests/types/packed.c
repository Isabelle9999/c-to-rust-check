struct plain {
    char c;
    int i;
};

#pragma pack(push, 1)
struct one {
    char c;
    int i;
    short s : 9;
    long long l;
};

union bytes {
    char c;
    int i;
};
#pragma pack(pop)

#pragma pack(2)
struct two {
    char c;
    struct plain in;
    unsigned u : 30;
    int : 0;
    char d;
};
#pragma pack()

struct outer {
    char c;
    struct one o;
    struct two t[2];
};

struct one *f_one(struct one *p) { return p; }
const struct two *f_two(const struct two *p) { return p; }
union bytes *f_bytes(union bytes *p) { return p; }
int f_outer(struct outer *p, struct plain *q) { return (p == 0) + (q != 0); }

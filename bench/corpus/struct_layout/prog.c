/* surface | struct_layout | int struct_layout(int n) */
/* hand-written: struct and union layout (members at their ABI offsets,
   padding, a union's members sharing bytes), a nested struct and an array
   member, written through . and -> and read back */
struct inner {
    char c;
    int i;
};

struct outer {
    char tag;
    struct inner in;
    long l;
    short s[3];
};

union word {
    unsigned int u;
    unsigned char b[4];
};

int struct_layout(int n) {
    struct outer o;
    struct outer *p = &o;
    o.tag = 'a';
    p->in.c = 'b';
    p->in.i = n;
    o.l = (long)n * 3;
    for (int i = 0; i < 3; i++) {
        p->s[i] = (short)(n + i);
    }
    p->in.i++;
    o.s[1] += 2;
    union word w;
    w.u = (unsigned int)n;
    int bytes = w.b[0] + w.b[1] * 3 + w.b[2] * 5 + w.b[3] * 7;
    int sizes = (int)sizeof(struct inner) * 1000 + (int)sizeof(struct outer) * 10 +
                (int)_Alignof(struct outer);
    return sizes + bytes + o.in.i - (int)(o.l % 1000) + o.s[0] + o.s[1] + o.s[2] +
           o.tag + o.in.c;
}

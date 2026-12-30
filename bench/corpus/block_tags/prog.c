/* surface | block_tags | int block_tags(int n) */
/* hand-written: structs and unions defined in the block that uses them;
   sibling blocks each define a struct pair of other members, an inner
   struct cell hides the file's, whose size and members are back after it,
   an untagged union reads an unsigned int's bytes, a block's list node
   points to its own type, a loop's body and a switch's body define theirs,
   and a static of a block's type counts the calls; all of it goes into one
   hash */
struct cell {
    unsigned char row;
    unsigned short col;
};

unsigned int mix(unsigned int h, unsigned int v) {
    return (h ^ v) * 16777619u;
}

unsigned int place(struct cell c) {
    return c.row * 65536u + c.col;
}

/* the calls so far, and what they added */
unsigned int visit(unsigned int add) {
    static struct tally {
        unsigned int calls;
        unsigned int sum;
    } t = {0, 7};
    struct tally *p = &t;
    p->calls++;
    p->sum += add;
    return p->sum * 8u + t.calls;
}

int block_tags(int n) {
    unsigned int u = (unsigned int)n;
    unsigned int h = 2166136261u;
    struct cell c = {(unsigned char)u, (unsigned short)(u >> 8)};

    /* one tag, two types */
    {
        struct pair {
            int lo, hi;
        } p = {n % 1000, n / 1000};
        struct pair q = {p.hi, p.lo};
        h = mix(h, (unsigned int)(q.lo - q.hi));
        h = mix(h, (unsigned int)sizeof(struct pair));
    }
    {
        struct pair {
            unsigned char lo;
            unsigned long long hi;
        } p = {(unsigned char)(u >> 24), u * 4294967297ull};
        h = mix(h, (unsigned int)(p.hi >> 20) + p.lo);
        h = mix(h, (unsigned int)sizeof(struct pair));
    }

    /* the file's cell, hidden, then back */
    h = mix(h, place(c));
    {
        struct cell *outer = &c;
        struct cell {
            long row[2];
            char col;
        } d = {{outer->col, n}, 'x'};
        struct cell e = d;
        e.row[0] -= e.row[1];
        outer->row ^= 1;
        h = mix(h, (unsigned int)e.row[0] + (unsigned int)e.col);
        h = mix(h, (unsigned int)sizeof(struct cell));
    }
    c.col++;
    h = mix(h, place(c) + (unsigned int)sizeof(struct cell));

    /* the bytes of an unsigned int */
    {
        union {
            unsigned int word;
            unsigned char byte[4];
        } v;
        v.word = u;
        for (int i = 0; i < 4; i++)
            h = mix(h, v.byte[i]);
        v.byte[0] = v.byte[3];
        h = mix(h, v.word);
    }

    /* a list of three nodes */
    {
        struct node {
            struct node *next;
            int v;
        };
        struct node a = {0, n % 10};
        struct node b = {&a, n % 100};
        struct node d = {&b, n % 1000};
        for (struct node *p = &d; p; p = p->next)
            h = mix(h, (unsigned int)p->v);
    }

    /* a loop's body */
    for (int i = 0; i < 3; i++) {
        struct step {
            int at;
            struct cell c;
        } s = {i, c};
        s.c.col = (unsigned short)(s.c.col >> s.at);
        h = mix(h, visit(place(s.c)));
    }

    /* a switch's body, one type for its arms, another in one of them */
    switch (u % 3u) {
        struct arm {
            short a, b;
        };
        struct arm x;
    case 0:
        x.a = (short)(n % 100);
        x.b = 3;
        h = mix(h, (unsigned int)(x.a * x.b));
        break;
    case 1: {
        struct arm {
            int a[3];
        } y = {{n % 7, 5}};
        h = mix(h, (unsigned int)(y.a[0] + y.a[1] * 10 + y.a[2]));
        break;
    }
    default:
        h = mix(h, (unsigned int)sizeof(struct arm));
    }
    return (int)(h ^ visit(1));
}

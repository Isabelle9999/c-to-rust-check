/* #pragma pack, as gcc and clang lay it out on x86-64: no member aligned
   past the pack value, a bit-field never moved for a unit; sizes, alignments
   and offsets read back through unsigned char after a member store. the
   last case takes a misaligned member's address */
struct plain {
    char c;
    int i;
};

#pragma pack(1)
struct q1 {
    char c;
    int i;
    short s;
    long long l;
};

struct b1 {
    char c : 4;
    int b : 30;
    unsigned u : 3;
};
#pragma pack(2)
struct q2 {
    char c;
    int i;
    char d;
    struct plain p;
};

struct b2 {
    char c : 7;
    int b : 26;
    int : 0;
    char d;
};
#pragma pack(4)
struct q4 {
    char c;
    long long l;
    short s;
};
#pragma pack()

struct reset {
    char c;
    int i;
};

#pragma pack(push, 1)
struct n1 {
    char c;
    int i;
};
#pragma pack(push, 2)
struct n2 {
    char c;
    int i;
};
#pragma pack(pop)
struct n3 {
    char c;
    int i;
};
#pragma pack(pop)
struct n4 {
    char c;
    int i;
};

struct box {
    char c;
    struct q1 p;
    int t;
};

void zero(unsigned char *p, int n) {
    for (int i = 0; i < n; i++) p[i] = 0;
}

/* the first byte a store reached */
int first(const unsigned char *p, int n) {
    for (int i = 0; i < n; i++)
        if (p[i]) return i;
    return 99;
}

int sum(struct q1 s) {
    return s.c + s.i + s.s + (int)s.l;
}

int f(int k) {
    if (k == 0) {
        struct q1 s;
        unsigned char *p = (unsigned char *)&s;
        int o = 0;
        zero(p, sizeof s);
        s.i = k + 1;
        o = first(p, sizeof s) * 100;
        zero(p, sizeof s);
        s.s = k + 2;
        o += first(p, sizeof s) * 10;
        zero(p, sizeof s);
        s.l = k + 3;
        o += first(p, sizeof s);
        return (int)sizeof(struct q1) * 10000 + (int)_Alignof(struct q1) * 1000 + o;
    }
    if (k == 1) {
        struct q2 s;
        unsigned char *p = (unsigned char *)&s;
        int o = 0;
        zero(p, sizeof s);
        s.i = k;
        o = first(p, sizeof s) * 100;
        zero(p, sizeof s);
        s.d = k;
        o += first(p, sizeof s) * 10;
        zero(p, sizeof s);
        s.p.i = k;
        o += first(p, sizeof s);
        return (int)sizeof(struct q2) * 10000 + (int)_Alignof(struct q2) * 1000 + o;
    }
    if (k == 2) {
        struct q4 s;
        unsigned char *p = (unsigned char *)&s;
        int o = 0;
        zero(p, sizeof s);
        s.l = k;
        o = first(p, sizeof s) * 10;
        zero(p, sizeof s);
        s.s = k;
        o += first(p, sizeof s);
        return (int)sizeof(struct q4) * 10000 + (int)_Alignof(struct q4) * 1000 + o;
    }
    if (k == 3)
        return (int)sizeof(struct n1) * 1000 + (int)sizeof(struct n2) * 100 +
               (int)sizeof(struct n3) * 10 + (int)sizeof(struct n4);
    if (k == 4) {
        struct box b;
        struct q1 a[3];
        unsigned char *p = (unsigned char *)&b;
        int o = 0;
        zero(p, sizeof b);
        b.p.i = k;
        o = first(p, sizeof b) * 100;
        zero(p, sizeof b);
        b.t = k;
        o += first(p, sizeof b);
        p = (unsigned char *)a;
        zero(p, sizeof a);
        a[2].i = k;
        return first(p, sizeof a) * 10000000 + (int)sizeof a * 100000 + (int)sizeof b * 1000 + o;
    }
    if (k == 5) {
        struct q1 s = {1, 2, 3, 4};
        unsigned char *p = (unsigned char *)&s;
        s.i = s.i * 1000 + k;
        s.i++;
        s.i += 3;
        return s.i * 10 + p[1] % 10;
    }
    if (k == 6) {
        struct q1 s = {1, k * 100, 3, 4};
        struct q1 t = s;
        t.i += 1;
        s = t;
        return sum(s) * 100 + sum(t);
    }
    if (k == 7) {
        struct b1 s;
        unsigned char *p = (unsigned char *)&s;
        int o;
        zero(p, sizeof s);
        s.b = -1;
        o = p[0] / 16 * 10000 + p[4] % 4 * 1000;
        s.c = 3;
        s.u = 5;
        s.b = -k * 1000;
        return (int)sizeof s * 1000000 + o + p[4] / 4 % 8 * 100 + s.c * 10 + s.u + s.b;
    }
    if (k == 8) {
        struct b2 s;
        unsigned char *p = (unsigned char *)&s;
        int o;
        zero(p, sizeof s);
        s.b = -1;
        o = p[0] / 128 * 1000 + p[4] % 4 * 100;
        zero(p, sizeof s);
        s.d = k;
        o += first(p, sizeof s) * 10;
        s.b = k * 1000;
        return (int)sizeof s * 1000000 + (int)_Alignof(struct b2) * 100000 + o + s.b;
    }
    if (k == 9) {
        struct reset s;
        unsigned char *p = (unsigned char *)&s;
        zero(p, sizeof s);
        s.i = k;
        return (int)sizeof s * 100 + (int)_Alignof(struct reset) * 10 + first(p, sizeof s);
    }
    /* a misaligned member's address: detection mode traps at the & */
    if (k == 10) {
        struct box b = {0, {1, 2, 3, 4}, 5};
        int *q = &b.p.i;
        *q += k;
        return *q;
    }
    return 0;
}

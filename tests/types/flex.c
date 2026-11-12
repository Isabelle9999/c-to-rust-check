struct bytes {
    int n;
    char a[];
};

struct ints {
    char c;
    int a[];
};

struct rows {
    long n;
    char c;
    int : 3;
    unsigned a[][3];
};

struct pt {
    int x;
    int y;
};

struct pts {
    int n;
    const struct pt a[];
};

union either {
    struct ints i;
    struct bytes b;
};

struct bytes *f_bytes(struct bytes *p) { return p; }
const struct ints *f_ints(const struct ints *p) { return p; }
int f_rows(struct rows *p, struct pts *q) { return (p == 0) + (q != 0); }
union either *f_either(union either *p) { return p; }

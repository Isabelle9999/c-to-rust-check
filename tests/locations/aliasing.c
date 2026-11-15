/* C11 6.5p6 and p7: an object's effective type, and the lvalue types an
   access to it may use. Cases 0 to 16, 30, 31, 33 to 35, 38 to 44 and 57 are
   what p7 allows; 17 to 29, 32, 36, 37, 45 to 56, 58 and 59 are accesses it does not, each cast on an address
   aligned for its new pointee so the misaligned check does not fire first.
   Where gcc has warned on a cast dereferenced where it is written, the
   punned pointer goes through a local instead */
struct pt {
    int x;
    int y;
};

/* pt's layout under another tag, and pt's bytes under another layout */
struct pt2 {
    int x;
    int y;
};

struct mix {
    int x;
    short y;
};

/* an array member, under two tags */
struct ar {
    int x;
    int arr[2];
};

struct ar2 {
    int x;
    int arr[2];
};

struct wrap {
    int x;
};

/* no member of an int object's type (6.5p7's aggregate bullet) */
struct hh {
    short a;
    short b;
};

struct inner {
    int x;
    short y;
};

struct outer {
    struct inner in;
    int arr[2];
};

/* a char at 0, a long at 8, so offsets 4 to 7 are padding */
struct gap {
    char c;
    long l;
};

union bits {
    int i;
    unsigned u;
    short h[2];
    unsigned char b[4];
};

enum col {
    red = 1,
    blue = 2
};

/* a character array member and a character member, each under two tags */
struct cb {
    int x;
    unsigned char b[4];
};

struct cb2 {
    int x;
    unsigned char b[4];
};

struct hd {
    unsigned char len;
    unsigned char tag;
};

struct hd2 {
    unsigned char len;
    unsigned char tag;
};

/* a two-dimensional array member, under two tags */
struct m2 {
    int x;
    int a[2][2];
};

struct m3 {
    int x;
    int a[2][2];
};

int f(int k) {
    /* the same type */
    if (k == 0) { int v = k + 1; int *q = &v; return *q; }
    /* the same type, const cast away */
    if (k == 1) { const int v = k + 1; int *q = (int *)&v; return *q; }
    /* the unsigned counterpart */
    if (k == 2) { int v = k + 1; unsigned *q = (unsigned *)&v; return (int)*q; }
    /* the three character types over an int object */
    if (k == 3) { int v = k + 1; char *q = (char *)&v; return *q; }
    if (k == 4) { int v = k + 1; signed char *q = (signed char *)&v; return *q; }
    if (k == 5) { int v = k + 1; unsigned char *q = (unsigned char *)&v; return *q; }
    /* a union member read after another member was written (6.5.2.3p3) */
    if (k == 6) { union bits u; u.i = 0x00020001; return u.h[0] * 10 + u.h[1]; }
    /* through a pointer into the union, each member's type at offset 0 */
    if (k == 7) { union bits u; u.h[0] = 5; u.h[1] = 0; int *q = (int *)&u; return *q; }
    if (k == 8) { union bits u; u.i = 7; unsigned *q = (unsigned *)&u; return (int)*q; }
    if (k == 9) { union bits u; u.i = 0x00070003; short *q = (short *)&u; return q[0] * 10 + q[1]; }
    if (k == 10) { union bits u; u.i = 0x01020304; unsigned char *q = (unsigned char *)&u; return q[0] * 10 + q[3]; }
    /* a whole struct copied by assignment */
    if (k == 11) { struct pt s; s.x = k; s.y = k + 1; struct pt t = s; return t.x * 10 + t.y; }
    /* a struct lvalue one of whose members has the object's type (p7's last
       bullet) */
    if (k == 12) { int v = k + 1; struct wrap w = *(struct wrap *)&v; return w.x; }
    /* a member of a struct inside a struct */
    if (k == 13) {
        struct outer o;
        o.in.x = k;
        o.in.y = (short)(k + 1);
        o.arr[0] = k + 2;
        o.arr[1] = k + 3;
        return o.in.y * 10 + o.arr[1];
    }
    /* an array element */
    if (k == 14) { int a[3]; a[0] = k; a[1] = k + 1; a[2] = k + 2; return a[1]; }
    /* an enum object through int *, its compatible type (6.7.2.2p4) */
    if (k == 15) { enum col c = blue; int *q = (int *)&c; return *q; }
    /* a union lvalue over the int object at a struct's offset 0: the union
       holds an int member, so p7's last bullet allows it, as it allows
       f(12) */
    if (k == 16) { struct outer o; o.in.x = k; union bits *ub = (union bits *)&o; union bits u = *ub; return u.i; }
    /* refused: an int object written through short * */
    if (k == 17) { int v = k; short *q = (short *)&v; *q = 1; return *q + v; }
    /* refused: a long object read through int * at offset 0 */
    if (k == 18) { long v = k; int *q = (int *)&v; return *q; }
    /* refused: an int * object read through void ** (6.7.6.1 gives int * and
       void * no compatibility) */
    if (k == 19) { int v = k; int *p = &v; void **q = (void **)&p; return *q != 0; }
    /* refused: a character object read through _Bool * */
    if (k == 20) { char c = 1; _Bool *q = (_Bool *)&c; return *q; }
    /* refused: an int read at a 4-aligned offset inside a struct's padding */
    if (k == 21) {
        struct gap s;
        unsigned char *b = (unsigned char *)&s;
        for (int i = 0; i < 8; i++) b[i] = (unsigned char)(i == 4);
        return *(int *)((char *)&s + 4);
    }
    /* refused: a struct object written through a union pointer's short
       member, an indexed store and not a store through a deref */
    if (k == 22) { struct outer o; o.in.x = k; union bits *ub = (union bits *)&o; ub->h[0] = 1; return o.in.x; }
    /* refused: a whole struct read through another tag of the same layout */
    if (k == 23) { struct pt s; s.x = k; s.y = k + 1; struct pt2 *q = (struct pt2 *)&s; struct pt2 t = *q; return t.x * 10 + t.y; }
    /* refused: a whole struct written through another layout */
    if (k == 24) { struct pt s; s.x = k; s.y = k; struct mix m = {1, 2}; struct mix *q = (struct mix *)&s; *q = m; return s.x + s.y; }
    /* refused: a whole struct read through another layout */
    if (k == 25) { struct pt s; s.x = k; s.y = k; struct mix *q = (struct mix *)&s; struct mix m = *q; return m.x + m.y; }
    /* refused: a member read through a pointer to another tag, the member's
       own type matching (6.5.2.3p3, p4) */
    if (k == 26) { struct pt s; s.x = k; s.y = k + 1; struct pt2 *q = (struct pt2 *)&s; return q->y; }
    /* refused: the same member written */
    if (k == 27) { struct pt s; s.x = k; s.y = k + 1; struct pt2 *q = (struct pt2 *)&s; q->y = 14; return s.y; }
    /* refused: an aggregate with no member of the object's type */
    if (k == 28) { int v = k; struct hh *q = (struct hh *)&v; struct hh h = *q; return h.a + h.b; }
    /* refused: a char * object read through const char ** (6.7.6.1p2 wants
       identically qualified pointees) */
    if (k == 29) { char c = (char)k; char *p = &c; const char **q = (const char **)&p; return **q; }
    /* allowed: a member's address through a pointer to another tag, formed
       and compared, accesses nothing (6.5p7 governs accesses), and an int
       read through the int * it gives is p7's first bullet */
    if (k == 30) { struct pt s; s.x = k; s.y = k + 1; struct pt2 *q = (struct pt2 *)&s; int *r = &q->y; return r != 0; }
    if (k == 31) { struct pt s; s.x = k; s.y = k + 1; struct pt2 *q = (struct pt2 *)&s; int *r = &q->y; return *r; }
    /* refused: a member of a member, the inner struct's type matching and
       the outer one's not */
    if (k == 32) { struct inner a[2]; a[0].x = k; struct outer *q = (struct outer *)a; return q->in.x; }
    /* allowed: an array member's element read and written, and read through
       + (6.5.2.1p2), over an int array, which counts as its elements */
    if (k == 33) { int a[4]; a[3] = k; struct outer *q = (struct outer *)a; return q->arr[1]; }
    if (k == 34) { int a[4]; a[3] = k; struct outer *q = (struct outer *)a; q->arr[1] = 1; return a[3]; }
    if (k == 35) { int a[4]; a[3] = k; struct outer *q = (struct outer *)a; return *(q->arr + 1); }
    /* refused: struct wrap over struct pt's int, which pt's member holds, so
       no struct wrap object is there (6.5.2.3p3), written and read */
    if (k == 36) { struct pt s; s.x = k; s.y = 0; struct wrap *w = (struct wrap *)&s; w->x = 1; return s.x; }
    if (k == 37) { struct pt s; s.x = k; s.y = 0; struct wrap *w = (struct wrap *)&s; return w->x; }
    /* allowed: struct wrap over an int object and over an int element */
    if (k == 38) { int v = k; struct wrap *w = (struct wrap *)&v; return w->x; }
    if (k == 39) { int a[3]; a[1] = k; struct wrap *w = (struct wrap *)&a[1]; return w->x; }
    /* allowed: struct pt over int a[2], each int member over an int
       element, a member read, the whole struct assigned and copied, and a
       member and the whole struct written */
    if (k == 40) { int a[2]; a[0] = 1; a[1] = k; struct pt *q = (struct pt *)a; return q->y; }
    if (k == 41) { int a[2]; a[0] = 4; a[1] = 1; struct pt *q = (struct pt *)a; struct pt t = {0, 0}; t = *q; return t.x * 10 + t.y; }
    if (k == 42) { int a[2]; a[0] = 4; a[1] = 2; struct pt *q = (struct pt *)a; struct pt t = *q; return t.x * 10 + t.y; }
    if (k == 43) { int a[2]; a[1] = 1; struct pt *q = (struct pt *)a; q->y = 13; return a[1]; }
    if (k == 44) { int a[2]; struct pt s = {4, 4}; struct pt *q = (struct pt *)a; *q = s; return a[0] * 10 + a[1]; }
    /* refused: struct mix over int a[2], its short member over an int
       element */
    if (k == 45) { int a[2]; a[0] = k; a[1] = 1; struct mix *q = (struct mix *)a; struct mix m = *q; return m.x + m.y; }
    /* refused: struct outer's member in over int a[4], in's short member
       over an int element */
    if (k == 46) { int a[4]; a[0] = k; struct outer *q = (struct outer *)a; return q->in.x; }
    /* refused: an int object's second short written through a cast array
       pointer, an indexed store no member access designates */
    if (k == 47) { int v = 0; short (*q)[2] = (short (*)[2])&v; (*q)[1] = 1; return v; }
    /* refused: an array member's element through a pointer to another tag,
       read, written, and read through + (6.5.2.1p2) */
    if (k == 48) { struct ar a = {1, {2, k}}; struct ar2 *pb = (struct ar2 *)&a; return pb->arr[1]; }
    if (k == 49) { struct ar a = {1, {2, 3}}; struct ar2 *pb = (struct ar2 *)&a; pb->arr[1] = k; return a.arr[1]; }
    if (k == 50) { struct ar a = {1, {2, k}}; struct ar2 *pb = (struct ar2 *)&a; return *(pb->arr + 1); }
    /* refused: the same element through & and * */
    if (k == 51) { struct ar a = {1, {2, k}}; struct ar2 *pb = (struct ar2 *)&a; return *(&pb->arr[1]); }
    /* refused: a character member through a pointer to another struct or
       union tag, read, written and through (*p).b, as any member access
       through the wrong tag: gcc -O2 optimizes on these */
    if (k == 52) { struct cb s = {1, {2, (unsigned char)k, 4, 5}}; struct cb2 *p = (struct cb2 *)&s; return p->b[1]; }
    if (k == 53) { struct hd h = {(unsigned char)k, 0}; struct hd2 *ph = (struct hd2 *)&h; return ph->len; }
    if (k == 54) { struct pt s; s.x = k; s.y = 0; union bits *ub = (union bits *)&s; return ub->b[0]; }
    if (k == 55) { struct cb s = {1, {2, 3, 4, 5}}; struct cb2 *p = (struct cb2 *)&s; p->b[0] = 9; return s.b[0]; }
    if (k == 56) { struct cb s = {1, {2, 3, 4, (unsigned char)k}}; struct cb2 *p = (struct cb2 *)&s; return (*p).b[3]; }
    /* allowed: the same member's bytes through a plain character pointer */
    if (k == 57) { struct cb s = {1, {2, 3, (unsigned char)k, 5}}; struct cb2 *p = (struct cb2 *)&s; unsigned char *q = p->b; return q[2]; }
    /* refused: a two-dimensional array member's element through a pointer
       to another tag, read and written */
    if (k == 58) { struct m2 s = {1, {{2, 3}, {k, 5}}}; struct m3 *pb = (struct m3 *)&s; return pb->a[1][0]; }
    if (k == 59) { struct m2 s = {1, {{2, 3}, {4, 5}}}; struct m3 *pb = (struct m3 *)&s; pb->a[1][0] = k; return s.a[1][0]; }
    return 0;
}

/* C11 6.5p6 and p7: an object's effective type, and the lvalue types an
   access to it may use. Cases 0 to 14 are the accesses p7 allows; 15 to 20
   are accesses it does not, each cast landing on an address aligned for its
   new pointee so the misaligned check does not fire first */
struct pt {
    int x;
    int y;
};

struct wrap {
    int x;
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
    /* refused: an int object written through short * */
    if (k == 15) { int v = k; short *q = (short *)&v; *q = 1; return *q + v; }
    /* refused: a long object read through int * at offset 0 */
    if (k == 16) { long v = k; int *q = (int *)&v; return *q; }
    /* refused: an int * object read through void ** (6.7.6.1 gives int * and
       void * no compatibility) */
    if (k == 17) { int v = k; int *p = &v; void **q = (void **)&p; return *q != 0; }
    /* refused: a character object read through _Bool * */
    if (k == 18) { char c = 1; _Bool *q = (_Bool *)&c; return *q; }
    /* refused: an int read at a 4-aligned offset inside a struct's padding */
    if (k == 19) {
        struct gap s;
        unsigned char *b = (unsigned char *)&s;
        for (int i = 0; i < 8; i++) b[i] = (unsigned char)(i == 4);
        return *(int *)((char *)&s + 4);
    }
    /* refused: a struct object written through a union pointer's short
       member, an indexed store and not a store through a deref */
    if (k == 20) { struct outer o; o.in.x = k; ((union bits *)&o)->h[0] = 1; return o.in.x; }
    return 0;
}

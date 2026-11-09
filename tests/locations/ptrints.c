/* C11 6.3.2.3p5, p6 and TS 6010 4.2.5, 4.3.1: casts between pointers and
   integers, through the address types a program declares itself (6.7p3) */
typedef unsigned long uintptr_t;
typedef long intptr_t;
typedef unsigned long size_t;
typedef long ptrdiff_t;

struct pt {
    int x;
    int y;
};

int f(int k) {
    int a = k;
    int w[2] = {k, k + 1};
    /* a round trip, the exposing cast and the rebuilt pointer one statement
       apart */
    if (k == 1) {
        uintptr_t u = (uintptr_t)&a;
        int *p = (int *)u;
        *p = 9;
        return a;
    }
    /* a tag bit in the low bits an int's alignment leaves free */
    if (k == 2) {
        uintptr_t t = (uintptr_t)&a | 1;
        int *p = (int *)(t & ~(uintptr_t)1);
        return (int)(t & 1) * 10 + *p;
    }
    /* two element addresses differ by the element's size */
    if (k == 3) {
        uintptr_t lo = (uintptr_t)&w[0];
        uintptr_t hi = (uintptr_t)&w[1];
        return (int)(hi - lo == sizeof(int)) * 10 + (int)(hi > lo);
    }
    /* a non-constant 0 cast to a pointer is the null pointer */
    if (k == 4) {
        uintptr_t z = (uintptr_t)(k - 4);
        int *p = (int *)z;
        return (p == 0) * 10 + !p;
    }
    /* no exposed object holds this address: the pointer is copied and
       compared, and k == 6 dereferences it */
    if (k == 5) {
        int *p = (int *)((uintptr_t)1 << 20);
        int *q = p;
        return (q == p) * 10 + (p != 0);
    }
    if (k == 6) {
        int *p = (int *)((uintptr_t)1 << 20);
        return *p;
    }
    /* a pointer cast to _Bool is compared with null, nothing exposed */
    if (k == 7) {
        int *p = &a;
        int *z = (int *)(uintptr_t)(k - 7);
        _Bool b = (_Bool)p;
        return b * 10 + (_Bool)z;
    }
    /* the signed address type round-trips too */
    if (k == 8) {
        intptr_t s = (intptr_t)&a;
        int *p = (int *)s;
        return *p;
    }
    /* an int object is aligned for its type (ABI 3.1.2) */
    if (k == 9) {
        uintptr_t u = (uintptr_t)&a;
        return (int)(u % 4 == 0) * 10 + (int)(u % sizeof(int));
    }
    /* a member's address through size_t, and the difference ptrdiff_t gives */
    if (k == 10) {
        struct pt s;
        size_t u = (size_t)&s.y;
        int *p = (int *)u;
        *p = 4;
        ptrdiff_t d = (ptrdiff_t)(u - (size_t)&s.x);
        return s.y * 10 + (int)d;
    }
    /* one past the end, rebuilt, still points into w */
    if (k == 11) {
        uintptr_t e = (uintptr_t)(w + 2);
        int *q = (int *)e;
        return *(q - 1);
    }
    return 0;
}

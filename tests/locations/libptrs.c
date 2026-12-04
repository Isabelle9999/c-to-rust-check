#include <stdio.h>
#include <stdlib.h>
#include <string.h>
/* library functions the semantics runs as steps, through pointers */
void *(*const cp)(void *, const void *, size_t) = memcpy;
void (*fr)(void *) = free;
static int sum(const char *s, int n) {
    unsigned r = 0;
    for (int i = 0; i < n; i++) r = r * 31 + (unsigned char)s[i];
    return (int)(r % 1000003);
}
int f(int k) {
    char b[16] = "abcdefgh";
    void *(*mv)(void *, const void *, size_t) = &memmove;
    void *(*ms)(void *, int, size_t) = memset;
    char *(*sc)(char *, const char *) = strcpy;
    char *(*sn)(char *, const char *, size_t) = strncpy;
    char *(*ca)(char *, const char *) = strcat;
    char *(*nc)(char *, const char *, size_t) = strncat;
    void *(*ma)(size_t) = malloc;
    void *(*cl)(size_t, size_t) = calloc;
    void *(*ra)(void *, size_t) = realloc;
    int (*pc)(int) = putchar;
    int (*ps)(const char *) = *puts;
    int (*fp)(const char *, FILE *) = fputs;
    void (*ex)(int) = exit;
    switch (k) {
    case 0: return cp(b, "xy", 2) == b ? sum(b, 8) : -1;
    case 1: mv(b + 1, b, 4); return sum(b, 8);
    case 2: ms(b, 'z', 3); return sum(b, 8);
    case 3: sc(b, "hi"); return sum(b, 8);
    case 4: sn(b, "q", 4); return sum(b, 8);
    case 5: ca(b, "XY"); return sum(b, 11);
    case 6: nc(b, "XYZ", 2); return sum(b, 11);
    case 7: { int *p = ma(sizeof *p); *p = 41; int v = *p + 1; fr(p); return v; }
    case 8: { int *p = cl(3, sizeof *p); int v = p[0] + p[2]; (*fr)(p); return v; }
    case 9: { char *p = ra(0, 4); p = ra(p, 8); p[7] = 9; int v = p[7]; free(p); return v; }
    case 10: return pc('A') + ps("bc") + fp("d\n", stdout);
    case 11: return (cp == memcpy) + (mv == memmove) * 2 + (ms == memset) * 4 + (fr == free) * 8 +
        (ma == &malloc) * 16 + (ex == exit) * 32 + ((void (*)(int))pc != ex) * 64;
    case 12: ex(3); return 0;
    /* undefined */
    case 13: return cp(b, b + 1, 4) == b;
    case 14: { int *p = ma(4); fr(p); fr(p); return 0; }
    case 15: { int (*bad)(int) = (int (*)(int))cp; return bad(1); }
    case 16: { void (*g)(void *) = (void (*)(void *))ma; g(0); return 0; }
    }
    return 0;
}

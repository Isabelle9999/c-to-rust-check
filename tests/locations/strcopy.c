/* C11 7.24.2, 7.24.3, 7.24.6.1: the copying functions; each case of f
   returns a hash of the destination's bytes, or -1 when the call did not
   return its destination; memcpy's overlap has a size known only at run
   time, which gcc's builtin does not expand */
#include <string.h>
#include <stdlib.h>

struct sp { int *p; int v; };

static int h(const void *p, int n) {
    const unsigned char *q = p;
    int r = 0;
    for (int i = 0; i < n; i++) r = (r * 31 + q[i]) % 1000003;
    return r;
}

static int chk(const void *r, const void *d, int n) { return r == d ? h(d, n) : -1; }

int f(int k) {
    char d[8] = "abcdefg";
    char s[8] = "1234567";
    char t[8] = "ab";
    char e[8] = "";
    char l[10] = "123456789";
    if (k == 0) return chk(memcpy(d, s, 0), d, 8);
    if (k == 1) return chk(memcpy(d, s, 1), d, 8);
    if (k == 2) return chk(memcpy(d, s, 8), d, 8);
    if (k == 3) return chk(memmove(d, s, 0), d, 8);
    if (k == 4) return chk(memmove(d, s, 1), d, 8);
    if (k == 5) return chk(memmove(d, s, 8), d, 8);
    /* overlapping, forward and backward */
    if (k == 6) { void *r = memmove(d + 1, d, 6); return r == d + 1 ? h(d, 8) : -1; }
    if (k == 7) return chk(memmove(d, d + 2, 5), d, 8);
    if (k == 8) return chk(memset(d, 0, 8), d, 8);
    if (k == 9) return chk(memset(d, 255, 3), d, 8);
    if (k == 10) return chk(memset(d, 300, 8), d, 8);
    if (k == 11) return chk(memset(d, 'x', 0), d, 8);
    if (k == 12) return chk(memset(d, 'x', 1), d, 8);
    if (k == 13) return chk(strcpy(d, "hi"), d, 8);
    if (k == 14) return chk(strcpy(d, e), d, 8);
    if (k == 15) return chk(strcpy(d, s), d, 8);
    if (k == 16) return chk(strncpy(d, s, 0), d, 8);
    if (k == 17) return chk(strncpy(d, s, 1), d, 8);
    /* nulls to n, and no null when the source is as long */
    if (k == 18) return chk(strncpy(d, t, 8), d, 8);
    if (k == 19) return chk(strncpy(d, t, 4), d, 8);
    if (k == 20) return chk(strncpy(d, l, 8), d, 8);
    if (k == 21) return chk(strcat(t, "cd"), t, 8);
    if (k == 22) return chk(strcat(t, e), t, 8);
    if (k == 23) return chk(strcat(e, "xyz"), e, 8);
    if (k == 24) return chk(strcat(t, "cdefg"), t, 8);
    if (k == 25) return chk(strncat(t, "cdef", 2), t, 8);
    if (k == 26) return chk(strncat(t, "cd", 5), t, 8);
    if (k == 27) return chk(strncat(t, "cd", 0), t, 8);
    if (k == 28) return chk(strncat(t, "cd", 1), t, 8);
    if (k == 29) return chk(strncat(t, l, 5), t, 8);
    /* a pointer copied, and dereferenced */
    if (k == 30) { int x = 41; struct sp a = { &x, 1 }; struct sp b; memcpy(&b, &a, sizeof a); return *b.p + b.v; }
    /* an int copied into allocated storage, read as int */
    if (k == 31) { int v = 1234567; int *p = malloc(sizeof v); memcpy(p, &v, sizeof v); int r = *p; free(p); return r; }
    if (k == 32) { int v = 7654321; int *p = malloc(sizeof v); int *q = malloc(sizeof v); *p = v; memmove(q, p, sizeof v); int r = *q; free(p); free(q); return r; }
    /* lean only */
    if (k == 33) { int v = 196611; void *p = malloc(sizeof v); memcpy(p, &v, sizeof v); short r = *(short *)p; free(p); return r; }
    if (k == 34) { int u; int w; memcpy(&w, &u, sizeof u); if (w) return 1; return 0; }
    if (k == 35) { int v = 66051; char *p = malloc(sizeof v); const char *q = (const char *)&v; for (int i = 0; i < 4; i++) p[i] = q[i]; short r = *(short *)p; *(int *)p = v; memset(p, 1, 4); r += *(short *)p; free(p); return r; }
    /* undefined */
    if (k == 36) return chk(memcpy(d + 1, d, k - 32), d, 8);
    if (k == 37) return chk(strcpy(d + 1, d), d, 8);
    if (k == 38) return chk(strncpy(d + 2, d, 4), d, 8);
    if (k == 39) return chk(strcat(t, t), t, 8);
    if (k == 40) return chk(strncat(t, t + 1, 1), t, 8);
    if (k == 41) return memcpy(NULL, s, 0) == NULL;
    if (k == 42) return memset(NULL, 1, 0) == NULL;
    if (k == 43) return strncpy(NULL, s, 0) == NULL;
    if (k == 44) return memcpy(NULL, s, 4) == NULL;
    if (k == 45) return strcpy(NULL, s) == NULL;
    if (k == 46) { char w[4]; return chk(strcpy(w, s), w, 4); }
    if (k == 47) { char w[4] = "abc"; return chk(memcpy(d, w, 8), d, 8); }
    if (k == 48) { char *p = "abc"; return chk(strcpy(p, "x"), p, 4); }
    /* a size of (size_t)-1 */
    if (k == 49) return chk(memset(d, 0, (size_t)(k - 50)), d, 8);
    if (k == 50) return chk(strncpy(d, "ab", (size_t)(k - 51)), d, 8);
    /* a null known at run time, each pointer argument */
    if (k == 51) { char *nul = k > 100 ? d : NULL; return memmove(nul, s, 4) == NULL; }
    if (k == 52) { char *nul = k > 100 ? d : NULL; return strcat(nul, s) == NULL; }
    if (k == 53) { char *nul = k > 100 ? d : NULL; return strncat(nul, s, 1) == NULL; }
    if (k == 54) { char *nul = k > 100 ? d : NULL; return chk(strcpy(d, nul), d, 8); }
    if (k == 55) { char *nul = k > 100 ? d : NULL; return chk(strncpy(d, nul, 2), d, 8); }
    if (k == 56) { char *nul = k > 100 ? d : NULL; return chk(memmove(d, nul, 0), d, 8); }
    return -2;
}

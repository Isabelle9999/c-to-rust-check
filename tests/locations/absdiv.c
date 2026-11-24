/* C11 7.22.6: abs, labs, llabs, div, ldiv and lldiv, from the library's
   own C, and errno (7.5); each case of f returns its result, a wide one
   reduced by h */
#include <stdlib.h>
#include <errno.h>
#include <limits.h>

static int h(long long v) { return (int)(v % 1000003); }

static int q(long long quot, long long rem) { return h(quot) * 31 + h(rem); }

/* a div_t passed and returned */
static div_t swap(div_t d) {
    div_t e;
    e.quot = d.rem;
    e.rem = d.quot;
    return e;
}

int f(int k) {
    div_t d;
    ldiv_t l;
    lldiv_t ll;
    if (k == 0) return abs(0);
    if (k == 1) return abs(1);
    if (k == 2) return abs(-1);
    if (k == 3) return abs(INT_MAX);
    if (k == 4) return abs(INT_MIN + 1);
    if (k == 5) return h(labs(0L));
    if (k == 6) return h(labs(1L));
    if (k == 7) return h(labs(-1L));
    if (k == 8) return h(labs(LONG_MAX));
    if (k == 9) return h(labs(LONG_MIN + 1L));
    if (k == 10) return h(llabs(0LL));
    if (k == 11) return h(llabs(1LL));
    if (k == 12) return h(llabs(-1LL));
    if (k == 13) return h(llabs(LLONG_MAX));
    if (k == 14) return h(llabs(LLONG_MIN + 1LL));
    /* the quotient truncated toward zero (7.22.6.2p2) */
    if (k == 15) { d = div(7, 2); return q(d.quot, d.rem); }
    if (k == 16) { d = div(-7, 2); return q(d.quot, d.rem); }
    if (k == 17) { d = div(7, -2); return q(d.quot, d.rem); }
    if (k == 18) { d = div(-7, -2); return q(d.quot, d.rem); }
    if (k == 19) { d = div(INT_MIN, 1); return q(d.quot, d.rem); }
    if (k == 20) { d = div(INT_MAX, INT_MIN); return q(d.quot, d.rem); }
    if (k == 21) { d = div(INT_MIN, INT_MAX); return q(d.quot, d.rem); }
    if (k == 22) { l = ldiv(7L, 2L); return q(l.quot, l.rem); }
    if (k == 23) { l = ldiv(-7L, 2L); return q(l.quot, l.rem); }
    if (k == 24) { l = ldiv(7L, -2L); return q(l.quot, l.rem); }
    if (k == 25) { l = ldiv(-7L, -2L); return q(l.quot, l.rem); }
    if (k == 26) { l = ldiv(LONG_MIN, 1L); return q(l.quot, l.rem); }
    if (k == 27) { l = ldiv(LONG_MAX, LONG_MIN); return q(l.quot, l.rem); }
    if (k == 28) { l = ldiv(LONG_MIN, LONG_MAX); return q(l.quot, l.rem); }
    if (k == 29) { ll = lldiv(7LL, 2LL); return q(ll.quot, ll.rem); }
    if (k == 30) { ll = lldiv(-7LL, 2LL); return q(ll.quot, ll.rem); }
    if (k == 31) { ll = lldiv(7LL, -2LL); return q(ll.quot, ll.rem); }
    if (k == 32) { ll = lldiv(-7LL, -2LL); return q(ll.quot, ll.rem); }
    if (k == 33) { ll = lldiv(LLONG_MIN, 1LL); return q(ll.quot, ll.rem); }
    if (k == 34) { ll = lldiv(LLONG_MAX, LLONG_MIN); return q(ll.quot, ll.rem); }
    if (k == 35) { ll = lldiv(LLONG_MIN, LLONG_MAX); return q(ll.quot, ll.rem); }
    /* held, passed and returned */
    if (k == 36) { d = swap(div(17, 5)); return q(d.quot, d.rem); }
    /* errno: 0 at the start (7.5p3), then as stored */
    if (k == 37) return errno;
    if (k == 38) { errno = 5; return errno; }
    if (k == 39) return EDOM * 10000 + ERANGE * 100 + EILSEQ;
    /* undefined */
    if (k == 40) return abs(INT_MIN);
    if (k == 41) return h(labs(LONG_MIN));
    if (k == 42) return h(llabs(LLONG_MIN));
    if (k == 43) { d = div(INT_MIN, -1); return q(d.quot, d.rem); }
    if (k == 44) { l = ldiv(LONG_MIN, -1L); return q(l.quot, l.rem); }
    if (k == 45) { ll = lldiv(LLONG_MIN, -1LL); return q(ll.quot, ll.rem); }
    if (k == 46) { d = div(k, 0); return q(d.quot, d.rem); }
    return -1;
}

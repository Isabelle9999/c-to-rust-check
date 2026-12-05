/* C11 7.22.1.2 and 7.22.1.4: the strto and ato families, from the
   library's own C; a case combines the result, the end's offset and
   errno */
#include <errno.h>
#include <limits.h>
#include <stdlib.h>

static int mix(unsigned long long v, long n) { return (int)((v % 100003 * 100 + n) * 100 + errno); }

static int l(const char *s, int b) {
    char *e;
    errno = 0;
    long v = strtol(s, &e, b);
    return mix(v < 0 ? 0 - (unsigned long long)v : (unsigned long long)v, e - s) * (v < 0 ? -1 : 1);
}

static int ul(const char *s, int b) {
    char *e;
    errno = 0;
    unsigned long v = strtoul(s, &e, b);
    return mix(v, e - s);
}

static int ll(const char *s, int b) {
    char *e;
    errno = 0;
    long long v = strtoll(s, &e, b);
    return mix(v < 0 ? 0 - (unsigned long long)v : (unsigned long long)v, e - s) * (v < 0 ? -1 : 1);
}

static int ull(const char *s, int b) {
    char *e;
    errno = 0;
    unsigned long long v = strtoull(s, &e, b);
    return mix(v, e - s);
}

/* a bad base: no end stored */
static int bad(int b) {
    char s[] = "12";
    char *e = s + 2;
    errno = 0;
    long v = strtol(s, &e, b);
    return mix((unsigned long long)v, e - s);
}

int f(int k) {
    /* bases */
    if (k == 0) return l("123", 0);
    if (k == 1) return l("1011", 2);
    if (k == 2) return l("777", 8);
    if (k == 3) return l("-42x", 10);
    if (k == 4) return l("ff", 16);
    if (k == 5) return l("zZ", 36);
    /* prefixes */
    if (k == 6) return l("0x1A", 0);
    if (k == 7) return l("0X1f", 16);
    if (k == 8) return l("017", 0);
    if (k == 9) return l("0x", 0);
    if (k == 10) return l("0xg", 16);
    if (k == 11) return l("08", 0);
    if (k == 12) return l("0x1A", 10);
    /* whitespace and signs */
    if (k == 13) return l(" \t\n\v\f\r7", 10);
    if (k == 14) return l("+5", 10);
    if (k == 15) return l("-0x10", 0);
    if (k == 16) return l("  -", 10);
    /* nothing converted */
    if (k == 17) return l("", 10);
    if (k == 18) return l("  xyz", 10);
    if (k == 19) return l("+ 5", 10);
    /* limits */
    if (k == 20) { int r = l("9223372036854775807", 10); return r + (strtol("9223372036854775807", 0, 10) == LONG_MAX); }
    if (k == 21) { int r = l("-9223372036854775808", 10); return r + (strtol("-9223372036854775808", 0, 10) == LONG_MIN); }
    if (k == 22) { int r = l("9223372036854775808", 10); return r + (strtol("9223372036854775808", 0, 10) == LONG_MAX); }
    if (k == 23) { int r = l("-9223372036854775809", 10); return r + (strtol("-9223372036854775809", 0, 10) == LONG_MIN); }
    if (k == 24) return l("99999999999999999999999", 10);
    if (k == 25) return l("7fffffffffffffff", 16);
    /* unsigned */
    if (k == 26) { int r = ul("-1", 10); return r + (strtoul("-1", 0, 10) == ULONG_MAX); }
    if (k == 27) return ul("18446744073709551615", 10);
    if (k == 28) { int r = ul("18446744073709551616", 10); return r + (strtoul("18446744073709551616", 0, 10) == ULONG_MAX); }
    if (k == 29) return ul("-18446744073709551616", 10);
    if (k == 30) return ul("-18446744073709551615", 10);
    if (k == 31) return ul("  0x10", 0);
    if (k == 32) return ull("-2", 10);
    if (k == 33) { int r = ll("-9223372036854775809", 10); return r + (strtoll("-9223372036854775809", 0, 10) == LLONG_MIN); }
    if (k == 34) return ll("123", 0);
    /* bad bases */
    if (k == 35) return bad(1);
    if (k == 36) return bad(37);
    /* a null end; errno as found */
    if (k == 37) return (int)strtol("  -77z", 0, 10);
    if (k == 38) {
        errno = 5;
        strtol("12", 0, 10);
        int a = errno;
        errno = 7;
        strtol("", 0, 10);
        return a * 100 + errno;
    }
    /* ato */
    if (k == 39) return atoi("  -123abc");
    if (k == 40) return atoi("2147483647") % 1000 * 1000 + atoi("-2147483648") % 1000;
    if (k == 41) return (int)(atol("123456789012") % 100003);
    if (k == 42) return (int)(atoll("-123456789012") % 100003);
    /* out of range: glibc's value */
    if (k == 43) return atoi("99999999999");
    if (k == 44) return atoi("-2147483649");
    /* undefined */
    if (k == 45) return atoi(0);
    if (k == 46) return (int)strtol(0, 0, 10);
    if (k == 47) { char a[2] = {'1', '2'}; return (int)strtol(a, 0, 10); }
    /* a const char * end through a cast, a number and nothing converted */
    if (k == 48) {
        const char *s = " 42 x", *e = s;
        long v = strtol(s, (char **)&e, 10);
        int r = (int)(v * 100 + (e - s));
        strtoul(s + 3, (char **)&e, 16);
        return r * 100 + (int)(e - s);
    }
    return -2;
}

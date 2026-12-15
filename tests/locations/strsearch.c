/* C11 7.24: the search and compare functions, from the library's own C;
   each case of f returns its result, a comparison only its sign and a
   search its match's offset or -1 */
#include <string.h>

static int sg(int v) { return (v > 0) - (v < 0); }

static int at(const char *s, const void *p) { return p ? (int)((const char *)p - s) : -1; }

int f(int k) {
    const char *e = "";
    const char *one = "a";
    const char *s = "abcabd";
    const char *u = "xyz";
    const char *hb = "a\xe9";
    if (k == 0) return (int)strlen(e);
    if (k == 1) return (int)strlen(one);
    if (k == 2) return (int)strlen(s);
    if (k == 3) return sg(strcmp(e, e));
    if (k == 4) return sg(strcmp(e, one));
    if (k == 5) return sg(strcmp(one, e));
    if (k == 6) return sg(strcmp(one, "a"));
    if (k == 7) return sg(strcmp(s, "abcabe"));
    if (k == 8) return sg(strcmp("xbcabd", s));
    if (k == 9) return sg(strcmp(s, "abcabd"));
    if (k == 10) return sg(strcmp(hb, "aA"));
    if (k == 11) return sg(strncmp(s, "abd", 2));
    if (k == 12) return sg(strncmp(s, "abd", 3));
    if (k == 13) return sg(strncmp("ab", "ab", 10));
    if (k == 14) return sg(strncmp("ab", "abc", 10));
    if (k == 15) return sg(strncmp(one, "b", 0));
    if (k == 16) return sg(strncmp(hb + 1, one, 1));
    if (k == 17) return sg(strncmp(e, one, 1));
    if (k == 18) return at(e, strchr(e, 'a'));
    if (k == 19) return at(one, strchr(one, 'a'));
    if (k == 20) return at(s, strchr(s, 'a'));
    if (k == 21) return at(s, strchr(s, 'c'));
    if (k == 22) return at(s, strchr(s, 'd'));
    if (k == 23) return at(s, strchr(s, 'z'));
    if (k == 24) return at(s, strchr(s, 0));
    if (k == 25) return at(e, strchr(e, 0));
    if (k == 26) return at(e, strrchr(e, 'a'));
    if (k == 27) return at(one, strrchr(one, 'a'));
    if (k == 28) return at(s, strrchr(s, 'a'));
    if (k == 29) return at(s, strrchr(s, 'd'));
    if (k == 30) return at(u, strrchr(u, 'x'));
    if (k == 31) return at(s, strrchr(s, 'z'));
    if (k == 32) return at(s, strrchr(s, 0));
    if (k == 33) return at(s, strrchr(s, 'a' + 256));
    if (k == 34) return at(e, strstr(e, ""));
    if (k == 35) return at(s, strstr(s, ""));
    if (k == 36) return at(e, strstr(e, "a"));
    if (k == 37) return at(one, strstr(one, "a"));
    if (k == 38) return at(s, strstr(s, "ab"));
    if (k == 39) return at(s, strstr(s, "ca"));
    if (k == 40) return at(s, strstr(s, "abd"));
    if (k == 41) return at(s, strstr(s, "abdx"));
    if (k == 42) return at(one, strstr(one, "ab"));
    if (k == 43) return (int)strspn(e, "ab");
    if (k == 44) return (int)strspn(one, "a");
    if (k == 45) return (int)strspn(s, "ab");
    if (k == 46) return (int)strspn(s, "abcd");
    if (k == 47) return (int)strspn(s, "");
    if (k == 48) return (int)strspn(s, "z");
    if (k == 49) return (int)strcspn(e, "ab");
    if (k == 50) return (int)strcspn(one, "a");
    if (k == 51) return (int)strcspn(s, "c");
    if (k == 52) return (int)strcspn(s, "d");
    if (k == 53) return (int)strcspn(s, "");
    if (k == 54) return (int)strcspn(s, "xyz");
    if (k == 55) return (int)strcspn(s, "ca");
    if (k == 56) return sg(memcmp(s, "abd", 2));
    if (k == 57) return sg(memcmp(s, "abd", 3));
    /* past a null, the bytes after it */
    if (k == 58) return sg(memcmp("a\0b", "a\0c", 3));
    if (k == 59) return sg(memcmp(hb + 1, one, 1));
    if (k == 60) return sg(memcmp(one, "b", 0));
    if (k == 61) return sg(memcmp("b", one, 1));
    if (k == 62) return at(s, memchr(s, 'c', 6));
    if (k == 63) return at(s, memchr(s, 'd', 5));
    if (k == 64) return at(s, memchr(s, 0, 7));
    if (k == 65) return at(s, memchr(s, 'a', 0));
    if (k == 66) return at(one, memchr(one, 'a', 1));
    if (k == 67) return at(hb, memchr(hb, 0xe9, 2));
    if (k == 68) return at(hb, strchr(hb, 0xe9));
    /* undefined */
    if (k == 69) { char w[3] = {'a', 'b', 'c'}; return (int)strlen(w); }
    if (k == 70) { char x[3] = "ab"; return sg(memcmp(x, "ab", 5)); }
    if (k == 71) { char b[4]; b[0] = 'x'; return at(b, memchr(b, 'a', 4)); }
    if (k == 72) return (int)strlen(NULL);
    if (k == 73) return sg(strcmp(NULL, s));
    if (k == 74) return at(s, strstr(s, NULL));
    if (k == 75) return memcmp(NULL, s, 0);
    if (k == 76) return at(s, memchr(NULL, 'a', 0));
    if (k == 77) return strncmp(NULL, s, 0);
    if (k == 78) { char x[4] = "abc", y[4] = "xyz"; return sg(memcmp(x, y, (size_t)(k - 70))); }
    /* an unterminated set or needle, its answer before its end */
    if (k == 79) { char w[2] = {'a', 'b'}; return (int)strspn(one, w); }
    if (k == 80) { char w[2] = {'a', 'b'}; return (int)strcspn("b", w); }
    if (k == 81) { char w[2] = {'a', 'b'}; return at(u, strstr(u, w)); }
    if (k == 82) { const char *nul = k > 100 ? s : NULL; return at(s, strchr(nul, 'a')); }
    if (k == 83) { const char *nul = k > 100 ? s : NULL; return at(s, strrchr(nul, 'a')); }
    if (k == 84) { const char *nul = k > 100 ? s : NULL; return (int)strspn(nul, s); }
    if (k == 85) { const char *nul = k > 100 ? s : NULL; return (int)strspn(s, nul); }
    if (k == 86) { const char *nul = k > 100 ? s : NULL; return (int)strcspn(nul, s); }
    if (k == 87) { const char *nul = k > 100 ? s : NULL; return (int)strcspn(s, nul); }
    if (k == 88) { const char *nul = k > 100 ? s : NULL; return sg(strcmp(s, nul)); }
    if (k == 89) { const char *nul = k > 100 ? s : NULL; return strncmp(s, nul, 0); }
    if (k == 90) { const char *nul = k > 100 ? s : NULL; return memcmp(s, nul, 0); }
    if (k == 91) { const char *nul = k > 100 ? s : NULL; return at(s, strstr(nul, s)); }
    return -2;
}

/* C11 7.4 and 7.11.1.1: ctype.h's functions and setlocale, from the
   library's own C; a function's case combines its results over the
   values, a setlocale case is 1 when the result is the one wanted */
#include <ctype.h>
#include <locale.h>
#include <string.h>

/* eof, then the classes' edges */
static const int v[13] = {-1, 0, '\t', ' ', '0', '9', 'A', 'Z', 'a', 'z', '_', 127, 200};

#define ALL(fn)                                 \
    for (int i = 0; i < 13; i++)                \
        r = (r * 7 + fn(v[i])) % 1000003;       \
    return r

static int c(const char *s) { return s != NULL && strcmp(s, "C") == 0; }

int f(int k) {
    int r = 0;
    if (k == 0) { ALL(isalnum); }
    if (k == 1) { ALL(isalpha); }
    if (k == 2) { ALL(isblank); }
    if (k == 3) { ALL(iscntrl); }
    if (k == 4) { ALL(isdigit); }
    if (k == 5) { ALL(isgraph); }
    if (k == 6) { ALL(islower); }
    if (k == 7) { ALL(isprint); }
    if (k == 8) { ALL(ispunct); }
    if (k == 9) { ALL(isspace); }
    if (k == 10) { ALL(isupper); }
    if (k == 11) { ALL(isxdigit); }
    if (k == 12) { ALL(tolower); }
    if (k == 13) { ALL(toupper); }
    if (k == 14) return c(setlocale(LC_ALL, "C"));
    if (k == 15) return c(setlocale(LC_CTYPE, "POSIX"));
    if (k == 16) return c(setlocale(LC_ALL, ""));
    if (k == 17) return c(setlocale(LC_ALL, 0));
    if (k == 18) return setlocale(LC_ALL, "fr_FR") == NULL;
    if (k == 19) return setlocale(99, "C") == NULL;
    if (k == 20) { setlocale(LC_ALL, "fr_FR"); return c(setlocale(LC_ALL, 0)); }
    /* out of range: glibc's table */
    if (k == 21) return isalpha(-2);
    if (k == 22) return toupper(-50);
    if (k == 23) return isdigit(-128);
    /* undefined */
    if (k == 24) return isalpha(256);
    if (k == 25) return tolower(1000);
    if (k == 26) { char *p = setlocale(LC_ALL, 0); p[0] = 'D'; return 0; }
    if (k == 27) return isalnum(256);
    if (k == 28) return isblank(256);
    if (k == 29) return iscntrl(256);
    if (k == 30) return isgraph(256);
    if (k == 31) return islower(256);
    if (k == 32) return isprint(256);
    if (k == 33) return ispunct(256);
    if (k == 34) return isspace(256);
    if (k == 35) return isupper(256);
    if (k == 36) return isxdigit(256);
    return -2;
}

/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: the argument handling a small command-line tool does
   before its work, here a repeat tool printing its words a given number
   of times; an optional flag first, taken off by shifting the argument
   array down in place over it, the null after the last argument with it,
   then a usage line on stderr and the failure status when an argument is
   missing, a count checked digit by digit against a limit and an error
   naming it on stderr with exit status 1, and the flag's upper-casing
   done in each word's own argument string */
#include <stdio.h>
#include <stdlib.h>

#define MAX_COUNT 100

static void usage(void) {
    fputs("usage: driver [-u] COUNT WORD...\n", stderr);
}

/* -1: not a count */
static int parse_count(const char *s) {
    int n = 0;
    if (*s == '\0')
        return -1;
    for (; *s != '\0'; s++) {
        if (*s < '0' || *s > '9')
            return -1;
        n = n * 10 + (*s - '0');
        if (n > MAX_COUNT)
            return -1;
    }
    return n;
}

static void bad_count(const char *s) {
    fputs("driver: bad count '", stderr);
    fputs(s, stderr);
    fputs("' (0 to 100)\n", stderr);
    exit(1);
}

static void upcase(char *s) {
    for (; *s != '\0'; s++)
        if (*s >= 'a' && *s <= 'z')
            *s = (char)(*s - 'a' + 'A');
}

static void put_word(const char *s) {
    while (*s != '\0')
        putchar(*s++);
}

int main(int argc, char *argv[]) {
    int up = 0;
    int i, n, k;
    if (argc > 1 && argv[1][0] == '-' && argv[1][1] == 'u' && argv[1][2] == '\0') {
        up = 1;
        /* argv[argc] too */
        for (i = 1; i < argc; i++)
            argv[i] = argv[i + 1];
        argc--;
    }
    if (argc < 3) {
        usage();
        return EXIT_FAILURE;
    }
    n = parse_count(argv[1]);
    if (n < 0)
        bad_count(argv[1]);
    if (up)
        for (i = 2; argv[i] != NULL; i++)
            upcase(argv[i]);
    for (k = 0; k < n; k++) {
        for (i = 2; i < argc; i++) {
            if (i > 2)
                fputc(' ', stdout);
            put_word(argv[i]);
        }
        fputc('\n', stdout);
    }
    return 0;
}

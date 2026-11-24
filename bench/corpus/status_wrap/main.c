/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a tool whose exit status is its result, as a checker's
   count of findings is; each argument of up to four decimal digits is a
   count and adds its value, any other adds its length, and the total is
   printed and then returned from main or, with the flag first, handed
   to exit by a helper; the total is not reduced, so a status above 255
   reaches the process's parent as its low eight bits */
#include <stdio.h>
#include <stdlib.h>

static void put_num(int v) {
    if (v >= 10)
        put_num(v / 10);
    putchar('0' + v % 10);
}

static void report(int st) {
    fputs("status ", stdout);
    put_num(st);
    putchar('\n');
}

static void finish(int st) {
    report(st);
    exit(st);
}

/* a count's value, else the length */
static int weigh(const char *s) {
    int n, v = 0, digits = 1;
    for (n = 0; s[n] != '\0'; n++) {
        if (s[n] < '0' || s[n] > '9')
            digits = 0;
        else if (n < 4)
            v = v * 10 + (s[n] - '0');
    }
    return digits && n > 0 && n <= 4 ? v : n;
}

int main(int argc, char *argv[]) {
    int i = 1, st = 0, ex = 0;
    if (argc > 1 && argv[1][0] == '-' && argv[1][1] == 'e' && argv[1][2] == '\0') {
        ex = 1;
        i++;
    }
    for (; i < argc; i++)
        st += weigh(argv[i]);
    if (ex)
        finish(st);
    report(st);
    return st;
}

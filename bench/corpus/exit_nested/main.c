/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: the recursive-descent parser of an expression
   calculator, its one argument the expression, over decimal numbers,
   + - * and parentheses with the usual precedence; a syntax error found
   at any depth of the descent is reported on stderr with its column by
   a helper that ends the run with exit status 2, and the help option is
   handled two calls below main, printing the help and exiting with the
   success status; it allocates nothing */
#include <stdio.h>
#include <stdlib.h>

static const char *src;
static int pos;

static void put_num(long v, FILE *f) {
    if (v < 0) {
        putc('-', f);
        v = -v;
    }
    if (v >= 10)
        put_num(v / 10, f);
    putc((int)('0' + v % 10), f);
}

static void fail(const char *what) {
    fputs("driver: ", stderr);
    fputs(what, stderr);
    fputs(" at column ", stderr);
    put_num(pos + 1, stderr);
    fputc('\n', stderr);
    exit(2);
}

static long expr(void);

static long primary(void) {
    long v = 0;
    if (src[pos] == '(') {
        pos++;
        v = expr();
        if (src[pos] != ')')
            fail("expected ')'");
        pos++;
        return v;
    }
    if (src[pos] < '0' || src[pos] > '9')
        fail("expected a number");
    while (src[pos] >= '0' && src[pos] <= '9')
        v = v * 10 + (src[pos++] - '0');
    return v;
}

static long term(void) {
    long v = primary();
    while (src[pos] == '*') {
        pos++;
        v *= primary();
    }
    return v;
}

static long expr(void) {
    long v = term();
    while (src[pos] == '+' || src[pos] == '-') {
        char op = src[pos++];
        long r = term();
        v = op == '+' ? v + r : v - r;
    }
    return v;
}

static void help(void) {
    puts("usage: driver EXPR");
    puts("evaluates EXPR: numbers, + - * and parentheses");
    exit(EXIT_SUCCESS);
}

static void options(const char *arg) {
    if (arg[0] == '-' && arg[1] == 'h' && arg[2] == '\0')
        help();
}

int main(int argc, char *argv[]) {
    long v;
    if (argc != 2) {
        fputs("usage: driver EXPR\n", stderr);
        return 1;
    }
    options(argv[1]);
    src = argv[1];
    v = expr();
    if (src[pos] != '\0')
        fail("unexpected character");
    put_num(v, stdout);
    putchar('\n');
    return 0;
}

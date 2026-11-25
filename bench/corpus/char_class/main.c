/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a character census of the kind a text or encoding checker
   prints; it sets the "C" locale with setlocale and checks the name it
   gives, reads stdin with getchar to EOF, and counts each byte, as an
   unsigned char, in each of ctype's twelve classes, checking that EOF is
   in none; it prints the counts and, keeping the first 47 bytes, the
   input folded by toupper and by tolower with each control byte shown
   as '.'; -c prints the counts only, -f the folds only, and any other
   argument gives a usage line and status 2 */
#include <stdio.h>
#include <string.h>
#include <ctype.h>
#include <locale.h>

#define NCLASS 12
#define KEEP 48

static const char *const names[NCLASS] = {
    "alnum", "alpha", "blank", "cntrl", "digit", "graph",
    "lower", "print", "punct", "space", "upper", "xdigit"};

/* the classes c is in, a bit each */
static int classes(int c) {
    int m = 0;
    m += isalnum(c) ? 1 : 0;
    m += isalpha(c) ? 2 : 0;
    m += isblank(c) ? 4 : 0;
    m += iscntrl(c) ? 8 : 0;
    m += isdigit(c) ? 16 : 0;
    m += isgraph(c) ? 32 : 0;
    m += islower(c) ? 64 : 0;
    m += isprint(c) ? 128 : 0;
    m += ispunct(c) ? 256 : 0;
    m += isspace(c) ? 512 : 0;
    m += isupper(c) ? 1024 : 0;
    m += isxdigit(c) ? 2048 : 0;
    return m;
}

int main(int argc, char *argv[]) {
    int counts[NCLASS] = {0};
    char up[KEEP], lo[KEEP];
    const char *loc;
    int counting = 1, folding = 1, n = 0, kept = 0, c, m, i;
    unsigned char b;
    if (argc == 2 && strcmp(argv[1], "-c") == 0)
        folding = 0;
    else if (argc == 2 && strcmp(argv[1], "-f") == 0)
        counting = 0;
    else if (argc != 1) {
        fprintf(stderr, "usage: %s [-c|-f] < FILE\n", argv[0]);
        return 2;
    }
    loc = setlocale(LC_ALL, "C");
    if (loc == NULL || strcmp(loc, "C") != 0) {
        fprintf(stderr, "%s: no C locale\n", argv[0]);
        return 2;
    }
    if (classes(EOF) != 0) {
        fprintf(stderr, "%s: EOF in a class\n", argv[0]);
        return 2;
    }
    while ((c = getchar()) != EOF) {
        b = (unsigned char)c;
        n++;
        m = classes(b);
        for (i = 0; i < NCLASS; i++)
            if (m & (1 << i))
                counts[i]++;
        if (kept < KEEP - 1) {
            up[kept] = (char)(isprint(b) || b > 127 ? toupper(b) : '.');
            lo[kept] = (char)(isprint(b) || b > 127 ? tolower(b) : '.');
            kept++;
        }
    }
    up[kept] = '\0';
    lo[kept] = '\0';
    if (counting) {
        printf("%d bytes\n", n);
        for (i = 0; i < NCLASS; i++)
            printf("%-6s %d\n", names[i], counts[i]);
    }
    if (folding)
        printf("upper [%s]%s\nlower [%s]\n", up, kept < n ? " cut" : "", lo);
    return 0;
}

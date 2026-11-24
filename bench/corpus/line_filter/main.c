/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a line filter of the kind a search tool is, reading
   stdin a fixed-size chunk at a time and joining each line's chunks in a
   buffer grown as it goes, so a line of any length is one string, the
   last line with or without its newline; it prints each line holding
   the pattern after its number, with a substring search of its own, and
   a count of the matches on stderr, or with its count flag reads stdin
   a character at a time and prints the length of each line instead;
   every buffer it grows it frees */
#include <stdio.h>
#include <stdlib.h>

static void put_num(int v, FILE *f) {
    if (v >= 10)
        put_num(v / 10, f);
    putc('0' + v % 10, f);
}

static int contains(const char *s, const char *pat) {
    int i;
    if (*pat == '\0')
        return 1;
    for (; *s != '\0'; s++) {
        for (i = 0; pat[i] != '\0' && s[i] == pat[i]; i++)
            ;
        if (pat[i] == '\0')
            return 1;
    }
    return 0;
}

/* null at the end, or on no memory */
static char *read_line(void) {
    char buf[16];
    char *line = NULL;
    int n = 0;
    while (fgets(buf, sizeof buf, stdin) != NULL) {
        int k = 0;
        char *p;
        while (buf[k] != '\0')
            k++;
        p = realloc(line, n + k + 1);
        if (p == NULL) {
            free(line);
            return NULL;
        }
        line = p;
        for (int i = 0; i <= k; i++)
            line[n + i] = buf[i];
        n += k;
        if (line[n - 1] == '\n')
            break;
    }
    if (line != NULL && line[n - 1] == '\n')
        line[n - 1] = '\0';
    return line;
}

static int filter(const char *pat) {
    int no = 0, hits = 0;
    char *line;
    while ((line = read_line()) != NULL) {
        no++;
        if (contains(line, pat)) {
            hits++;
            put_num(no, stdout);
            putc(':', stdout);
            puts(line);
        }
        free(line);
    }
    fputs("driver: ", stderr);
    put_num(hits, stderr);
    fputs(" of ", stderr);
    put_num(no, stderr);
    fputs(" lines\n", stderr);
    return hits > 0 ? 0 : 1;
}

static int count(void) {
    int c, len, total = 0;
    while ((c = getchar()) != EOF) {
        for (len = 0; c != '\n' && c != EOF; c = fgetc(stdin))
            len++;
        total += len + (c == '\n');
        put_num(len, stdout);
        putc('\n', stdout);
    }
    fputs("driver: ", stderr);
    put_num(total, stderr);
    fputs(" characters\n", stderr);
    return 0;
}

int main(int argc, char *argv[]) {
    if (argc != 2) {
        fputs("usage: driver -c | driver PATTERN\n", stderr);
        return 1;
    }
    if (argv[1][0] == '-' && argv[1][1] == 'c' && argv[1][2] == '\0')
        return count();
    return filter(argv[1]);
}

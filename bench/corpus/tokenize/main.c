/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a tokenizer of a small command file of the kind a build or
   config tool reads; it reads stdin a line at a time with fgets, cuts the
   newline that memchr finds, and splits each line into words with strspn
   and strcspn over a set of blanks and commas, skipping blank and comment
   lines; the first word is a keyword matched with strcmp, a "no" prefix
   with strncmp: "set" splits key=value pairs at strchr's '=' and pads the
   keys to the widest by strlen, "src" names each file's suffix by
   strrchr's '.', "find" gives where strstr finds a needle in each word,
   "same" orders two fields by memcmp; an unknown keyword or a missing
   operand is reported with its line number on stderr and gives status 1,
   an argument a usage line and status 2 */
#include <stdio.h>
#include <string.h>

#define MAXW 40

static const char *const delim = " \t,";

/* the next word at *p, cut by a null */
static char *next_word(char **p) {
    char *s = *p + strspn(*p, delim);
    size_t k;
    if (*s == '\0') {
        *p = s;
        return NULL;
    }
    k = strcspn(s, delim);
    *p = s + k;
    if (s[k] != '\0') {
        s[k] = '\0';
        *p = s + k + 1;
    }
    return s;
}

/* memcmp's order, then the length's */
static const char *order(const char *a, const char *b) {
    size_t la = strlen(a), lb = strlen(b);
    int r = memcmp(a, b, la < lb ? la : lb);
    if (r == 0)
        r = la < lb ? -1 : la > lb;
    return r < 0 ? "before" : r > 0 ? "after" : "same as";
}

int main(int argc, char *argv[]) {
    char line[80];
    char *ws[MAXW];
    char *p, *nl, *eq, *dot, *at;
    int no = 0, bad = 0, n, i;
    size_t width, k;
    if (argc != 1) {
        fprintf(stderr, "usage: %s < FILE\n", argv[0]);
        return 2;
    }
    while (fgets(line, sizeof line, stdin) != NULL) {
        no++;
        nl = memchr(line, '\n', strlen(line));
        if (nl != NULL)
            *nl = '\0';
        p = line;
        n = 0;
        while (n < MAXW && (ws[n] = next_word(&p)) != NULL)
            n++;
        if (n == 0 || ws[0][0] == '#')
            continue;
        width = 0;
        for (i = 1; i < n; i++) {
            k = strlen(ws[i]);
            eq = strchr(ws[i], '=');
            if (eq != NULL)
                k = (size_t)(eq - ws[i]);
            if (k > width)
                width = k;
        }
        if (strcmp(ws[0], "set") == 0) {
            for (i = 1; i < n; i++) {
                eq = strchr(ws[i], '=');
                if (eq == NULL) {
                    printf("  %-*s on\n", (int)width, ws[i]);
                    continue;
                }
                *eq = '\0';
                printf("  %-*s = '%s'\n", (int)width, ws[i], eq + 1);
            }
        } else if (strcmp(ws[0], "src") == 0) {
            for (i = 1; i < n; i++) {
                dot = strrchr(ws[i], '.');
                if (dot == NULL || dot == ws[i])
                    printf("  %-*s no suffix\n", (int)width, ws[i]);
                else
                    printf("  %-*s .%s\n", (int)width, ws[i], dot + 1);
            }
        } else if (strcmp(ws[0], "find") == 0 && n >= 2) {
            for (i = 2; i < n; i++) {
                at = strstr(ws[i], ws[1]);
                if (at == NULL)
                    printf("  %-*s -\n", (int)width, ws[i]);
                else
                    printf("  %-*s at %d\n", (int)width, ws[i], (int)(at - ws[i]));
            }
        } else if (strcmp(ws[0], "same") == 0 && n == 3) {
            printf("  %s is %s %s\n", ws[1], order(ws[1], ws[2]), ws[2]);
        } else if (strncmp(ws[0], "no", 2) == 0 && ws[0][2] != '\0') {
            printf("  %s off\n", ws[0] + 2);
        } else if (strcmp(ws[0], "find") == 0 || strcmp(ws[0], "same") == 0) {
            fprintf(stderr, "%s: line %d: %s: wrong operands (%d)\n", argv[0], no, ws[0], n - 1);
            bad = 1;
        } else {
            fprintf(stderr, "%s: line %d: unknown keyword '%s'\n", argv[0], no, ws[0]);
            bad = 1;
        }
    }
    printf("%d lines\n", no);
    return bad;
}

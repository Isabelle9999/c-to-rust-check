/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a parser of a line-oriented record file of the kind an
   inventory or config tool reads; it reads stdin a line at a time with
   fgets and parses each line with sscanf into a record, a key read by a
   scanset, a colon, a one-letter kind, a number and the rest of the line
   if any, skipping comment and blank lines; it prints each record with
   printf, reports each malformed line with its number on stderr, and
   exits with the number of bad lines, or 255 with a usage line for an
   argument */
#include <stdio.h>

struct rec {
    char key[16];
    char kind;
    int num;
    char rest[40];
};

int main(int argc, char *argv[]) {
    char line[64];
    struct rec r;
    int no = 0, bad = 0, recs = 0, n;
    if (argc != 1) {
        fprintf(stderr, "usage: %s < FILE\n", argv[0]);
        return 255;
    }
    while (fgets(line, sizeof line, stdin) != NULL) {
        no++;
        if (line[0] == '#' || line[0] == '\n')
            continue;
        r.rest[0] = '\0';
        n = sscanf(line, "%15[a-z_]:%c %d %39[^\n]", r.key, &r.kind, &r.num, r.rest);
        if (n < 3 || r.kind < 'a' || r.kind > 'z') {
            fprintf(stderr, "%s: line %d: malformed (%d fields)\n", argv[0], no, n);
            bad++;
            continue;
        }
        recs++;
        printf("%-15s %c %6d %s\n", r.key, r.kind, r.num, r.rest);
    }
    printf("%d records, %d bad\n", recs, bad);
    return bad;
}

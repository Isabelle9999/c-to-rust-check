/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a byte dumper of the kind od, xxd and hexdump are; it
   reads stdin in rows of 8 bytes with fread and prints each row's offset,
   its bytes in hex and its printable characters, a dot for the others,
   then the offset past the last byte; with -w it reads 4-byte words with
   fread, one element a call, and prints their count and sum and the bytes
   of a partial last word, which fread stores but does not count; any
   other argument gives a usage line on stderr and status 2 */
#include <stdio.h>
#include <string.h>

static void row(unsigned long off, const unsigned char *b, unsigned long n) {
    unsigned long i;
    printf("%08lx  ", off);
    for (i = 0; i < 8; i++) {
        if (i < n)
            printf("%02x ", (unsigned)b[i]);
        else
            printf("   ");
    }
    putchar('|');
    for (i = 0; i < n; i++)
        putchar(b[i] >= 32 && b[i] < 127 ? b[i] : '.');
    printf("|\n");
}

static int words(void) {
    unsigned int w = 0;
    unsigned long sum = 0, k = 0;
    const unsigned char *p = (const unsigned char *)&w;
    while (fread(&w, sizeof w, 1, stdin) == 1) {
        sum += w;
        k++;
        w = 0;
    }
    printf("%lu words, sum %lu\n", k, sum);
    if (w != 0)
        printf("partial word: %02x %02x %02x %02x\n", (unsigned)p[0], (unsigned)p[1],
               (unsigned)p[2], (unsigned)p[3]);
    return 0;
}

int main(int argc, char *argv[]) {
    unsigned char b[8];
    unsigned long off = 0, n;
    if (argc > 2 || (argc == 2 && strcmp(argv[1], "-w") != 0)) {
        fprintf(stderr, "usage: %s [-w] < FILE\n", argv[0]);
        return 2;
    }
    if (argc == 2)
        return words();
    n = fread(b, 1, sizeof b, stdin);
    while (n > 0) {
        row(off, b, n);
        off += n;
        n = fread(b, 1, sizeof b, stdin);
    }
    printf("%08lx\n", off);
    return 0;
}

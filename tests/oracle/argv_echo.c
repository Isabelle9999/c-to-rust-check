#include <stdio.h>
/* prints argv, argv[0] first, a line each; copies stdin to stdout; exits with argc */
int main(int argc, char *argv[]) {
    int c;
    for (int i = 0; i < argc; i++)
        puts(argv[i]);
    while ((c = getchar()) != EOF)
        putchar(c);
    return argc;
}

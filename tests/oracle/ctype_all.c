#include <ctype.h>
#include <stdio.h>
/* each value from EOF to 255, then the fourteen functions' results */

int main(void) {
    for (int c = -1; c <= 255; c++)
        printf("%d %d %d %d %d %d %d %d %d %d %d %d %d %d %d\n", c, isalnum(c), isalpha(c),
               isblank(c), iscntrl(c), isdigit(c), isgraph(c), islower(c), isprint(c),
               ispunct(c), isspace(c), isupper(c), isxdigit(c), tolower(c), toupper(c));
    return 0;
}

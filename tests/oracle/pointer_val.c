#include <stdio.h>
/* prints stack address; output differs between runs under ASLR */
int main(void) {
    int x = 0;
    printf("%p\n", (void *)&x);
    return 0;
}

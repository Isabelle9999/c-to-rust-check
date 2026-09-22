#include <stdio.h>
#include <stdlib.h>
/* noinline prevents interprocedural -Wmaybe-uninitialized; MSan detects at runtime */
__attribute__((noinline))
static int *alloc_uninit(void) {
    return malloc(sizeof(int));
}
int main(void) {
    int *p = alloc_uninit();
    if (!p) return 1;
    printf("%d\n", *p);
    free(p);
    return 0;
}

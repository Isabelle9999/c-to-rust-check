#include <stdio.h>
/* unbounded recursion via function pointer; stack overflow is RESOURCE */
typedef int (*ifunc)(int);
static ifunc recurse_fn;
static int f(int x) { return recurse_fn(x + 1); }
int main(void) {
    recurse_fn = f;
    printf("%d\n", f(0));
    return 0;
}

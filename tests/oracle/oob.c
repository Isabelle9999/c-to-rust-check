#include <stdio.h>
/* reads one int i, prints a[i]; OOB for i >= 4 (ASan detects at runtime) */
static int rd(int *p, int i) { return p[i]; }
int main(void) {
    int a[4] = {1, 2, 3, 4};
    int i;
    if (scanf("%d", &i) != 1) i = 5;
    printf("%d\n", rd(a, i));
    return 0;
}

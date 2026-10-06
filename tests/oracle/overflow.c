#include <stdio.h>
/* reads one int x, prints x + 1; triggers signed-integer-overflow for INT_MAX */
int main(void) {
    int x;
    if (scanf("%d", &x) != 1) return 1;
    printf("%d\n", x + 1);
    return 0;
}

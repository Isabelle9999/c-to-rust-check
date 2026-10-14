#include <stdio.h>
/* reads one int k and prints *p: p is null for k == 1, points to an object
   whose block ended for k == 2, and to one whose function returned for k == 3 */
static int *escape(int n) {
    int y = n;
    int *p = &y;
    return p;
}
int main(void) {
    int k;
    if (scanf("%d", &k) != 1) return 1;
    int x = k;
    int *p = &x;
    if (k == 1) p = 0;
    if (k == 2) {
        int y = k;
        p = &y;
    }
    if (k == 3) p = escape(k);
    printf("%d\n", *p);
    return 0;
}

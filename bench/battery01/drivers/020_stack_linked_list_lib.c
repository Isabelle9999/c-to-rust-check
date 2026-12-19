/* mirrors Public-Tests/B01_synthetic/020_stack_linked_list_lib/runner/src/main.rs */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "simplestruct.h"

static long long rd_int(void) {
    long long x;
    if (scanf("%lld", &x) != 1) exit(2);
    return x;
}

static unsigned long long rd_uint(void) {
    unsigned long long x;
    if (scanf("%llu", &x) != 1) exit(2);
    return x;
}

static void *new_buf(size_t n) {
    void *p = malloc(n);
    if (!p) exit(2);
    return p;
}

int main(void) {
    size_t n_values = rd_uint();
    int *s_values = n_values ? new_buf(n_values * sizeof(int)) : NULL;
    for (size_t i = 0; i < n_values; i++) s_values[i] = (int)rd_int();
    int s_returns;
    s_returns = (int)rd_int();
    /* the list, in one array */
    struct ListNode *nodes =
        n_values ? new_buf(n_values * sizeof(struct ListNode)) : NULL;
    for (size_t i = 0; i < n_values; i++) {
        nodes[i].value = s_values[i];
        nodes[i].next = i + 1 < n_values ? &nodes[i + 1] : NULL;
    }
    s_returns = smallestValue(nodes);
    printf("== state\n");
    printf("%zu", n_values);
    for (size_t i = 0; i < n_values; i++) {
        printf(" ");
        printf("%lld", (long long)s_values[i]);
    }
    printf("\n");
    printf("%lld", (long long)s_returns);
    printf("\n");
    free(nodes);
    free(s_values);
    return 0;
}

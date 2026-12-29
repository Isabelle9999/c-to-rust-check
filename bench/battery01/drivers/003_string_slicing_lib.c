/* mirrors Public-Tests/B01_synthetic/003_string_slicing_lib/runner/src/main.rs */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "slicing.h"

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

static unsigned long long rd_hex(void) {
    unsigned long long x;
    if (scanf("%llx", &x) != 1) exit(2);
    return x;
}

static void *new_buf(size_t n) {
    void *p = malloc(n);
    if (!p) exit(2);
    return p;
}

static char *rd_str(size_t *n) {
    *n = rd_uint();
    char *s = new_buf(*n + 1);
    for (size_t i = 0; i < *n; i++) s[i] = (char)rd_hex();
    s[*n] = 0;
    return s;
}

static void wr_str(const char *s, size_t n) {
    printf("%zu", n);
    for (size_t i = 0; i < n; i++) printf(" %02x", (unsigned char)s[i]);
}

/* p, or null when absent */
static int *rd_opt(int *p) {
    if (!rd_uint()) return NULL;
    *p = (int)rd_int();
    return p;
}

static void wr_opt(const int *p) {
    if (p) printf("1 %d", *p);
    else printf("0");
}

int main(void) {
    size_t n_mystr;
    char *s_mystr = rd_str(&n_mystr);
    int start, stop;
    int *s_start_ptr = rd_opt(&start);
    int *s_stop_ptr = rd_opt(&stop);
    int s_returns;
    s_returns = (int)rd_int();
    s_returns = slice(s_mystr, s_start_ptr, s_stop_ptr);
    printf("== state\n");
    wr_str(s_mystr, n_mystr);
    printf("\n");
    wr_opt(s_start_ptr);
    printf("\n");
    wr_opt(s_stop_ptr);
    printf("\n");
    printf("%lld", (long long)s_returns);
    printf("\n");
    free(s_mystr);
    return 0;
}

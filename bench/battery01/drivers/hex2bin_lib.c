/* mirrors Public-Tests/B01_organic/hex2bin_lib/runner/src/main.rs */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lib.h"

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
    size_t n_bin = rd_uint();
    unsigned char *s_bin = n_bin ? new_buf(n_bin * sizeof(unsigned char)) : NULL;
    for (size_t i = 0; i < n_bin; i++) s_bin[i] = (unsigned char)rd_uint();
    size_t s_bin_maxlen;
    s_bin_maxlen = (size_t)rd_uint();
    size_t n_hex = rd_uint();
    char *s_hex = n_hex ? new_buf(n_hex * sizeof(char)) : NULL;
    for (size_t i = 0; i < n_hex; i++) s_hex[i] = (char)rd_int();
    size_t s_hex_len;
    s_hex_len = (size_t)rd_uint();
    size_t n_ignore = rd_uint();
    char *s_ignore = n_ignore ? new_buf(n_ignore * sizeof(char)) : NULL;
    for (size_t i = 0; i < n_ignore; i++) s_ignore[i] = (char)rd_int();
    char s_hex_end_p;
    s_hex_end_p = (char)rd_int();
    int s_returns;
    s_returns = (int)rd_int();
    free(s_bin);
    n_bin = s_bin_maxlen;
    s_bin = n_bin ? calloc(n_bin, sizeof *s_bin) : NULL;
    if (n_bin && !s_bin) exit(2);
    /* the integer as a pointer, null for 0 */
    const char **end = (const char **)(intptr_t)s_hex_end_p;
    s_returns = hex2bin(s_bin, s_bin_maxlen, s_hex, s_hex_len, s_ignore, end);
    printf("== state\n");
    printf("%zu", n_bin);
    for (size_t i = 0; i < n_bin; i++) {
        printf(" ");
        printf("%llu", (unsigned long long)s_bin[i]);
    }
    printf("\n");
    printf("%llu", (unsigned long long)s_bin_maxlen);
    printf("\n");
    printf("%zu", n_hex);
    for (size_t i = 0; i < n_hex; i++) {
        printf(" ");
        printf("%lld", (long long)s_hex[i]);
    }
    printf("\n");
    printf("%llu", (unsigned long long)s_hex_len);
    printf("\n");
    printf("%zu", n_ignore);
    for (size_t i = 0; i < n_ignore; i++) {
        printf(" ");
        printf("%lld", (long long)s_ignore[i]);
    }
    printf("\n");
    printf("%lld", (long long)s_hex_end_p);
    printf("\n");
    printf("%lld", (long long)s_returns);
    printf("\n");
    free(s_bin);
    free(s_hex);
    free(s_ignore);
    return 0;
}

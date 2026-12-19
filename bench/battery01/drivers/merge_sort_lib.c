/* mirrors Public-Tests/B01_organic/merge_sort_lib/runner/src/main.rs */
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

/* a vec, null when empty */
static spritebatch_sprite_t *rd_sprites(size_t *n) {
    *n = rd_uint();
    spritebatch_sprite_t *p = *n ? new_buf(*n * sizeof *p) : NULL;
    for (size_t i = 0; i < *n; i++) {
        p[i].texture_id = rd_uint();
        p[i].sort_bits = (int)rd_int();
    }
    return p;
}

static void wr_sprites(const spritebatch_sprite_t *p, size_t n) {
    printf("%zu", n);
    for (size_t i = 0; i < n; i++) printf(" %llu %d", p[i].texture_id, p[i].sort_bits);
}

int main(void) {
    size_t n_a, n_b;
    spritebatch_sprite_t *s_a = rd_sprites(&n_a);
    spritebatch_sprite_t *s_b = rd_sprites(&n_b);
    int s_size;
    s_size = (int)rd_int();
    free(s_b);
    n_b = (size_t)s_size;
    s_b = n_b ? calloc(n_b, sizeof *s_b) : NULL;
    if (n_b && !s_b) exit(2);
    merge_sort(s_a, s_b, s_size);
    printf("== state\n");
    wr_sprites(s_a, n_a);
    printf("\n");
    wr_sprites(s_b, n_b);
    printf("\n");
    printf("%lld", (long long)s_size);
    printf("\n");
    free(s_a);
    free(s_b);
    return 0;
}

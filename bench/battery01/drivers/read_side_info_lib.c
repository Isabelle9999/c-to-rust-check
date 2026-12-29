/* mirrors Public-Tests/B01_organic/read_side_info_lib/runner/src/main.rs */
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

static void rd_bytes(uint8_t *p, size_t n) {
    for (size_t i = 0; i < n; i++) p[i] = (uint8_t)rd_uint();
}

static void wr_bytes(const uint8_t *p, size_t n) {
    for (size_t i = 0; i < n; i++) {
        if (i) printf(" ");
        printf("%d", p[i]);
    }
}

/* its table goes to tab */
static void rd_granule(L3_gr_info_t *g, uint8_t *tab) {
    rd_bytes(tab, 23);
    g->sfbtab = tab;
    g->part_23_length = (uint16_t)rd_uint();
    g->big_values = (uint16_t)rd_uint();
    g->scalefac_compress = (uint16_t)rd_uint();
    g->global_gain = (uint8_t)rd_uint();
    g->block_type = (uint8_t)rd_uint();
    g->mixed_block_flag = (uint8_t)rd_uint();
    g->n_long_sfb = (uint8_t)rd_uint();
    g->n_short_sfb = (uint8_t)rd_uint();
    rd_bytes(g->table_select, 3);
    rd_bytes(g->region_count, 3);
    rd_bytes(g->subblock_gain, 3);
    g->preflag = (uint8_t)rd_uint();
    g->scalefac_scale = (uint8_t)rd_uint();
    g->count1_table = (uint8_t)rd_uint();
    g->scfsi = (uint8_t)rd_uint();
}

/* the 23 bytes its table pointer has now */
static void wr_granule(const L3_gr_info_t *g) {
    wr_bytes(g->sfbtab, 23);
    printf(" %d", g->part_23_length);
    printf(" %d", g->big_values);
    printf(" %d", g->scalefac_compress);
    printf(" %d", g->global_gain);
    printf(" %d", g->block_type);
    printf(" %d", g->mixed_block_flag);
    printf(" %d", g->n_long_sfb);
    printf(" %d", g->n_short_sfb);
    printf(" ");
    wr_bytes(g->table_select, 3);
    printf(" ");
    wr_bytes(g->region_count, 3);
    printf(" ");
    wr_bytes(g->subblock_gain, 3);
    printf(" %d", g->preflag);
    printf(" %d", g->scalefac_scale);
    printf(" %d", g->count1_table);
    printf(" %d", g->scfsi);
}

int main(void) {
    size_t n_b_buf = rd_uint();
    unsigned char *s_b_buf = n_b_buf ? new_buf(n_b_buf * sizeof(unsigned char)) : NULL;
    for (size_t i = 0; i < n_b_buf; i++) s_b_buf[i] = (unsigned char)rd_uint();
    int s_b_pos;
    s_b_pos = (int)rd_int();
    int s_b_limit;
    s_b_limit = (int)rd_int();
    uint8_t tabs[4][23];
    L3_gr_info_t l_l[4];
    for (size_t i = 0; i < 4; i++) rd_granule(&l_l[i], tabs[i]);
    uint8_t s_hdr[4];
    rd_bytes(s_hdr, 4);
    int s_returns;
    s_returns = (int)rd_int();
    bs_t l_b;
    l_b.buf = s_b_buf;
    l_b.pos = s_b_pos;
    l_b.limit = s_b_limit;
    s_returns = read_side_info(&l_b, l_l, s_hdr);
    s_b_pos = l_b.pos;
    s_b_limit = l_b.limit;
    printf("== state\n");
    printf("%zu", n_b_buf);
    for (size_t i = 0; i < n_b_buf; i++) {
        printf(" ");
        printf("%llu", (unsigned long long)s_b_buf[i]);
    }
    printf("\n");
    printf("%lld", (long long)s_b_pos);
    printf("\n");
    printf("%lld", (long long)s_b_limit);
    printf("\n");
    for (size_t i = 0; i < 4; i++) {
        if (i) printf(" ");
        wr_granule(&l_l[i]);
    }
    printf("\n");
    wr_bytes(s_hdr, 4);
    printf("\n");
    printf("%lld", (long long)s_returns);
    printf("\n");
    free(s_b_buf);
    return 0;
}

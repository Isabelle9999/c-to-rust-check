/* surface | ht_table | int ht_table(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. ht_create, ht_destroy and ht_length
   are upstream's, with ht_entry and struct ht before them and the header's
   `typedef struct ht ht;`, with these changes: the macro INITIAL_CAPACITY
   expanded to 16, NULL written 0, upstream's comments dropped, and size_t
   declared here as glibc gives it on x86-64 and malloc, calloc and free
   declared here instead of by <stdlib.h>. the entry ht_table is new: it
   creates a table, puts heap copies of up to 8 keys of 1 to 6 letters
   built from a and b into distinct slots b picks, each copied by a loop as
   ht_set_entry's strdup would, and sets length to their count; it counts
   the slots whose key reads back as null from calloc's zeros, folds that
   count, ht_length and the keys' letters into a nonnegative int, and
   destroys the table, which frees every key */
typedef unsigned long size_t;

void *malloc(size_t);
void *calloc(size_t, size_t);
void free(void *);

typedef struct ht ht;

typedef struct {
    const char* key;
    void* value;
} ht_entry;

struct ht {
    ht_entry* entries;
    size_t capacity;
    size_t length;
};

ht* ht_create(void) {
    ht* table = malloc(sizeof(ht));
    if (table == 0) {
        return 0;
    }
    table->length = 0;
    table->capacity = 16;

    table->entries = calloc(table->capacity, sizeof(ht_entry));
    if (table->entries == 0) {
        free(table);
        return 0;
    }
    return table;
}

void ht_destroy(ht* table) {
    for (size_t i = 0; i < table->capacity; i++) {
        free((void*)table->entries[i].key);
    }

    free(table->entries);
    free(table);
}

size_t ht_length(ht* table) {
    return table->length;
}

/* the copy strdup makes */
static char *dup(const char *s) {
    size_t n = 0;
    size_t i;
    char *d;
    while (s[n]) n++;
    d = malloc(n + 1);
    if (d == 0) return 0;
    for (i = 0; i <= n; i++) d[i] = s[i];
    return d;
}

int ht_table(int a, int b) {
    unsigned ua = (unsigned)a;
    unsigned ub = (unsigned)b;
    unsigned cnt = ub % 9u;
    unsigned slot = ub & 15u;
    unsigned step = ((ub >> 4) & 15u) | 1u;
    unsigned h = 2166136261u;
    unsigned nulls = 0;
    char buf[8];
    unsigned j, k;
    ht* table = ht_create();
    if (table == 0) return -1;
    for (j = 0; j < cnt; j++) {
        unsigned x = ua ^ (ub >> j) ^ (j * 0x9e3779b9u);
        unsigned len = 1 + (x >> 27) % 6u;
        for (k = 0; k < len; k++) buf[k] = (char)('a' + (x >> (k * 4)) % 26u);
        buf[len] = 0;
        table->entries[slot].key = dup(buf);
        table->length++;
        slot = (slot + step) & 15u;
    }
    for (j = 0; j < table->capacity; j++) {
        const char *s = table->entries[j].key;
        if (s == 0) {
            nulls++;
        } else {
            for (k = 0; s[k]; k++) h = (h ^ (unsigned char)s[k]) * 16777619u;
            h = (h ^ j) * 16777619u;
        }
    }
    h = h * 31u + (unsigned)ht_length(table);
    h = h * 31u + nulls;
    ht_destroy(table);
    return (int)(h >> 1);
}

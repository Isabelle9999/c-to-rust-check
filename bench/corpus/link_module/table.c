#include "table.h"

/* the slots this unit's probes visited */
static int probes = 0;

static int hash(int key) {
    unsigned h = (unsigned)key * 2654435761u;
    return (int)(h >> 28);
}

void table_init(struct table *t) {
    for (int i = 0; i < TABLE_SIZE; i++) {
        t->keys[i] = 0;
        t->vals[i] = 0;
        t->used[i] = 0;
    }
    t->count = 0;
}

int table_put(struct table *t, int key, int val) {
    int i = hash(key);
    for (int n = 0; n < TABLE_SIZE; n++) {
        probes++;
        if (!t->used[i]) {
            t->used[i] = 1;
            t->keys[i] = key;
            t->vals[i] = val;
            t->count++;
            return 1;
        }
        if (t->keys[i] == key) {
            t->vals[i] = val;
            return 0;
        }
        i = (i + 1) % TABLE_SIZE;
    }
    return -1;
}

int table_get(const struct table *t, int key, int *out) {
    int i = hash(key);
    for (int n = 0; n < TABLE_SIZE && t->used[i]; n++) {
        probes++;
        if (t->keys[i] == key) {
            *out = t->vals[i];
            return 1;
        }
        i = (i + 1) % TABLE_SIZE;
    }
    return 0;
}

int table_probes(void) {
    return probes;
}

int table_version(void) {
    return 3;
}

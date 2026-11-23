#ifndef TABLE_H
#define TABLE_H

#define TABLE_SIZE 16

struct table {
    int keys[TABLE_SIZE];
    int vals[TABLE_SIZE];
    int used[TABLE_SIZE];
    int count;
};

void table_init(struct table *t);
int table_put(struct table *t, int key, int val);
int table_get(const struct table *t, int key, int *out);
int table_probes(void);
int table_version();

#endif

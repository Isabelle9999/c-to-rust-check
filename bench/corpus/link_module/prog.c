/* surface | link_module | int link_module(int a, int b) */
/* hand-written: an open-addressing table kept as a module in its own unit
   behind a shared header, its slots probed linearly from a hash of the
   key; this unit derives keys from the inputs with a hash of its own under
   the same internal name, fills the table past its size on some inputs,
   looks keys up, and counts its lookups in an internal object whose name
   the table's unit uses too; the module's version comes through a
   declaration without a prototype */
#include "table.h"

/* the lookups this unit made */
static int probes = 0;

static int hash(int x) {
    return x * x % 37;
}

int link_module(int a, int b) {
    struct table t;
    table_init(&t);
    int n = b % 24;
    int full = 0;
    int fresh = 0;
    for (int i = 0; i < n; i++) {
        int r = table_put(&t, hash(a + i), a * 10 + i);
        if (r < 0) {
            full++;
        } else {
            fresh += r;
        }
    }
    int found = 0;
    int sum = 0;
    for (int i = 0; i < 8; i++) {
        int v;
        probes++;
        if (table_get(&t, hash(a + i * 3), &v)) {
            found++;
            sum += v;
        }
    }
    int s = t.count;
    s = s * 31 + fresh;
    s = s * 31 + full;
    s = s * 31 + found;
    s = s * 31 + probes;
    s = s % 100003 * 1000 + table_probes();
    return (s % 1000003 + sum) * 10 + table_version();
}

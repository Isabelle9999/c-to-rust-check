/* surface | init_order | int init_order(int a, int b) */
/* hand-written: initializer lists as code writes them, items out of
   order: a table filled by designators, options named in another order
   than their fields, ids drawn from a counter as the fields are set, a list
   that reads a variable an earlier item changes, and a compound literal
   with an id at its end */
enum kind { K_NONE, K_ADD, K_SUB, K_MUL, K_COUNT };

struct opts {
    int width;
    int depth;
    int flags;
};

struct node {
    int id;
    int parent;
    int kind;
};

static int ids;

static int next_id(void) {
    ids = ids * 7 + 1;
    return ids;
}

int init_order(int a, int b) {
    int x = a % 1000;
    int y = b % 1000;
    ids = 0;
    int cost[K_COUNT] = {[K_MUL] = x * 3, [K_ADD] = x + 1, [K_SUB] = y - 1};
    struct opts o = {.flags = x & 3, .width = 8, .depth = y & 7};
    struct node n = {.parent = next_id(), .id = next_id(), .kind = K_ADD};
    struct node m = {.parent = next_id(), next_id(), .id = next_id()};
    int seq[3] = {ids, next_id(), ids};
    int *t = (int[4]){[3] = next_id(), [0] = cost[(unsigned)x % K_COUNT], [1] = o.depth};
    return cost[K_ADD] + cost[K_SUB] * 3 + cost[K_MUL] + o.width + o.depth * 10 + o.flags * 100 +
           n.id * 7 + n.parent + m.id * 11 + m.parent + seq[0] + seq[1] * 2 + seq[2] * 4 +
           t[0] + t[1] + t[2] * 5 + t[3];
}

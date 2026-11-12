/* surface | heap_list | int heap_list(int n) */
/* hand-written: a singly linked list whose nodes come from malloc one at a
   time, kept sorted by inserting through a pointer to the link to change,
   walked into counters that calloc left at zero, one per key modulo 8,
   then freed in order, each node's link read before the node goes, so
   nothing is left allocated */
void *malloc(unsigned long);
void *calloc(unsigned long, unsigned long);
void free(void *);

struct node {
    int key;
    struct node *next;
};

static int insert(struct node **head, struct node *x) {
    struct node **link = head;
    while (*link && (*link)->key < x->key) {
        link = &(*link)->next;
    }
    x->next = *link;
    *link = x;
    return x->key;
}

int heap_list(int n) {
    struct node *head = 0;
    int cnt = 4 + (n & 3);
    /* the counters start at zero because calloc zeroed them */
    int *hist = calloc(8, sizeof(int));
    int s = 0;
    int pos = 1;
    for (int i = 0; i < cnt; i++) {
        struct node *x = malloc(sizeof(struct node));
        x->key = (n * (i + 3)) % 17 - i;
        s += insert(&head, x);
    }
    for (struct node *p = head; p; p = p->next) {
        hist[(unsigned)p->key % 8] += pos;
        pos++;
    }
    for (int k = 0; k < 8; k++) s += hist[k] * (k + 1);
    int c = 0;
    struct node *p = head;
    while (p) {
        struct node *nx = p->next;
        c++;
        free(p);
        p = nx;
    }
    free(hist);
    return s * 10 + c;
}

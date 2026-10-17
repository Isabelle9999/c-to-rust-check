/* surface | linked_nodes | int linked_nodes(int n) */
/* hand-written: a singly linked list of nodes in a local array, kept
   sorted by inserting through a pointer to the link to change, walked,
   and cut after its second-to-last node */
struct node {
    int key;
    struct node *next;
};

int insert(struct node **head, struct node *x) {
    struct node **link = head;
    while (*link && (*link)->key < x->key) {
        link = &(*link)->next;
    }
    x->next = *link;
    *link = x;
    return x->key;
}

int linked_nodes(int n) {
    struct node pool[6];
    struct node *head = 0;
    for (int i = 0; i < 6; i++) {
        pool[i].key = (n * (i + 3)) % 17 - i;
        pool[i].next = 0;
        insert(&head, &pool[i]);
    }
    int s = 0;
    int pos = 1;
    for (struct node *p = head; p; p = p->next) {
        s += p->key * pos;
        pos++;
    }
    struct node **link = &head;
    while ((*link)->next) {
        link = &(*link)->next;
    }
    *link = 0;
    int c = 0;
    for (struct node *p = head; p; p = p->next) {
        c++;
    }
    return s * 10 + c;
}

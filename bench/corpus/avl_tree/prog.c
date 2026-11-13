/* surface | avl_tree | int avl_tree(int a, int b) */
/* hand-written: a height-balanced binary search tree as textbooks give it,
   its nodes from malloc: recursive insert that rotates on the way up and
   ignores a key already present, minimum, recursive erase that gives a
   two-child node its right subtree's minimum and rebalances, an in-order
   walk folding the keys into a checksum, and a post-order free, so nothing
   is left allocated */
void *malloc(unsigned long);
void free(void *);

struct node {
    int key;
    int height;
    struct node *left, *right;
};

static int height(struct node *n) {
    return n ? n->height : 0;
}

static void update(struct node *n) {
    int l = height(n->left);
    int r = height(n->right);
    n->height = 1 + (l > r ? l : r);
}

static int balance(struct node *n) {
    if (!n)
        return 0;
    int l = height(n->left);
    int r = height(n->right);
    return l - r;
}

static struct node *rotate_right(struct node *y) {
    struct node *x = y->left;
    struct node *t = x->right;
    x->right = y;
    y->left = t;
    update(y);
    update(x);
    return x;
}

static struct node *rotate_left(struct node *x) {
    struct node *y = x->right;
    struct node *t = y->left;
    y->left = x;
    x->right = t;
    update(x);
    update(y);
    return y;
}

static struct node *insert(struct node *n, int key, int *count) {
    if (!n) {
        struct node *x = malloc(sizeof(struct node));
        x->key = key;
        x->height = 1;
        x->left = 0;
        x->right = 0;
        (*count)++;
        return x;
    }
    if (key < n->key)
        n->left = insert(n->left, key, count);
    else if (key > n->key)
        n->right = insert(n->right, key, count);
    else
        return n;
    update(n);
    int bf = balance(n);
    if (bf > 1 && key < n->left->key)
        return rotate_right(n);
    if (bf < -1 && key > n->right->key)
        return rotate_left(n);
    if (bf > 1 && key > n->left->key) {
        n->left = rotate_left(n->left);
        return rotate_right(n);
    }
    if (bf < -1 && key < n->right->key) {
        n->right = rotate_right(n->right);
        return rotate_left(n);
    }
    return n;
}

static struct node *minimum(struct node *n) {
    struct node *c = n;
    while (c->left)
        c = c->left;
    return c;
}

static struct node *erase(struct node *n, int key, int *count) {
    if (!n)
        return n;
    if (key < n->key) {
        n->left = erase(n->left, key, count);
    } else if (key > n->key) {
        n->right = erase(n->right, key, count);
    } else if (!n->left || !n->right) {
        struct node *t = n->left ? n->left : n->right;
        free(n);
        (*count)--;
        return t;
    } else {
        n->key = minimum(n->right)->key;
        n->right = erase(n->right, n->key, count);
    }
    update(n);
    int bf = balance(n);
    if (bf > 1 && balance(n->left) >= 0)
        return rotate_right(n);
    if (bf > 1) {
        n->left = rotate_left(n->left);
        return rotate_right(n);
    }
    if (bf < -1 && balance(n->right) <= 0)
        return rotate_left(n);
    if (bf < -1) {
        n->right = rotate_right(n->right);
        return rotate_left(n);
    }
    return n;
}

static unsigned walk(struct node *n, unsigned h) {
    if (!n)
        return h;
    h = walk(n->left, h);
    h = (h ^ (unsigned)n->key) * 16777619u;
    return walk(n->right, h);
}

static void free_tree(struct node *n) {
    if (!n)
        return;
    free_tree(n->left);
    free_tree(n->right);
    free(n);
}

int avl_tree(int a, int b) {
    unsigned ua = (unsigned)a;
    unsigned ub = (unsigned)b;
    struct node *root = 0;
    int count = 0;
    int keys[31];
    int n = 8 + (int)(ua % 24u);
    unsigned x = ua;
    for (int i = 0; i < n; i++) {
        x = x * 1103515245u + 12345u;
        keys[i] = (int)((x >> 16) % 1000u) - 500;
        /* a duplicate */
        if (i % 8 == 7)
            keys[i] = keys[i / 2];
        root = insert(root, keys[i], &count);
    }
    /* the root, a leaf, a missing key */
    root = erase(root, root->key, &count);
    struct node *l = root;
    while (l && (l->left || l->right))
        l = l->left ? l->left : l->right;
    if (l)
        root = erase(root, l->key, &count);
    root = erase(root, 1000, &count);
    int m = (int)(ub % 7u);
    unsigned y = ub;
    for (int j = 0; j < m; j++) {
        y = y * 1103515245u + 12345u;
        root = erase(root, keys[(y >> 16) % (unsigned)n], &count);
    }
    unsigned h = walk(root, 2166136261u);
    h = h * 31u + (unsigned)height(root);
    h = h * 31u + (unsigned)count;
    free_tree(root);
    return (int)(h >> 1);
}

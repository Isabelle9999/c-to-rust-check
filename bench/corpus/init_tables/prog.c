/* surface | init_tables | int init_tables(int a, int b) */
/* hand-written: initializer lists for arrays, structs and unions, with
   designators, braces left out, arrays sized by their lists, constant
   tables with static storage, and local lists computed on each call */
enum op { ADD, SUB, MUL, AND, NOPS };

struct opinfo {
    int cost;
    int keep;
};

struct pair {
    int lo;
    int hi;
};

struct box {
    struct pair span;
    int vals[3];
    char tag;
};

union word {
    unsigned int u;
    unsigned char b[4];
};

static const int mdays[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
static const struct opinfo ops[NOPS] = {
    [SUB] = {.cost = 2, .keep = 1},
    [ADD] = {1, 1},
    [MUL] = {.cost = 5},
};
static const int grid[3][4] = {{1, 2, 3, 4}, {5, 6, 7, 8}, {9, 10, 11, 12}};
static const int *rows[] = {grid[2], grid[0], &grid[1][1]};
static int seen[8] = {[7] = 1};

int apply(enum op o, int x, int y) {
    int r = x & y;
    switch (o) {
    case ADD:
        r = x + y;
        break;
    case SUB:
        r = x - y;
        break;
    case MUL:
        r = x * y;
        break;
    default:
        break;
    }
    return r;
}

int init_tables(int a, int b) {
    int m = (a % 12 + 12) % 12;
    int x = a % 100;
    int y = b % 100;
    int v[] = {x, y, x + y, [5] = x - y};
    struct box bx = {.span = {.lo = x, .hi = y}, .vals = {v[2], [2] = v[5]}, .tag = 'z'};
    struct pair ps[2][2] = {{{1, 2}, {3, 4}}, [1][1] = {.hi = y}};
    union word w = {.b = {1, 2, 3, 4}};
    int cost = 0;
    int acc = 0;
    int i;
    for (i = 0; i < NOPS; i++) {
        cost += ops[i].cost;
        if (ops[i].keep)
            acc = apply((enum op)i, acc, v[i]);
    }
    seen[m % 8] += 1;
    acc += mdays[m] + (int)(sizeof v / sizeof v[0]) + (int)(sizeof mdays / sizeof mdays[0]);
    acc += rows[0][m % 4] + rows[2][1] + rows[1][3];
    acc += bx.span.lo - bx.span.hi + bx.vals[0] + bx.vals[1] + bx.vals[2] + bx.tag;
    acc += ps[0][1].lo + ps[1][0].hi + ps[1][1].hi + ps[1][1].lo;
    acc += (int)(w.u % 251u);
    return acc * 10 + cost + seen[7] + seen[m % 8];
}

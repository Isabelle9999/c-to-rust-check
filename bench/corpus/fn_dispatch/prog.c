/* surface | fn_dispatch | int fn_dispatch(int a, int b) */
/* hand-written: the dispatch table an interpreter's opcode loop keeps, a
   file-scope const array of pointers to small operations defined above
   it, indexed by an opcode reduced into the table's length, called
   through over a few passes, each pass's result choosing the next
   pass's first opcode */
typedef int (*binop)(int, int);

static int op_add(int x, int y) {
    return (x + y) % 10007;
}

static int op_sub(int x, int y) {
    return (x - y) % 10007;
}

static int op_mul(int x, int y) {
    return (x * y) % 10007;
}

static int op_max(int x, int y) {
    return x > y ? x : y;
}

static int op_half(int x, int y) {
    return (x / 2 + y) % 10007;
}

static int (*const ops[])(int, int) = {op_add, op_sub, op_mul, op_max, op_half};

int fn_dispatch(int a, int b) {
    unsigned n = sizeof ops / sizeof ops[0];
    unsigned op = (unsigned)a % n;
    int acc = b % 1000;
    int s = 0;
    for (int pass = 0; pass < 3; pass++) {
        for (unsigned i = 0; i < 4; i++) {
            binop f = ops[(op + i * (unsigned)(pass + 1)) % n];
            acc = f(acc, (int)i + pass + 2);
            s = (s * 31 + acc) % 1000003;
        }
        op = (op + (unsigned)(acc % 4 + 4)) % n;
    }
    return s * 8 + (int)op;
}

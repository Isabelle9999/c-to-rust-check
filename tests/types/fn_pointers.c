typedef int (*binop_t)(int, int);

struct ops { int (*unary)(int); binop_t binary; };

int f_fp_param(int (*p)(int, int)) { return p == 0; }
int f_constfp_param(int (*const p)(int)) { return p != 0; }
int f_fppp_param(int (**pp)(int, int)) { return *pp == 0; }

int (*f_fp_ret(int (*p)(int, int)))(int, int) { return p; }

int f_fp_local(void) {
    int (*p)(int, int) = 0;
    binop_t t = p;
    int (*const c)(int, int) = p;
    int (*tab[3])(int, int) = {0, 0, 0};
    return (p == 0) + (t == p) + (c == t) + (tab[0] == 0) + (tab[2] == tab[1]);
}

int f_fp_cast(void) {
    int (*p)(int, int) = 0;
    int (*q)(const int, int) = (int (*)(const int, int))p;
    int (*r)(int, int) = (int (*)(int, int))q;
    return (q == 0) + (r == p);
}

int f_fp_member(void) {
    struct ops o;
    o.unary = 0;
    o.binary = 0;
    return (o.unary == 0) + (o.binary == 0);
}

int f_fp_truthy(void) {
    int (*p)(int, int) = 0;
    int n = 0;
    if (p) { n = 1; }
    return !p + n + (p ? 1 : 0);
}

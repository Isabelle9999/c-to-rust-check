typedef enum color { RED = 0, GREEN = 1, BLUE = 2 } color_t;

int f_param(int *p) { return *p; }
int f_const_param(const int *p) { return *p; }
int f_constptr_param(int *const p) { *p = 1; return *p; }
int f_deep_param(const unsigned char *const *pp) { return **pp; }
int f_llpp_param(long long **pp) { return **pp; }
int f_enum_param(color_t *p) { return *p; }

int *f_ret(int *p) { return p; }
const int *f_const_ret(const int *p) { return p; }

int f_local(void) {
    int x = 1;
    int *p = &x;
    const int *q = p;
    int *const r = &x;
    *p = 2;
    int y = *p + *q + *r;
    return y;
}

int f_addr_deref(void) {
    int x = 3;
    int *p = &x;
    return *&*p;
}

int f_compare(void) {
    int x = 1;
    int *p = &x;
    int *q = &x;
    return (p == q) + (p != 0) + (!p) + (p && q);
}

int null_deref(int n) {
    int *p = 0;
    if (n) p = &n;
    return *p;
}
int after_scope(int n) {
    int *p = &n;
    {
        int y = n + 1;
        p = &y;
    }
    return *p;
}
int *escape(int n) {
    int y = n;
    int *p = &y;
    return p;
}
int after_return(int n) {
    int *p = escape(n);
    return *p;
}
int const_write(int n) {
    const int c = n;
    int *p = (int *)&c;
    *p = 1;
    return c;
}
int uninit(int n) {
    int x;
    int *p = &x;
    if (n) *p = n;
    return x;
}
int after_switch(int k) {
    int *p = &k;
    switch (k) {
        int h;
    case 1:
        h = 5;
        p = &h;
    }
    return *p;
}
int in_loop(int n) {
    int *p = &n;
    int s = 0;
    for (int i = 0; i < n; i++) {
        int z = i;
        if (i == 0) p = &z;
        s += *p;
    }
    return s;
}

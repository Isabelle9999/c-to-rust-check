typedef struct { struct { int a; } *p; int a; } T;
int f(int k) {
    T t;
    t.p = 0;
    t.a = k;
    return (int)sizeof(*t.p);
}

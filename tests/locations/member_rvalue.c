struct pair { int x; int y; };
struct pair mk(int a) { struct pair s; s.x = a; s.y = a; return s; }
int f(int a) {
    mk(a).x = 5;
    return a;
}

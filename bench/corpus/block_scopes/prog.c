/* surface | block_scopes | int block_scopes(int n) */
/* hand-written: one name declared in sibling and nested blocks, and a
   parameter and a local that hide an enumeration constant; every use
   reads the declaration in scope */
enum Level { BASE = 7 };

int twice(int BASE) {
    return 2 * BASE;
}

int block_scopes(int n) {
    int x = n;
    int s = 0;
    for (int i = 0; i < 3; i++) {
        int x = i * 10;
        s += x;
    }
    for (int i = 0; i < 2; i++)
        s += i;
    {
        int BASE = 100;
        s += BASE;
    }
    if (n > 0) {
        int t = 1;
        s += t;
    } else {
        int t = 2;
        s += t;
    }
    return s + twice(3) + x + BASE;
}

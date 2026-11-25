/* C11 6.7.6.3p14-15, 6.5.2.2p6: a call through a declaration without a
   prototype passes its arguments with the default argument promotions;
   it is defined when they match the definition's parameters in number
   and type, and undefined when it runs and they do not */
int g();

int h() {
    return 7;
}

int p();
int p(int x);

static int acc;

int f(int k) {
    char c = (char)(k + 60);
    /* an int to an int parameter */
    if (k == 0) return g(k + 40);
    /* a char, promoted to int */
    if (k == 1) return g(c);
    /* none to a definition with () */
    if (k == 2) return h() * 10 + h();
    /* a prototype after it: the call is through the prototype */
    if (k == 3) return p(c) + p(k);
    /* a block-scope declaration */
    if (k == 4) { int q(); return q(k, 3); }
    /* a mismatch on a path not taken */
    if (k == 5) return k > 10 ? g(k, 1) : g(k);
    /* undefined: too many arguments, too few, a long and a pointer to
       an int parameter */
    if (k == 6) return g(k, 1);
    if (k == 7) return g();
    if (k == 8) return g(10L);
    if (k == 9) return g(&acc);
    /* an argument dividing by zero traps first */
    if (k == 10) return g(1 / (k - 10), 2);
    return 0;
}

int g(int x) {
    return x * 2 + 1;
}

int p(int x) {
    return x + 100;
}

int q(int a, int b) {
    return a * b;
}

/* surface | str_tables | int str_tables(int a, int b) */
/* hand-written: string literals as read-only arrays, tables of them,
   character arrays initialized from them, escapes and joined pieces, and
   a buffer written character by character */
struct kw {
    const char *name;
    int code;
};

static const struct kw kws[] = {
    {"if", 1}, {"else", 2}, {"while", 3}, {"return", 4}, {"st" "ruct", 5}, {0, 0},
};

static const char digits[] = "0123456789abcdef";
static const char odd[] = "q\"\\?\t\x01\177\377" "9?\?=";
static char buf[24];

static int same(const char *s, const char *t) {
    int i = 0;
    while (s[i] && s[i] == t[i])
        i++;
    return s[i] == t[i];
}

static int lookup(const char *w) {
    int i;
    for (i = 0; kws[i].name; i++)
        if (same(kws[i].name, w))
            return kws[i].code;
    return 0;
}

static int fmt(unsigned int v, unsigned int base) {
    char tmp[16];
    int n = 0;
    int i;
    do {
        tmp[n] = digits[v % base];
        n++;
        v /= base;
    } while (v);
    for (i = 0; i < n; i++)
        buf[i] = tmp[n - 1 - i];
    buf[n] = '\0';
    return n;
}

int str_tables(int a, int b) {
    const char *words[] = {"while", "for", "return", "struct", "else"};
    char pick[8] = "if";
    char grid[3][4] = {"ab", "cde", {'f'}};
    unsigned int u = (unsigned int)a;
    int acc = 0;
    int i;
    int n;
    const char *w = words[u % 5u];
    acc += lookup(w) * 100;
    acc += lookup(pick) * 10 + lookup("for");
    n = fmt(u, 16u);
    acc += n * 1000 + buf[0];
    n = fmt((unsigned int)b, 10u);
    acc += n * 7 + buf[1];
    for (i = 0; i < (int)sizeof odd; i++)
        acc += (unsigned char)odd[i] * (i + 1);
    acc += grid[(u >> 3) % 3u][1] + grid[2][0] + (int)sizeof grid;
    acc += "xyz"[(unsigned int)b % 3u] + (int)sizeof "two" "four";
    return acc;
}

/* surface | parse_int | int parse_int(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. ParseInt is upstream's, parsing up to
   five decimal digits within low and high, with these changes: its boolean
   macros written as int, 1 and 0, and upstream's comment dropped. the
   entry parse_int and its helper put_digits are new: parse_int writes
   strings into a local char array from a (the decimal digits of
   (unsigned)a % 1000000, a leading zero, a non-digit put in, an empty
   string, six digits, up to five digits, up to three digits), parses each
   with low and high bounds from b, and folds each status and value */
static int ParseInt(const char* s, int low, int high, int* result) {
  int value = 0;
  int i;
  for (i = 0; i < 5; ++i) {
    char c = s[i];
    if (c == 0) break;
    if (s[i] < '0' || s[i] > '9') return 0;
    value = (10 * value) + (c - '0');
  }
  if (i == 0) return 0;
  if (i > 1 && s[0] == '0') return 0;
  if (s[i] != 0) return 0;
  if (value < low || value > high) return 0;
  *result = value;
  return 1;
}

static void put_digits(char *s, unsigned v) {
    char t[8];
    int n = 0;
    int i;
    do {
        t[n] = (char)('0' + v % 10u);
        n++;
        v = v / 10u;
    } while (v != 0u);
    for (i = 0; i < n; i++)
        s[i] = t[n - 1 - i];
    s[n] = 0;
}

int parse_int(int a, int b) {
    unsigned ua = (unsigned)a;
    unsigned ub = (unsigned)b;
    char s[8];
    int low = (int)((ub & 0xffffu) % 20000u) - 10000;
    int high = low + (int)((ub >> 16) % 120000u);
    unsigned h = 0;
    int k;
    for (k = 0; k < 7; k++) {
        int v = -1;
        int st;
        if (k == 0) {
            put_digits(s, ua % 1000000u);
        } else if (k == 1) {
            s[0] = '0';
            put_digits(s + 1, (ua >> 7) % 1000u);
            if ((ua & 3u) == 0u)
                s[1] = 0;
        } else if (k == 2) {
            put_digits(s, (ua >> 3) % 100000u);
            s[(ua >> 9) % 3u] = "x /:"[(ua >> 12) & 3u];
        } else if (k == 3) {
            s[0] = 0;
        } else if (k == 4) {
            put_digits(s, 100000u + (ua >> 5) % 900000u);
        } else if (k == 5) {
            put_digits(s, (ua >> 8) % 100000u);
        } else {
            put_digits(s, (ua >> 20) % 1000u);
        }
        st = ParseInt(s, low, high, &v);
        h = h * 31u + (unsigned)st * 7u + (unsigned)v;
    }
    return (int)(h & 0x7fffffffu);
}

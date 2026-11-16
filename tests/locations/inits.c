/* initializer lists: designators, braces left out, arrays sized by their
   lists, a later list for a subobject or another union member starting it
   again, and what is not set zero; items run in the order of their
   subobjects, and one a later item sets again not at all */
struct pt {
  int x;
  int y;
};

struct box {
  struct pt p;
  int v[3];
};

union un {
  struct pt s;
  unsigned char b[4];
};

struct bf {
  unsigned a : 4;
  unsigned b : 4;
  unsigned c : 8;
  int d;
};

enum { K2 = 2 };

static const int tab[] = {4, 5, [5] = 6, 7};
static int *tp[] = {(int *)&tab[1], (int *)tab + 6, 0};
static int nt[] = {sizeof tab / sizeof tab[0]};

static int n;
static int t(int v) {
  n = n * 10 + v;
  return v;
}
static struct pt mk(int v) {
  t(v);
  struct pt r = {v, v};
  return r;
}
static int setx(struct pt *q) {
  q->x = 9;
  return 1;
}

int f(int i) {
  int z = 0;
  if (i == 0) {
    int a[3] = {1, 10 / z, 3};
    return a[0];
  }
  if (i == 1) {
    int a[2] = {z, a[0] + 1};
    return a[1];
  }
  if (i == 2) {
    int a[5] = {[3] = 1, 2, [1] = 7, K2 * 4};
    struct box b = {1, 2, 3, .v[2] = 4};
    int m[][2] = {1, 2, 3};
    return a[0] + a[1] * 2 + a[2] * 3 + a[3] * 4 + a[4] * 5 + b.p.x * 10 + b.p.y * 20 +
           b.v[0] * 30 + b.v[1] * 40 + b.v[2] * 50 + (int)sizeof m + m[2 - 1][1] * 100;
  }
  if (i == 3) {
    struct box b = {.v[2] = 5, .v = {1}};
    int m[2][2] = {[0][1] = 9, [0] = {1}};
    union un u = {.s.y = 3, .b[1] = 9};
    return b.v[0] * 1000 + b.v[2] * 100 + m[0][0] * 10 + m[0][1] + u.b[0] + u.b[1] * 20 + u.s.y;
  }
  if (i == 4) {
    int s = 0;
    int k;
    for (k = 0; k < 3; k++) {
      int a[4] = {k, [2] = k * 2};
      s += a[0] + a[1] + a[2] + a[3];
      a[1] = 50;
      a[3] = 60;
    }
    return s * 100 + nt[0] * 10 + *tp[0] + *tp[1] + (tp[2] == 0);
  }
  if (i == 5) {
    struct pt p = {7, 8};
    struct box b = {.p = p, .p.y = 5};
    return b.p.x * 10 + b.p.y;
  }
  if (i == 6) {
    const int c[2] = {1, 2};
    int *q = (int *)c;
    *q = 3;
  }
  n = 0;
  if (i == 7) {
    int a[2] = {[0] = t(1), [0] = 2};
    return n * 100 + a[0];
  }
  if (i == 8) {
    int a[3] = {[2] = t(3), [0] = t(1), [1] = t(2)};
    return n * 10 + a[2];
  }
  if (i == 9) {
    struct pt v = {t(1), t(2), .x = t(3)};
    return n * 10 + v.x;
  }
  if (i == 10) {
    int x = 0;
    int a[2] = {[1] = x++, [0] = x};
    int b[2] = {x, x++};
    return a[0] * 1000 + a[1] * 100 + b[0] * 10 + b[1] + x * 10000;
  }
  if (i == 11) {
    struct box b = {.p = mk(1), .v[0] = t(3), .p.x = t(7)};
    return n * 10 + b.p.y;
  }
  if (i == 12) {
    struct box b = {.p.x = t(1), .p.y = t(2), .p = mk(3)};
    return n * 100 + b.p.x * 10 + b.p.y;
  }
  if (i == 13) {
    int m[2][2] = {{t(1), t(2)}, [0][1] = t(3), [1] = {t(4)}, [1][0] = t(5)};
    return n;
  }
  if (i == 14) {
    union un u = {.s.x = t(1), .b[0] = 2};
    struct box b = {.p = mk(4), .p = {.x = t(5)}};
    return n * 100 + u.b[0] * 10 + b.p.y;
  }
  if (i == 15) {
    int x = 0;
    int *p = (int[3]){[2] = t(2), [0] = t(1), [1] = t(3), [0] = 4};
    int *q = (int[2]){x, x++};
    int (*m)[2] = (int[2][2]){[1] = {0, t(6)}, [0] = {t(5), x}};
    return n * 1000 + p[0] * 100 + q[0] * 10 + q[1] + x + m[0][1] * 10000000 + m[1][1] * 100000000;
  }
  if (i == 16) {
    int a[2] = {[0] = 10 / z, [0] = 3, 4};
    return a[0] * 10 + a[1];
  }
  if (i == 17) {
    struct pt w = {1, 2};
    struct box b = {.p = w, .v[0] = setx(&w)};
    return b.p.x * 100 + b.v[0] * 10 + w.x;
  }
  if (i == 18) {
    struct bf r = {.d = t(4), .b = t(2), .c = t(3), .a = t(1)};
    struct bf q = (struct bf){.b = t(2), .a = t(1)};
    return n * 10 + r.a + q.b;
  }
  return 0;
}

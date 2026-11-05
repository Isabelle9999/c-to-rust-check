/* initializer lists: designators, braces left out, arrays sized by their
   lists, a later list for a subobject or another union member starting it
   again, and what is not set zero */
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

enum { K2 = 2 };

static const int tab[] = {4, 5, [5] = 6, 7};
static int *tp[] = {(int *)&tab[1], (int *)tab + 6, 0};
static int nt[] = {sizeof tab / sizeof tab[0]};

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
  return 0;
}

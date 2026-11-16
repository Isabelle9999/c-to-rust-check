/* C11 6.5.2.2p10: a call's body has no order with the rest of its
   expression, so where it writes what another part reads or writes, the
   result can depend on the order */
int put(int *p, int v) {
  *p = v;
  return 1;
}

int get(int *p) {
  return *p;
}

int id(int v) {
  return v;
}

int pick(int *p, int k) {
  if (k == 3) return put(p, 7);
  return get(p);
}

int row(int (*pa)[2]) {
  int *q = *pa;
  return q == 0;
}

static void setv(int *p, int v) { *p = v; }

int f(int k) {
  int x = k;
  int y = 0;
  int a[2];
  int *q = &x;
  a[0] = 0;
  a[1] = 0;
  if (k == 0) return put(&x, 1) + put(&x, 2);
  if (k == 1) return x + put(&x, 5);
  if (k == 2) return get(&x) + get(&x) + put(&y, 2);
  if (k == 3 || k == 4) return get(&x) + pick(&x, k);
  if (k == 5) { x = 0; a[x] = put(q, 1); return a[0] * 10 + a[1]; }
  if (k == 6 || k == 7) return x + (k == 6 && put(&x, 9));
  if (k == 8) return id(get(&x)) + id(put(&x, 4));
  if (k == 9) { int s = 0; int i; for (i = 0; i < 2; i++) s = s + a[i] + (i == 0 && put(&a[1], 5)); return s; }
  if (k == 10) { int m[2][2]; m[0][0] = 0; m[0][1] = 0; return row(&m[0]) + (m[0][1] = 2); }
  if (k == 12) return x + (setv(&x, 3), 0);
  return 0;
}

struct { unsigned a : 4; unsigned b : 4; } bg;

int seta(void) { bg.a = 9; return 1; }

int bf(int k) {
  bg.a = 1;
  if (k) return bg.b + seta();
  return bg.a + seta();
}

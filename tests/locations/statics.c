/* objects with static storage: zero before the run, initialized by
   constants, alive for the whole run, one per name in every function */
struct pt {
  int x;
  int y;
};

int *zp;
const int k = 7;
int a[3];
int *p = &a[1];
struct pt s;
int *sy = &s.y;
int g = 10;

int *keep(void) {
  static int n = 41;
  n = n + 1;
  return &n;
}

int count(void) {
  static int c;
  c = c + 1;
  return c;
}

int getg(void) {
  return g;
}

int f(int i) {
  if (i == 0)
    return *zp;
  if (i == 1) {
    int *q = (int *)&k;
    *q = 1;
  }
  if (i == 2) {
    int *r = keep();
    int v = *r;
    int *r2 = keep();
    return v + *r2 + (r == r2);
  }
  if (i == 3) {
    count();
    return count();
  }
  if (i == 4) {
    *p = 5;
    *sy = 6;
    return a[0] + a[1] + a[2] + s.x + s.y;
  }
  if (i == 5) {
    int g = 1;
    {
      extern int g;
      g = g + 1;
    }
    return g * 100 + getg();
  }
  return 0;
}

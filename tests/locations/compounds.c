/* compound literals: unnamed objects of their block, or with static
   storage outside a function, set by their lists; lvalues */
struct pt {
  int x, y;
};

static int *g = (int[]){10, 20, 30};
static const struct pt *origin = &(const struct pt){1, 2};

static int sum(const int *a, int n) {
  int s = 0;
  for (int i = 0; i < n; i++) s += a[i];
  return s;
}

int f(int i) {
  if (i == 0) {
    int *p;
    { p = (int[]){7}; }
    return *p;
  }
  if (i == 1) {
    int *p = (int *)(const int[]){1, 2};
    p[1] = 5;
    return p[0];
  }
  if (i == 2) {
    int *p = i ? (int[]){1, 2, 3} : (int[]){4, 5, 6};
    int *q = 0;
    int ok = i > 1 && (q = (int[]){i, 9}) != 0;
    int **pp = (int *[]){(int[]){4, 5}, p};
    return p[2] * 1000 + ok * 100 + q[1] * 10 + pp[0][1] + pp[1][0] + (int[]){8}[0];
  }
  if (i == 3) {
    struct pt *s = &(struct pt){.y = i};
    s->x += 4;
    int n = 0;
    int k = (int)sizeof (int[]){n++, n++} + n;
    char *w = (char[]){"ab"};
    w[0] = 'A';
    return s->x * 1000 + s->y * 100 + k * 10 + ++(int){3} + w[0] + sum((int[]){i, i}, 2) +
           (struct pt){5, 6}.y;
  }
  if (i == 4) {
    int t = 0;
    for (int j = 0; j < 3; j++) {
      int *c = (int[]){j, j};
      c[1] += t;
      t = c[1];
    }
    return t * 1000 + g[2] + origin->y + sum(g, 3);
  }
  if (i == 5) {
    int r = 0;
    int *q;
    switch (i) {
    case 5:
      q = i > 4 ? (int[]){1, 2} : (int[]){3, 4};
      r = q[1];
      break;
    }
    return r;
  }
  if (i == 6) {
    struct pt *o = (struct pt *)origin;
    o->x = 3;
    return o->x;
  }
  if (i == 7) {
    int *prev = 0, *q;
    int k = 0, r = 0;
    while (k < 3 && (q = &(int){k}) != 0) {
      if (prev) r += (prev == q) * 10 + *prev;
      prev = q;
      k++;
    }
    int n = 0;
    while (*(const int[]){n} < 3) n++;
    return r + n * 100;
  }
  if (i == 8) {
    const int *p = 0;
    switch (i) {
    case 8:
      p = (const int[]){5, 6};
      i = p[1] * 10 + *&(const int){4};
      break;
    }
    return i;
  }
  if (i == 9) {
    int *p;
    if ((p = &(int){i}) != 0)
      i = 1;
    return *p + i;
  }
  if (i == 10) {
    switch (i) {
    case 10:
      *(int *)(const int[]){1} = 2;
      break;
    }
    return 0;
  }
  if (i == 11) {
    (int[2]){1, 2}[i] = 0;
    return 0;
  }
  return 0;
}

/* a loop's test runs before or after each pass of its body: what it
   reports on a later pass is at the loop's line, not the body's */
int dec(int *p) {
  *p = *p - 1;
  return *p;
}

int put(int *p, int v) {
  *p = v;
  return 1;
}

int f(int k) {
  int x = 2;
  int y = 0;
  int d = 0;
  if (k == 0) {
    while (10 / dec(&x))
      d = d + 1;
  }
  if (k == 1) {
    do
      d = d + 1;
    while (10 / dec(&x));
  }
  if (k == 2) {
    do
      d = d + 1;
    while (10 / (x = x - 1));
  }
  if (k == 3) {
    for (; 10 / dec(&x);)
      d = d + 1;
  }
  if (k == 4) {
    while ((y = 10 / x) > 0)
      x = x - 1;
  }
  if (k == 5) {
    while (d + put(&d, d + 1) < 3)
      y = y + 1;
  }
  if (k == 6) {
    do
      y = y + 1;
    while (d + put(&d, d + 1) < 3);
  }
  if (k == 7) {
    do {
      x = x - 1;
      d = d + 1;
    } while (10 / x);
  }
  return d + y;
}

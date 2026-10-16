int f(int k) {
  int x = 0;
  int *p = &x;
  int r = (p * 2, k);
  return r;
}

/* C11 6.5.17p2: a comma's left operand is evaluated as a void expression,
   so it traps where the same expression statement would */
int f(int k) {
  int a[2];
  a[0] = 0;
  a[1] = 2;
  if (k == 3) return (a[a[0]++], 7);
  if (k == 4) return (a[1] = 1) + (a[1], 3);
  int r = (10 / k, a[k], 5);
  return r;
}

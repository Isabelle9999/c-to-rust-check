/* surface | call_into_array | int call_into_array(int a[], int len) */
/* hand-written: each call's result is stored straight into an array
   element, a[i] = f(...); core form stores a call result only into a
   variable, so the elaborator routes it through a temporary */
int scale3(int x) {
    return 3 * x - 1;
}

int call_into_array(int a[], int len) {
    int s;
    int i;
    s = 0;
    for (i = 0; i < len; i++) {
        a[i] = scale3(a[i]);
        s += (i + 1) * a[i];
    }
    return s;
}

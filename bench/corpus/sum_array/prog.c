/* core | sum_array | int sum_array(int a[], int len) */
int sum_array(int a[], int len) {
    int s;
    int i;
    s = 0;
    i = 0;
    while (i < len) {
        s = s + a[i];
        i = i + 1;
    }
    return s;
}

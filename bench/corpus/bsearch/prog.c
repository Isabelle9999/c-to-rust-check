/* surface | bsearch | int bsearch(int a[], int len, int key) */
int bsearch(int a[], int len, int key) {
    int lo;
    int hi;
    int mid;
    int found;
    hi = len - 1;
    mid = 0;
    found = 0;
    for (lo = 0; lo <= hi && !found; ) {
        mid = lo + (hi - lo) / 2;
        if (a[mid] == key) {
            found = 1;
        } else if (a[mid] < key) {
            lo = mid + 1;
        } else {
            hi = mid - 1;
        }
    }
    return found ? mid : -1;
}

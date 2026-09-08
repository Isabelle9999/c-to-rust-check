/* surface | weekday | int weekday(int d) */
int weekday(int d) {
    int r;
    switch (d) {
        case 0: r = 0; break;
        case 1: r = 1; break;
        case 2: r = 1; break;
        case 3: r = 1; break;
        case 4: r = 1; break;
        case 5: r = 1; break;
        case 6: r = 0; break;
        default: r = -1; break;
    }
    return r;
}

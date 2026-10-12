/* surface | switch_forms | int switch_forms(int x) */
/* hand-written: every switch shape the front end accepts (C11 6.8.4.2):
   fall-through, stacked labels, a default placed before other cases, a
   break inside an if or inside a loop, a return from a case, a nested
   switch, a declaration whose case is jumped past, and a switch with no
   default and no match. Each case body adds its own power of two to r,
   so the result names the bodies that ran. */
int switch_forms(int x) {
    int r = 0;
    int i = 0;
    switch (x) {
    case 0:
        r += 1;
        /* fall through */
    case 1:
        r += 2;
        break;
    case 2:
    case 3:
        r += 4;
        if (x == 3) {
            break;
        }
        r += 8;
        /* fall through */
    default:
        r += 16;
        /* fall through */
    case 4:
        r += 32;
        while (i < 3) {
            i += 1;
            if (i == 2) {
                break;
            }
        }
        r += 64 * i;
        break;
    case 5:
        r += 256;
        int t = 7;
        r += t;
        /* fall through */
    case 6:
        t = 9;
        r += 512 + t;
        break;
    case 7:
        return 1000 + r;
    case 8:
        switch (x - 8) {
        case 0:
            r += 1024;
            break;
        }
        r += 2048;
        /* fall through */
    case 9:
        r += 4096;
    }
    switch (x % 4) {
    case 0:
        r += 8192;
        break;
    case 1:
        r += 16384;
        break;
    case 2:
        r += 32768;
    }
    return r;
}

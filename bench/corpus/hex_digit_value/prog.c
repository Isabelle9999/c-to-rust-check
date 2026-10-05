/* core | hex_digit_value | int hex_digit_value(int c) */
/* hand-written: hex-digit-to-value decoding, logically the same table as
   musl's src/internal/intscan.c digit-value table, rewritten as range
   comparisons since this fragment allows no static array literals (and no
   globals) to hold a lookup table. */
int hex_digit_value(int c) {
    unsigned char uc;
    int v;
    uc = (unsigned char)c;
    if (uc >= '0' && uc <= '9') {
        v = uc - '0';
    } else if (uc >= 'a' && uc <= 'f') {
        v = uc - 'a' + 10;
    } else if (uc >= 'A' && uc <= 'F') {
        v = uc - 'A' + 10;
    } else {
        v = -1;
    }
    return v;
}

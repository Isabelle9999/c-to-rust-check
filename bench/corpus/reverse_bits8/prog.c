/* core | reverse_bits8 | int reverse_bits8(int x) */
/* adapted; see THIRD_PARTY_NOTICES. reverses bits by shifting one
   bit at a time; narrowed from a variable-width version to a fixed
   8-iteration loop over a single byte extracted via cast.
   */
int reverse_bits8(int x) {
    unsigned char v;
    unsigned char r;
    int i;
    v = (unsigned char)x;
    r = 0;
    i = 0;
    while (i < 8) {
        r = (unsigned char)(r << 1);
        if ((v & 1) != 0) {
            r = (unsigned char)(r | 1);
        }
        v = (unsigned char)(v >> 1);
        i = i + 1;
    }
    return (int)r;
}

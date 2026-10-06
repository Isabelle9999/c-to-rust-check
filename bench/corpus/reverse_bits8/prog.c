/* core | reverse_bits8 | int reverse_bits8(int x) */
/* adapted from Bit Twiddling Hacks (Sean Eron Anderson, Stanford, public
   domain), "Reverse bits the obvious way": narrowed from the page's
   variable-width version to a fixed 8-iteration loop over a single byte
   extracted via cast. */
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

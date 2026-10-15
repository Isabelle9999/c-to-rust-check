/* core | enum_underlying | int enum_underlying(int d) */
/* hand-written: an enum with no negative enumerator has type unsigned int,
   one with a negative enumerator has type int (gcc and clang on x86-64;
   C11 6.7.2.2p4); its constants are int either way (p3). */
int enum_underlying(int d) {
    enum Level { LOW, MID, HIGH } e;
    enum Delta { DOWN = -1, SAME, UP } s;
    e = (enum Level)d;
    s = (enum Delta)d;
    return (e - 1 > 0) + 2 * (s < SAME) + 4 * (int)(e % 7);
}

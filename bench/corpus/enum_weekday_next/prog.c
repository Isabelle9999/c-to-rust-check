/* core | enum_weekday_next | int enum_weekday_next(int d) */
/* hand-written: exercises the enum CType end to end (cast to and from an
   enum type, enum-typed locals, a local tag definition). the elaborator's
   enum pre-pass resolves enum types to their integer type (unsigned int
   here) and constants to int before coreNF is checked. */
int enum_weekday_next(int d) {
    enum Weekday { MON = 0, TUE = 1, WED = 2, THU = 3, FRI = 4, SAT = 5, SUN = 6 } w;
    enum Weekday nxt;
    w = (enum Weekday)d;
    if (w == SUN) {
        nxt = MON;
    } else {
        nxt = (enum Weekday)(w + 1);
    }
    return (int)nxt;
}

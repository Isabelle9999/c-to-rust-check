/* core | const_scale | int const_scale(int x) */
/* hand-written: a const-qualified local read in arithmetic, exercising the
   CType const-qualifier bit through validate/typeOf's AssignToConst path
   (here only ever read, never assigned). domain bounded so x*3 stays within
   int range. */
int const_scale(int x) {
    const int factor = 3;
    int r;
    r = x * factor;
    return r;
}

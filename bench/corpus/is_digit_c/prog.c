/* core | is_digit_c | int is_digit_c(int c) */
/* adapted from musl libc src/ctype/isdigit.c (MIT License, kraj/musl mirror
   commit 9b2d8a1646391d5217f9a358555aebcaab5b8aaf): `return (unsigned)c-'0'
   < 10;` narrowed to operate on a single byte via (unsigned char) rather
   than the raw int musl's isdigit accepts (which must also tolerate EOF). */
int is_digit_c(int c) {
    unsigned char uc;
    uc = (unsigned char)c;
    return (unsigned)(uc - '0') < 10;
}

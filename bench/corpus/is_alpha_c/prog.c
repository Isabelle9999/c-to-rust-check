/* core | is_alpha_c | int is_alpha_c(int c) */
/* adapted from musl libc src/ctype/isalpha.c (MIT License, kraj/musl mirror
   commit 9b2d8a1646391d5217f9a358555aebcaab5b8aaf): `return ((unsigned)c|32)
   -'a' < 26;` narrowed to operate on a single byte via (unsigned char)
   rather than the raw int musl's isalpha accepts. */
int is_alpha_c(int c) {
    unsigned char uc;
    uc = (unsigned char)c;
    return (unsigned)(uc | 32) - 'a' < 26;
}

/* core | is_alpha_c | int is_alpha_c(int c) */
/* adapted; see THIRD_PARTY_NOTICES. originally `((unsigned)c|32)
   -'a' < 26`, narrowed to operate on a single byte via
   (unsigned char) rather than the raw int the original accepts
   (which must also tolerate EOF). */
int is_alpha_c(int c) {
    unsigned char uc;
    uc = (unsigned char)c;
    return (unsigned)(uc | 32) - 'a' < 26;
}

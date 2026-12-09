/* part of this repository, under its MIT license */
#include <ctype.h>
#include "lib.h"

/* the "C" locale's classes (7.4.1), by comparisons on the int, each
   result the bit glibc's table gives for it; any other value, EOF
   included, in no class */

int isalnum(int __lib_c) {
    __lib_ctype(__lib_c);
    return (__lib_c >= '0' && __lib_c <= '9') || (__lib_c >= 'A' && __lib_c <= 'Z') ||
                   (__lib_c >= 'a' && __lib_c <= 'z')
               ? 8
               : 0;
}

int isalpha(int __lib_c) {
    __lib_ctype(__lib_c);
    return (__lib_c >= 'A' && __lib_c <= 'Z') || (__lib_c >= 'a' && __lib_c <= 'z') ? 1024 : 0;
}

int isblank(int __lib_c) {
    __lib_ctype(__lib_c);
    return __lib_c == ' ' || __lib_c == '\t' ? 1 : 0;
}

int iscntrl(int __lib_c) {
    __lib_ctype(__lib_c);
    return (__lib_c >= 0 && __lib_c < ' ') || __lib_c == 127 ? 2 : 0;
}

int isdigit(int __lib_c) {
    __lib_ctype(__lib_c);
    return __lib_c >= '0' && __lib_c <= '9' ? 2048 : 0;
}

int isgraph(int __lib_c) {
    __lib_ctype(__lib_c);
    return __lib_c > ' ' && __lib_c < 127 ? 32768 : 0;
}

int islower(int __lib_c) {
    __lib_ctype(__lib_c);
    return __lib_c >= 'a' && __lib_c <= 'z' ? 512 : 0;
}

int isprint(int __lib_c) {
    __lib_ctype(__lib_c);
    return __lib_c >= ' ' && __lib_c < 127 ? 16384 : 0;
}

/* graphic, neither letter nor digit */
int ispunct(int __lib_c) {
    __lib_ctype(__lib_c);
    return (__lib_c > ' ' && __lib_c < '0') || (__lib_c > '9' && __lib_c < 'A') ||
                   (__lib_c > 'Z' && __lib_c < 'a') || (__lib_c > 'z' && __lib_c < 127)
               ? 4
               : 0;
}

/* space, \t, \n, \v, \f, \r */
int isspace(int __lib_c) {
    __lib_ctype(__lib_c);
    return __lib_c == ' ' || (__lib_c >= '\t' && __lib_c <= '\r') ? 8192 : 0;
}

int isupper(int __lib_c) {
    __lib_ctype(__lib_c);
    return __lib_c >= 'A' && __lib_c <= 'Z' ? 256 : 0;
}

int isxdigit(int __lib_c) {
    __lib_ctype(__lib_c);
    return (__lib_c >= '0' && __lib_c <= '9') || (__lib_c >= 'A' && __lib_c <= 'F') ||
                   (__lib_c >= 'a' && __lib_c <= 'f')
               ? 4096
               : 0;
}

/* below eof, glibc's table: the byte's value as an unsigned char */
int tolower(int __lib_c) {
    __lib_ctype(__lib_c);
    if (__lib_c >= -128 && __lib_c < -1)
        return __lib_c + 256;
    return __lib_c >= 'A' && __lib_c <= 'Z' ? __lib_c - 'A' + 'a' : __lib_c;
}

int toupper(int __lib_c) {
    __lib_ctype(__lib_c);
    if (__lib_c >= -128 && __lib_c < -1)
        return __lib_c + 256;
    return __lib_c >= 'a' && __lib_c <= 'z' ? __lib_c - 'a' + 'A' : __lib_c;
}

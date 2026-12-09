/* part of this repository, under its MIT license */
#include <string.h>
#include "lib.h"

/* each byte read as an unsigned char (7.24.1p3), through a pointer
   walked along the array, so a null one is a dereference's trap; a
   comparison the difference of the first differing pair (7.24.4p1) */

void *memchr(const void *__lib_s, int __lib_c, size_t __lib_n) {
    __lib_nonnull(__lib_s);
    const unsigned char *__lib_p = __lib_s;
    unsigned char __lib_ch = (unsigned char)__lib_c;
    while (__lib_n > 0) {
        if (*__lib_p == __lib_ch)
            return (void *)__lib_p;
        __lib_p++;
        __lib_n--;
    }
    return 0;
}

int memcmp(const void *__lib_s1, const void *__lib_s2, size_t __lib_n) {
    __lib_nonnull(__lib_s1);
    __lib_nonnull(__lib_s2);
    const unsigned char *__lib_a = __lib_s1;
    const unsigned char *__lib_b = __lib_s2;
    int __lib_r = 0;
    /* all n read */
    while (__lib_n > 0) {
        if (*__lib_a != *__lib_b && __lib_r == 0)
            __lib_r = *__lib_a - *__lib_b;
        __lib_a++;
        __lib_b++;
        __lib_n--;
    }
    return __lib_r;
}

char *strchr(const char *__lib_s, int __lib_c) {
    __lib_nonnull(__lib_s);
    const unsigned char *__lib_p = (const unsigned char *)__lib_s;
    unsigned char __lib_ch = (unsigned char)__lib_c;
    while (*__lib_p != __lib_ch) {
        if (*__lib_p == 0)
            return 0;
        __lib_p++;
    }
    return (char *)__lib_p;
}

int strcmp(const char *__lib_s1, const char *__lib_s2) {
    __lib_nonnull(__lib_s1);
    __lib_nonnull(__lib_s2);
    const unsigned char *__lib_a = (const unsigned char *)__lib_s1;
    const unsigned char *__lib_b = (const unsigned char *)__lib_s2;
    while (*__lib_a != 0 && *__lib_a == *__lib_b) {
        __lib_a++;
        __lib_b++;
    }
    return *__lib_a - *__lib_b;
}

/* the bytes before the first one in the set */
size_t strcspn(const char *__lib_s1, const char *__lib_s2) {
    __lib_nonnull(__lib_s1);
    __lib_nonnull(__lib_s2);
    const unsigned char *__lib_a = (const unsigned char *)__lib_s1;
    const unsigned char *__lib_p = __lib_a;
    /* the set read to its null */
    const unsigned char *__lib_q = (const unsigned char *)__lib_s2;
    while (*__lib_q != 0)
        __lib_q++;
    while (*__lib_p != 0) {
        __lib_q = (const unsigned char *)__lib_s2;
        while (*__lib_q != 0 && *__lib_q != *__lib_p)
            __lib_q++;
        if (*__lib_q != 0)
            break;
        __lib_p++;
    }
    return (size_t)(__lib_p - __lib_a);
}

size_t strlen(const char *__lib_s) {
    __lib_nonnull(__lib_s);
    const unsigned char *__lib_a = (const unsigned char *)__lib_s;
    const unsigned char *__lib_p = __lib_a;
    while (*__lib_p != 0)
        __lib_p++;
    return (size_t)(__lib_p - __lib_a);
}

int strncmp(const char *__lib_s1, const char *__lib_s2, size_t __lib_n) {
    __lib_nonnull(__lib_s1);
    __lib_nonnull(__lib_s2);
    const unsigned char *__lib_a = (const unsigned char *)__lib_s1;
    const unsigned char *__lib_b = (const unsigned char *)__lib_s2;
    while (__lib_n > 0) {
        if (*__lib_a != *__lib_b)
            return *__lib_a - *__lib_b;
        if (*__lib_a == 0)
            return 0;
        __lib_a++;
        __lib_b++;
        __lib_n--;
    }
    return 0;
}

/* the last match, the null's too */
char *strrchr(const char *__lib_s, int __lib_c) {
    __lib_nonnull(__lib_s);
    const unsigned char *__lib_p = (const unsigned char *)__lib_s;
    const unsigned char *__lib_r = 0;
    unsigned char __lib_ch = (unsigned char)__lib_c;
    while (*__lib_p != 0) {
        if (*__lib_p == __lib_ch)
            __lib_r = __lib_p;
        __lib_p++;
    }
    if (__lib_ch == 0)
        __lib_r = __lib_p;
    return (char *)__lib_r;
}

/* the bytes before the first one not in the set */
size_t strspn(const char *__lib_s1, const char *__lib_s2) {
    __lib_nonnull(__lib_s1);
    __lib_nonnull(__lib_s2);
    const unsigned char *__lib_a = (const unsigned char *)__lib_s1;
    const unsigned char *__lib_p = __lib_a;
    /* the set read to its null */
    const unsigned char *__lib_q = (const unsigned char *)__lib_s2;
    while (*__lib_q != 0)
        __lib_q++;
    while (*__lib_p != 0) {
        __lib_q = (const unsigned char *)__lib_s2;
        while (*__lib_q != 0 && *__lib_q != *__lib_p)
            __lib_q++;
        if (*__lib_q == 0)
            break;
        __lib_p++;
    }
    return (size_t)(__lib_p - __lib_a);
}

/* the first start the needle matches from, an empty one the first */
char *strstr(const char *__lib_s1, const char *__lib_s2) {
    __lib_nonnull(__lib_s1);
    __lib_nonnull(__lib_s2);
    const unsigned char *__lib_a = (const unsigned char *)__lib_s1;
    const unsigned char *__lib_p;
    /* the needle read to its null */
    const unsigned char *__lib_q = (const unsigned char *)__lib_s2;
    while (*__lib_q != 0)
        __lib_q++;
    while (1) {
        __lib_p = __lib_a;
        __lib_q = (const unsigned char *)__lib_s2;
        while (*__lib_q != 0 && *__lib_p == *__lib_q) {
            __lib_p++;
            __lib_q++;
        }
        if (*__lib_q == 0)
            return (char *)__lib_a;
        if (*__lib_a == 0)
            return 0;
        __lib_a++;
    }
}

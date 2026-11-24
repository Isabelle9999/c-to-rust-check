/* part of this repository, under its MIT license */
#ifndef __lib_h
#define __lib_h

/* the library's check of a pointer argument (7.1.4p1) */
void __lib_nonnull(const void *);

/* the library's check of a character argument (7.4p1) */
void __lib_ctype(int);

#endif

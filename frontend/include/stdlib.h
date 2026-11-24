/* part of this repository, under its MIT license */
#ifndef __stdlib_h
#define __stdlib_h

#ifndef __size_t_defined
#define __size_t_defined
typedef unsigned long size_t;
#endif

#ifndef NULL
#define NULL ((void *)0)
#endif

#define EXIT_SUCCESS 0
#define EXIT_FAILURE 1

void *malloc(size_t);
void *calloc(size_t, size_t);
void *realloc(void *, size_t);
void free(void *);
_Noreturn void exit(int status);

#endif

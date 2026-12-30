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

typedef struct __div { int quot; int rem; } div_t;
typedef struct __ldiv { long quot; long rem; } ldiv_t;
typedef struct __lldiv { long long quot; long long rem; } lldiv_t;

void *malloc(size_t);
void *calloc(size_t, size_t);
void *realloc(void *, size_t);
void free(void *);
_Noreturn void exit(int);
_Noreturn void abort(void);
double atof(const char *);
double strtod(const char *, char **);
float strtof(const char *, char **);
int atoi(const char *);
long atol(const char *);
long long atoll(const char *);
long strtol(const char *, char **, int);
long long strtoll(const char *, char **, int);
unsigned long strtoul(const char *, char **, int);
unsigned long long strtoull(const char *, char **, int);
int abs(int);
long labs(long);
long long llabs(long long);
div_t div(int, int);
ldiv_t ldiv(long, long);
lldiv_t lldiv(long long, long long);

#endif

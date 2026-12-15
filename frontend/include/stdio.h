/* part of this repository, under its MIT license */
#ifndef __stdio_h
#define __stdio_h

#ifndef __size_t_defined
#define __size_t_defined
typedef unsigned long size_t;
#endif

#ifndef NULL
#define NULL ((void *)0)
#endif

typedef struct __file FILE;

extern FILE *stdin;
extern FILE *stdout;
extern FILE *stderr;
#define stdin stdin
#define stdout stdout
#define stderr stderr

#define EOF (-1)

int fgetc(FILE *);
char *fgets(char *, int, FILE *);
int fprintf(FILE *, const char *, ...);
int fputc(int, FILE *);
int fputs(const char *, FILE *);
size_t fread(void *, size_t, size_t, FILE *);
int fscanf(FILE *, const char *, ...);
int getc(FILE *);
int getchar(void);
int printf(const char *, ...);
int putc(int, FILE *);
int putchar(int);
int puts(const char *);
int scanf(const char *, ...);
int snprintf(char *, size_t, const char *, ...);
int sprintf(char *, const char *, ...);
int sscanf(const char *, const char *, ...);

#endif

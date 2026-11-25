/* part of this repository, under its MIT license */
#ifndef __stddef_h
#define __stddef_h

#ifndef __size_t_defined
#define __size_t_defined
typedef unsigned long size_t;
#endif

typedef long ptrdiff_t;
typedef int wchar_t;

#ifndef NULL
#define NULL ((void *)0)
#endif

#endif

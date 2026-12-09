/* part of this repository, under its MIT license */
#include <locale.h>
#include <string.h>

/* the locale stays "C": a query, "C", "POSIX" and "" give the one
   read-only "C", "" as the runs set no locale variables; a category
   outside 0 to 6 or any other name a null pointer, nothing changed
   (7.11.1.1p8) */
char *setlocale(int __lib_cat, const char *__lib_loc) {
    if (__lib_cat < 0 || __lib_cat > 6)
        return NULL;
    if (__lib_loc == NULL || strcmp(__lib_loc, "C") == 0 || strcmp(__lib_loc, "POSIX") == 0 ||
        strcmp(__lib_loc, "") == 0)
        return "C";
    return NULL;
}

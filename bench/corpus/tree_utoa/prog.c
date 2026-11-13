/* surface | tree_utoa | int tree_utoa(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. utoa and visited_files_contains are
   upstream's, with struct visited_file_t and visited_file_array_t, with
   these changes: visited_files_contains's `struct stat *needle` written
   `struct visited_file_t *needle`, as only st_dev and st_ino are read;
   size_t, dev_t and ino_t declared here as glibc gives them on x86-64, and
   malloc and free, instead of by the system headers. the entry tree_utoa
   is new: it formats values from a and b with utoa into a local buffer,
   (size_t)a, 0 and 9 among them, and checksums the digits; it builds a
   visited array of 1 to 16 entries from malloc, checks needles from b
   against it, and frees it */
typedef unsigned long size_t;
typedef unsigned long dev_t;
typedef unsigned long ino_t;
void *malloc(unsigned long);
void free(void *);

struct visited_file_t {
    dev_t st_dev;
    ino_t st_ino;
};

struct visited_file_array_t {
    struct visited_file_t *arr;
    size_t n;
    size_t capacity;
};

static inline void utoa(char *str, size_t v) {
    char *p = str;
    do {
        *p++ = '0' + (v % 10);
        v /= 10;
    } while (v > 0);
    size_t len = p - str;
    for (size_t i = 0; i < len / 2; i++) {
        char tmp = str[i];
        str[i] = str[len - i - 1];
        str[len - i - 1] = tmp;
    }
    str[len] = '\0';
}

static int visited_files_contains(struct visited_file_array_t *files,
                                  struct visited_file_t *needle) {
    for (size_t i = 0; i < files->n; ++i) {
        struct visited_file_t *f = &files->arr[i];
        if (f->st_dev == needle->st_dev && f->st_ino == needle->st_ino)
            return 1;
    }
    return 0;
}

int tree_utoa(int a, int b) {
    unsigned ua = (unsigned)a;
    unsigned ub = (unsigned)b;
    char buf[24];
    size_t vals[6];
    unsigned h = 2166136261u;
    vals[0] = (size_t)a;
    vals[1] = 0;
    vals[2] = 9;
    vals[3] = ua & 0xffffu;
    vals[4] = (size_t)ua * (size_t)ub;
    vals[5] = ((size_t)ub << 32) + ua;
    for (int i = 0; i < 6; i++) {
        utoa(buf, vals[i]);
        int k = 0;
        while (buf[k] != '\0') {
            h = (h ^ (unsigned char)buf[k]) * 16777619u;
            k++;
        }
        h = h * 31u + (unsigned)k;
    }
    struct visited_file_array_t files;
    files.n = 1 + (ub & 15u);
    files.capacity = files.n;
    files.arr = malloc(files.n * sizeof(struct visited_file_t));
    for (size_t i = 0; i < files.n; i++) {
        files.arr[i].st_dev = (ua >> (i % 8)) & 3u;
        files.arr[i].st_ino = i * 7u + (ua & 0xffu);
    }
    int found = 0;
    for (int j = 0; j < 8; j++) {
        struct visited_file_t needle;
        size_t e = ((ub >> (4 + j)) & 31u) % files.n;
        needle.st_dev = files.arr[e].st_dev;
        needle.st_ino = files.arr[e].st_ino;
        /* a miss or another entry */
        if (j % 2 == 1)
            needle.st_ino += (ub >> (12 + j)) & 7u;
        found = found * 2 + visited_files_contains(&files, &needle);
    }
    free(files.arr);
    h = h * 31u + (unsigned)found;
    return (int)(h >> 1);
}

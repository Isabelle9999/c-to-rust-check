/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: the buffer core of a line editor, driven by commands in
   its arguments over one line in a block it allocates: s TEXT sets it by
   strcpy, n TEXT N by strncpy of N bytes, a TEXT appends by strcat, A
   TEXT N by strncat; i POS TEXT inserts and d POS N deletes in place by
   memmove over the overlapping tail; y POS N yanks into a block of its
   own by memcpy and P POS pastes it; r DST SRC N copies within the line
   by memcpy, as a hasty editor does, so overlapping ranges are undefined,
   and P before any y passes memcpy the null clip with a size of 0; D
   doubles the line through a fresh copy, c clears it by memset, p prints
   it; a command that does not fit is reported on stderr and skipped,
   giving status 1, and an unknown or short one stops with status 2 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CAP 48

static int bad(const char *prog, const char *cmd, const char *why) {
    fprintf(stderr, "%s: %s: %s\n", prog, cmd, why);
    return 1;
}

int main(int argc, char *argv[]) {
    char *buf, *clip = NULL, *copy;
    size_t len, cliplen = 0, k, pos, n, dst;
    int st = 0, i = 1;
    const char *cmd;
    buf = malloc(CAP);
    if (buf == NULL)
        return 2;
    buf[0] = '\0';
    while (i < argc && st != 2) {
        cmd = argv[i++];
        len = strlen(buf);
        if (strcmp(cmd, "p") == 0) {
            printf("[%s] %zu\n", buf, len);
        } else if (strcmp(cmd, "c") == 0) {
            memset(buf, 0, CAP);
        } else if (strcmp(cmd, "D") == 0) {
            if (2 * len >= CAP) {
                st = bad(argv[0], cmd, "too long");
                continue;
            }
            copy = malloc(len + 1);
            if (copy == NULL) {
                st = 2;
                continue;
            }
            memcpy(copy, buf, len + 1);
            strcat(buf, copy);
            free(copy);
        } else if (strcmp(cmd, "s") == 0 && i < argc) {
            if (strlen(argv[i]) >= CAP)
                st = bad(argv[0], cmd, "too long");
            else
                strcpy(buf, argv[i]);
            i++;
        } else if (strcmp(cmd, "a") == 0 && i < argc) {
            if (len + strlen(argv[i]) >= CAP)
                st = bad(argv[0], cmd, "too long");
            else
                strcat(buf, argv[i]);
            i++;
        } else if (strcmp(cmd, "P") == 0 && i < argc) {
            pos = (size_t)atoi(argv[i++]);
            if (pos > len || len + cliplen >= CAP) {
                st = bad(argv[0], cmd, "out of range");
                continue;
            }
            memmove(buf + pos + cliplen, buf + pos, len - pos + 1);
            memcpy(buf + pos, clip, cliplen);
        } else if (strcmp(cmd, "n") == 0 && i + 1 < argc) {
            n = (size_t)atoi(argv[i + 1]);
            if (n >= CAP)
                st = bad(argv[0], cmd, "too long");
            else {
                strncpy(buf, argv[i], n);
                buf[n] = '\0';
            }
            i += 2;
        } else if (strcmp(cmd, "A") == 0 && i + 1 < argc) {
            n = (size_t)atoi(argv[i + 1]);
            if (len + n >= CAP)
                st = bad(argv[0], cmd, "too long");
            else
                strncat(buf, argv[i], n);
            i += 2;
        } else if (strcmp(cmd, "i") == 0 && i + 1 < argc) {
            pos = (size_t)atoi(argv[i]);
            k = strlen(argv[i + 1]);
            if (pos > len || len + k >= CAP)
                st = bad(argv[0], cmd, "out of range");
            else {
                memmove(buf + pos + k, buf + pos, len - pos + 1);
                memcpy(buf + pos, argv[i + 1], k);
            }
            i += 2;
        } else if ((strcmp(cmd, "d") == 0 || strcmp(cmd, "y") == 0) && i + 1 < argc) {
            pos = (size_t)atoi(argv[i]);
            n = (size_t)atoi(argv[i + 1]);
            i += 2;
            if (pos > len || n > len - pos) {
                st = bad(argv[0], cmd, "out of range");
                continue;
            }
            if (cmd[0] == 'd') {
                memmove(buf + pos, buf + pos + n, len - pos - n + 1);
                continue;
            }
            free(clip);
            clip = malloc(n + 1);
            if (clip == NULL) {
                st = 2;
                continue;
            }
            memcpy(clip, buf + pos, n);
            cliplen = n;
        } else if (strcmp(cmd, "r") == 0 && i + 2 < argc) {
            dst = (size_t)atoi(argv[i]);
            pos = (size_t)atoi(argv[i + 1]);
            n = (size_t)atoi(argv[i + 2]);
            i += 3;
            if (pos > len || n > len - pos || dst > len || n > len - dst) {
                st = bad(argv[0], cmd, "out of range");
                continue;
            }
            memcpy(buf + dst, buf + pos, n);
        } else {
            fprintf(stderr, "%s: %s: unknown or short command\n", argv[0], cmd);
            st = 2;
        }
    }
    printf("[%s]\n", buf);
    free(clip);
    free(buf);
    return st;
}

/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a colour converter in float, driver [-s STEPS] H,S,L...;
   each colour, a hue in degrees, a saturation and a lightness, each read by
   strtof, becomes its red, green and blue through fabsf, fmodf and floorf;
   it prints each part with the part on a scale of STEPS, 255 when not
   given, by truncf, roundf and ceilf, then its square root by sqrtf, and
   last the three parts as a vector of length 1 by fmaf and sqrtf, with the
   error fmaf finds in the square root; every float prints by %.9g and %a; a
   saturation or lightness past 8 is out of range, and one past 1 gives parts
   below 0 or above 1, which are kept; a saturation of 0 is a grey, which has
   no hue; EDOM, errno set to 0 before the call, tells a hue with no
   remainder and a part with no square root; each is a line on stderr, and
   the other colours still print; the status is the first failure's: 1 for a
   bad colour, 3 for EDOM; bad steps or no colour gives a usage line and
   status 2 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <math.h>

#define LIMIT 8

struct rgb {
    float part[3];
};

static int usage(const char *prog, const char *why) {
    fprintf(stderr, "%s: %s\n", prog, why);
    fprintf(stderr, "usage: %s [-s STEPS] H,S,L...\n", prog);
    return 2;
}

/* the float at *s, stop right after it; *s moves past stop */
static int read_num(const char **s, char stop, float *out) {
    char *end;
    *out = strtof(*s, &end);
    if (end == *s || *end != stop || isnan(*out))
        return 0;
    *s = end + 1;
    return 1;
}

static int read_colour(const char *s, float hsl[3]) {
    return read_num(&s, ',', &hsl[0]) && read_num(&s, ',', &hsl[1]) &&
           read_num(&s, '\0', &hsl[2]) && fabsf(hsl[1]) <= LIMIT &&
           fabsf(hsl[2]) <= LIMIT;
}

static void show(const char *name, float v) {
    printf("  %-6s %.9g %a\n", name, v, v);
}

/* 0: no remainder, *out not set */
static int to_rgb(const float hsl[3], struct rgb *out) {
    float hue, chroma, mid, low;
    if (hsl[1] == 0) {
        for (int i = 0; i < 3; i++)
            out->part[i] = hsl[2];
        return 1;
    }
    errno = 0;
    hue = fmodf(hsl[0], 360.0f);
    if (errno == EDOM)
        return 0;
    if (hue < 0)
        hue += 360.0f;
    hue /= 60.0f;
    chroma = (1.0f - fabsf(2.0f * hsl[2] - 1.0f)) * hsl[1];
    mid = chroma * (1.0f - fabsf(fmodf(hue, 2.0f) - 1.0f));
    low = hsl[2] - chroma / 2.0f;
    struct rgb r = {{low, low, low}};
    /* the strongest part, then the next; 6 is a hue rounded up to 360 */
    static const int order[7][2] = {{0, 1}, {1, 0}, {1, 2}, {2, 1},
                                    {2, 0}, {0, 2}, {0, 1}};
    int sector = (int)floorf(hue);
    r.part[order[sector][0]] += chroma;
    r.part[order[sector][1]] += mid;
    *out = r;
    return 1;
}

/* 0: a part had no square root */
static int show_parts(const char *prog, const struct rgb *c, float steps) {
    static const char *const names[3] = {"red", "green", "blue"};
    int ok = 1;
    for (int i = 0; i < 3; i++) {
        float v = c->part[i], root;
        show(names[i], v);
        show("trunc", truncf(v * steps));
        show("round", roundf(v * steps));
        show("ceil", ceilf(v * steps));
        errno = 0;
        root = sqrtf(v);
        if (errno == EDOM) {
            fprintf(stderr, "%s: %s %.9g: no square root\n", prog, names[i], v);
            ok = 0;
        } else {
            show("root", root);
        }
    }
    return ok;
}

static void show_unit(const struct rgb *c) {
    float r = c->part[0], g = c->part[1], b = c->part[2];
    float square = fmaf(r, r, fmaf(g, g, b * b));
    float length = sqrtf(square);
    if (length == 0) {
        printf("  no length\n");
        return;
    }
    show("length", length);
    show("error", fmaf(length, length, -square));
    show("x", r / length);
    show("y", g / length);
    show("z", b / length);
}

int main(int argc, char *argv[]) {
    float steps = 255.0f, hsl[3];
    int i = 1, status = 0;
    struct rgb c;
    if (argc > 2 && strcmp(argv[1], "-s") == 0) {
        const char *s = argv[2];
        if (!read_num(&s, '\0', &steps) || steps <= 0 || isinf(steps))
            return usage(argv[0], "bad steps");
        i = 3;
    }
    if (i == argc)
        return usage(argv[0], "no colour");
    for (; i < argc; i++) {
        int bad = 0;
        if (!read_colour(argv[i], hsl)) {
            fprintf(stderr, "%s: '%s': bad colour\n", argv[0], argv[i]);
            bad = 1;
        } else if (!to_rgb(hsl, &c)) {
            fprintf(stderr, "%s: '%s': no remainder of the hue\n", argv[0], argv[i]);
            bad = 3;
        } else {
            printf("%s:%s\n", argv[i], hsl[1] == 0 ? " grey" : "");
            if (!show_parts(argv[0], &c, steps))
                bad = 3;
            show_unit(&c);
        }
        if (status == 0)
            status = bad;
    }
    return status;
}

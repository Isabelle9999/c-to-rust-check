/* surface | utf8_check | int utf8_check(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. validate_utf8_char, validate_utf8,
   is_utf8_char_boundary and next_utf8_char are upstream's, checking a
   NUL-terminated string's UTF-8 encoding and walking its characters, with
   these changes: bool written _Bool, true 1 and false 0, NULL written 0,
   each binary constant written in hex (the semantics' literals have no
   radix 2), upstream's comments dropped, the types utf8_validity,
   utf8_char_iter and utf8_char declared here from upstream's header, and
   size_t and uint8_t declared here as glibc gives them on x86-64 instead
   of by the standard headers. the entry utf8_check and its table seqs are
   new: utf8_check builds a NUL-terminated string in a local char array
   from up to six sequences a and b pick from seqs (ASCII, a valid 2-byte,
   a 2-byte overlong, a valid 3-byte, a 3-byte overlong, a surrogate, a
   valid 4-byte, a 4-byte overlong, a lone continuation byte, a lead byte
   cut short), and returns its validity, valid_upto, and the count and byte
   lengths of the characters next_utf8_char walks from the start */
typedef unsigned long size_t;
typedef unsigned char uint8_t;

typedef struct {
    _Bool valid;
    size_t valid_upto;
} utf8_validity;

typedef struct {
    const char* str;
} utf8_char_iter;

typedef struct {
    const char* str;
    uint8_t byte_len;
} utf8_char;

typedef struct {
    _Bool valid;
    size_t next_offset;
} utf8_char_validity;

utf8_char_validity validate_utf8_char(const char* str, size_t offset) {
    if (((uint8_t)str[offset] & 0x80) == 0x00)
        return (utf8_char_validity) { .valid = 1, .next_offset = offset + 1 };

    if (((uint8_t)str[offset + 0] & 0xE0) == 0xC0 &&
        ((uint8_t)str[offset + 1] & 0xC0) == 0x80) {

        if (((uint8_t)str[offset] & 0x1F) < 0x02)
            return (utf8_char_validity) { .valid = 0, .next_offset = offset };

        return (utf8_char_validity) { .valid = 1, .next_offset = offset + 2 };
    }

    if (((uint8_t)str[offset + 0] & 0xF0) == 0xE0 &&
        ((uint8_t)str[offset + 1] & 0xC0) == 0x80 &&
        ((uint8_t)str[offset + 2] & 0xC0) == 0x80) {

        if (((uint8_t)str[offset + 0] & 0x0F) == 0x00 &&
            ((uint8_t)str[offset + 1] & 0x3F) < 0x20)
            return (utf8_char_validity) { .valid = 0, .next_offset = offset };

        if ((uint8_t)str[offset + 0] == 0xED &&
            (uint8_t)str[offset + 1] >= 0xA0 &&
            (uint8_t)str[offset + 1] <= 0xBF)
            return (utf8_char_validity) { .valid = 0, .next_offset = offset };

        return (utf8_char_validity) { .valid = 1, .next_offset = offset + 3 };
    }

    if (((uint8_t)str[offset + 0] & 0xF8) == 0xF0 &&
        ((uint8_t)str[offset + 1] & 0xC0) == 0x80 &&
        ((uint8_t)str[offset + 2] & 0xC0) == 0x80 &&
        ((uint8_t)str[offset + 3] & 0xC0) == 0x80) {

        if (((uint8_t)str[offset + 0] & 0x07) == 0x00 &&
            ((uint8_t)str[offset + 1] & 0x3F) < 0x10)
            return (utf8_char_validity) { .valid = 0, .next_offset = offset };

        return (utf8_char_validity) { .valid = 1, .next_offset = offset + 4 };
    }

    return (utf8_char_validity) { .valid = 0, .next_offset = offset };
}

utf8_validity validate_utf8(const char* str) {
    if (str == 0) return (utf8_validity) { .valid = 0, .valid_upto = 0 };

    size_t offset = 0;
    utf8_char_validity char_validity;

    while (str[offset] != '\0') {
        char_validity = validate_utf8_char(str, offset);
        if (char_validity.valid) offset = char_validity.next_offset;
        else return (utf8_validity) { .valid = 0, .valid_upto = offset };
    }

    return (utf8_validity) { .valid = 1, .valid_upto = offset };
}

_Bool is_utf8_char_boundary(const char* str) {
    return (uint8_t)*str <= 0x7F || (uint8_t)*str >= 0xC0;
}

utf8_char next_utf8_char(utf8_char_iter* iter) {
    if (*iter->str == '\0') return (utf8_char) { .str = iter->str, .byte_len = 0 };

    const char* curr_boundary = iter->str;

    iter->str++;
    uint8_t byte_len = 1;

    while (!is_utf8_char_boundary(iter->str)) {
        iter->str++;
        byte_len++;
    }

    return (utf8_char) { .str = curr_boundary, .byte_len = byte_len };
}

static const unsigned char seqs[10][5] = {
    {1, 0x41}, {2, 0xC3, 0xA9}, {2, 0xC0, 0x80}, {3, 0xE2, 0x82, 0xAC},
    {3, 0xE0, 0x80, 0x80}, {3, 0xED, 0xA0, 0x80}, {4, 0xF0, 0x9F, 0x98, 0x80},
    {4, 0xF0, 0x80, 0x80, 0x80}, {1, 0x80}, {2, 0xE2, 0x82}
};

int utf8_check(int a, int b) {
    unsigned ua = (unsigned)a;
    unsigned ub = (unsigned)b;
    unsigned count = (ub >> 28) % 7u;
    char buf[32];
    size_t n = 0;
    unsigned h;
    unsigned k;
    unsigned j;
    utf8_validity v;
    utf8_char_iter it;
    utf8_char c;
    for (k = 0; k < count; k++) {
        unsigned s = (((ua >> (4u * k)) ^ (ub >> (4u * k))) & 15u) % 10u;
        for (j = 1; j <= seqs[s][0]; j++)
            buf[n++] = (char)seqs[s][j];
        if (s == 0u)
            buf[n - 1] = (char)(0x21u + ((ub >> (4u * k)) & 63u));
    }
    buf[n] = 0;
    v = validate_utf8(buf);
    h = (unsigned)v.valid * 64u + (unsigned)v.valid_upto;
    it.str = buf;
    k = 0;
    for (;;) {
        c = next_utf8_char(&it);
        if (c.byte_len == 0)
            break;
        k++;
        h = h * 5u + c.byte_len;
    }
    h = h * 8u + k;
    return (int)(h & 0x7fffffffu);
}

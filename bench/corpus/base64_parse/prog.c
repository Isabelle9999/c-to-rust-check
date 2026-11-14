/* surface | base64_parse | int base64_parse(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. ParseBase64 is upstream's, decoding
   relaxed base 64 text into a buffer of *out_len bytes, with these changes:
   its four continue statements rewritten as an if/else chain that skips to
   the loop's end, with the same results (the front end rejects continue),
   strlen(str) replaced by a loop, its boolean macros written as int, 1 and
   0, upstream's comment dropped, and size_t, uint32_t and uint8_t declared
   here as glibc gives them on x86-64 instead of by the standard headers.
   the entry base64_parse and its helper sextet_char are new: base64_parse
   builds text in a local char array from a's and b's 6-bit groups, with
   spaces, tabs, newlines and carriage returns between some, one to three
   '=' after them when a says, then a character after the padding, an
   invalid character or more white space when b says, decodes it into a
   buffer whose size b picks, and returns the status, length and a checksum
   of the bytes */
typedef unsigned long size_t;
typedef unsigned int uint32_t;
typedef unsigned char uint8_t;

static int ParseBase64(const char* str, uint8_t* out, size_t* out_len) {
  size_t in_len = 0;
  size_t max_out_len = *out_len;
  size_t i;
  size_t bit_count = 0;
  uint32_t bits = 0;
  size_t padding_count = 0;
  size_t octet_count = 0;
  while (str[in_len] != 0) in_len++;
  for (i = 0; i < in_len; ++i) {
    char c = str[i];
    int sextet = 0;
    if (c == 9 || c == 10 || c == 13 || c == ' ') {
    } else if (c == '=') {
      padding_count++;
    } else {
      if (padding_count) return 0;
      if (c == '+' || c == '-') {
        sextet = 62;
      } else if (c == '/' || c == '_') {
        sextet = 63;
      } else if (c >= 'A' && c <= 'Z') {
        sextet = c - 'A';
      } else if (c >= 'a' && c <= 'z') {
        sextet = c - 'a' + 26;
      } else if (c >= '0' && c <= '9') {
        sextet = c - '0' + 52;
      } else {
        return 0;
      }
      bits = (bits << 6) | (uint32_t)sextet;
      bit_count += 6;
      if (bit_count >= 8) {
        if (octet_count == max_out_len) return 0;
        bit_count -= 8;
        out[octet_count++] = (bits >> bit_count) & 0xFF;
      }
    }
  }
  if (padding_count > 2) return 0;
  *out_len = octet_count;
  return 1;
}

static char sextet_char(uint32_t g, int alt) {
    if (g < 26u)
        return (char)('A' + g);
    if (g < 52u)
        return (char)('a' + (g - 26u));
    if (g < 62u)
        return (char)('0' + (g - 52u));
    if (g == 62u)
        return alt ? '-' : '+';
    return alt ? '_' : '/';
}

int base64_parse(int a, int b) {
    uint32_t ua = (unsigned)a;
    uint32_t ub = (unsigned)b;
    uint32_t mix = ua ^ ub;
    uint32_t groups = 7u + ((ub >> 24) & 3u);
    uint32_t tail = ub >> 30;
    char text[40];
    uint8_t out[16];
    size_t len = 4u + ((ub >> 27) & 7u);
    size_t n = 0;
    uint32_t i;
    uint32_t h = 0;
    int st;
    for (i = 0; i < groups; i++) {
        uint32_t g = i < 5u ? (ua >> (6u * i)) & 63u : (ub >> (6u * (i - 5u))) & 63u;
        if (((mix >> (3u * i)) & 7u) == 0u)
            text[n++] = " \t\n\r"[g & 3u];
        text[n++] = sextet_char(g, (int)(i & 1u));
    }
    if (tail == 2u)
        text[(ua >> 27) % n] = '.';
    for (i = 0; i < (ua >> 30); i++)
        text[n++] = '=';
    if (tail == 1u)
        text[n++] = 'Q';
    if (tail == 3u) {
        text[n++] = ' ';
        text[n++] = '\n';
    }
    text[n] = 0;
    st = ParseBase64(text, out, &len);
    if (st) {
        for (i = 0; i < len; i++)
            h = h * 31u + out[i];
    }
    h = (h * 16u + (uint32_t)len) * 2u + (uint32_t)st;
    return (int)(h & 0x7fffffffu);
}

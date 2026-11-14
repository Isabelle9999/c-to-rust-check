/* surface | json_hex | int json_hex(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. parse_hex4, skip_oneline_comment,
   skip_multiline_comment, minify_string and json_minify are upstream's,
   parsing four hex digits and removing white space and comments from json
   text in place, with these changes: json_minify renamed from upstream's
   name, which is coined from the project's, static_strlen(s) expanded to
   (sizeof(s) - sizeof("")), the export macro on json_minify written void,
   NULL written 0, upstream's comments dropped, and size_t declared here as
   glibc gives it on x86-64 instead of by the standard headers. the entry
   json_hex and its table frags are new: json_hex fills a local char array
   with twelve fragments picked by 3-bit fields of a and b (white space, a
   line comment, a block comment, a quoted string with an escaped quote,
   braces, digits, a lone slash) and an unterminated block comment last
   when a's top bit says so, minifies it in place and folds its length and
   bytes, then parses four hex digits built from b's top nibbles, upper or
   lower case by a's bits, with a non-hex digit when a's bits say so */
typedef unsigned long size_t;

static unsigned parse_hex4(const unsigned char * const input)
{
    unsigned int h = 0;
    size_t i = 0;

    for (i = 0; i < 4; i++)
    {
        if ((input[i] >= '0') && (input[i] <= '9'))
        {
            h += (unsigned int) input[i] - '0';
        }
        else if ((input[i] >= 'A') && (input[i] <= 'F'))
        {
            h += (unsigned int) 10 + input[i] - 'A';
        }
        else if ((input[i] >= 'a') && (input[i] <= 'f'))
        {
            h += (unsigned int) 10 + input[i] - 'a';
        }
        else
        {
            return 0;
        }

        if (i < 3)
        {
            h = h << 4;
        }
    }

    return h;
}

static void skip_oneline_comment(char **input)
{
    *input += (sizeof("//") - sizeof(""));

    for (; (*input)[0] != '\0'; ++(*input))
    {
        if ((*input)[0] == '\n') {
            *input += (sizeof("\n") - sizeof(""));
            return;
        }
    }
}

static void skip_multiline_comment(char **input)
{
    *input += (sizeof("/*") - sizeof(""));

    for (; (*input)[0] != '\0'; ++(*input))
    {
        if (((*input)[0] == '*') && ((*input)[1] == '/'))
        {
            *input += (sizeof("*/") - sizeof(""));
            return;
        }
    }
}

static void minify_string(char **input, char **output) {
    (*output)[0] = (*input)[0];
    *input += (sizeof("\"") - sizeof(""));
    *output += (sizeof("\"") - sizeof(""));


    for (; (*input)[0] != '\0'; (void)++(*input), ++(*output)) {
        (*output)[0] = (*input)[0];

        if ((*input)[0] == '\"') {
            (*output)[0] = '\"';
            *input += (sizeof("\"") - sizeof(""));
            *output += (sizeof("\"") - sizeof(""));
            return;
        } else if (((*input)[0] == '\\') && ((*input)[1] == '\"')) {
            (*output)[1] = (*input)[1];
            *input += (sizeof("\"") - sizeof(""));
            *output += (sizeof("\"") - sizeof(""));
        }
    }
}

void json_minify(char *json)
{
    char *into = json;

    if (json == 0)
    {
        return;
    }

    while (json[0] != '\0')
    {
        switch (json[0])
        {
            case ' ':
            case '\t':
            case '\r':
            case '\n':
                json++;
                break;

            case '/':
                if (json[1] == '/')
                {
                    skip_oneline_comment(&json);
                }
                else if (json[1] == '*')
                {
                    skip_multiline_comment(&json);
                } else {
                    json++;
                }
                break;

            case '\"':
                minify_string(&json, (char**)&into);
                break;

            default:
                into[0] = json[0];
                json++;
                into++;
        }
    }

    *into = '\0';
}

static const char frags[8][7] = {
    " \t ", "\r\n", "//c\n", "/*x*/", "\"a\\\"b\"", "{}", "12", "/"
};

int json_hex(int a, int b) {
    unsigned ua = (unsigned)a;
    unsigned ub = (unsigned)b;
    char buf[96];
    unsigned char hex[4];
    unsigned n = 0;
    unsigned h = 0;
    unsigned i;
    unsigned j;
    for (i = 0; i < 12u; i++) {
        unsigned f = i < 6u ? (ua >> (3u * i)) & 7u : (ub >> (3u * (i - 6u))) & 7u;
        for (j = 0; frags[f][j] != 0; j++)
            buf[n++] = frags[f][j];
    }
    if (ua >> 31) {
        buf[n++] = '/';
        buf[n++] = '*';
        buf[n++] = 'z';
    }
    buf[n] = 0;
    json_minify(buf);
    for (n = 0; buf[n] != 0; n++)
        h = h * 33u + (unsigned char)buf[n];
    h = h * 33u + n;
    for (i = 0; i < 4u; i++) {
        unsigned d = (ub >> (16u + 4u * i)) & 15u;
        if (d < 10u)
            hex[i] = (unsigned char)('0' + d);
        else
            hex[i] = (unsigned char)(((ua >> (18u + i)) & 1u ? 'A' : 'a') + (d - 10u));
    }
    if (((ua >> 22) & 7u) == 0u)
        hex[(ua >> 25) & 3u] = (unsigned char)":@`g"[(ua >> 27) & 3u];
    h = h * 65537u + parse_hex4(hex);
    return (int)(h & 0x7fffffffu);
}

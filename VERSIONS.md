# VERSIONS
JSON AST schema: 2
Semantics version: 2

Schema v1 → v2 migration: statements and function definitions now carry an optional
`"loc": {"line": N, "file": "...", "col": N}` field.  Parsers that ignore unknown
fields accept both versions.  `schema_version: 2` is emitted by the front end and
accepted (but not required) by the Lean importer.

lean-toolchain: leanprover/lean4:v4.33.1
gcc: gcc (Ubuntu 15.2.0-16ubuntu1) 15.2.0
clang: Ubuntu clang version 21.1.8 (6ubuntu1)
python: Python 3.13.13
pycparser: 3.00
pytest: 8.3.5
pyright: 1.1.391
ruff: 0.8.6
oracle gcc invocation: gcc -std=c11 -Wall -Wextra -Werror -O0
oracle clang invocation: clang -std=c11 -Wall -Wextra -Werror -O0
oracle gcc+ubsan+asan: gcc -std=c11 -Wall -Wextra -Werror -O0 -fsanitize=undefined,address -fno-sanitize-recover=all -g
oracle clang+ubsan+asan: clang -std=c11 -Wall -Wextra -Werror -O0 -fsanitize=undefined,address -fno-sanitize-recover=all -g
oracle clang+msan: clang -std=c11 -Wall -Wextra -Werror -O0 -fsanitize=memory -fno-sanitize-recover=all -g

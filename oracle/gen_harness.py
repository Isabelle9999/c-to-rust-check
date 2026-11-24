#!/usr/bin/env python3
"""Generate a C test harness for a corpus prog.c.

Usage: gen_harness.py <prog.c> [<out-dir>]

Reads the header comment from prog.c to determine the target function name and
parameter shapes.  Cross-checks against frontend/c_to_json.py output, run on
the program's units (prog.c, then the other .c files beside it in name order).
Writes a compilable C harness to stdout; the harness is intended to be placed
in <out-dir> and compiled from there, so the #include path is relative to that
directory.  The harness includes prog.c only; the other units are compiled
with it.

If <out-dir> is omitted the current directory is used.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from typing import Any, NoReturn


_HEADER_RE = re.compile(r"/\*\s*\w+\s*\|\s*\w+\s*\|\s*(.+?)\s*\*/")
_SIG_RE = re.compile(r"(int|(?:struct|union)\s+\w+)\s+(\w+)\s*\((.+)\)\s*$")
_PARAM_RE = re.compile(r"int\s+(\w+)\s*(\[\])?\s*$")


def _die(msg: str) -> NoReturn:
    print(f"gen_harness: {msg}", file=sys.stderr)
    sys.exit(1)


def _parse_header(path: str) -> tuple[str, str, list[dict[str, Any]]]:
    with open(path) as fh:
        first = fh.readline().strip()
    m = _HEADER_RE.match(first)
    if not m:
        _die(f"bad header in {path}")
    sig = m.group(1).strip()
    sm = _SIG_RE.match(sig)
    if not sm:
        _die(f"cannot parse signature {sig!r} in {path}")
    func_name = sm.group(2)
    params = _parse_params(sm.group(3), path)
    return sm.group(1), func_name, params


def _parse_params(params_str: str, path: str) -> list[dict[str, Any]]:
    result: list[dict[str, Any]] = []
    for tok in params_str.split(","):
        tok = tok.strip()
        if not tok:
            continue
        pm = _PARAM_RE.match(tok)
        if not pm:
            _die(f"unsupported param {tok!r} in {path}")
        result.append({"name": pm.group(1), "is_array": pm.group(2) is not None})
    return result


def _frontend(prog_c: str) -> dict[str, Any]:
    script = os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
        "frontend",
        "c_to_json.py",
    )
    # the program's units: prog.c, then the other .c files, in name order
    d = os.path.dirname(prog_c)
    own = os.path.basename(prog_c)
    other = sorted(f for f in os.listdir(d or ".") if f.endswith(".c") and f != own)
    srcs = [prog_c] + [os.path.join(d, f) for f in other]
    r = subprocess.run(["python3", script] + srcs, capture_output=True, text=True)
    if r.returncode != 0:
        _die(f"frontend failed: {r.stderr.strip()}")
    return json.loads(r.stdout)  # type: ignore[no-any-return]


def _frontend_params(
    data: dict[str, Any], prog_c: str, func_name: str
) -> list[dict[str, Any]]:
    for fn in data["functions"]:
        if fn["name"] == func_name:
            return fn["params"]  # type: ignore[no-any-return]
    _die(f"{func_name!r} not found in frontend output for {prog_c}")
    return []  # unreachable


_UNSIGNED = {"bool", "uchar", "ushort", "uint", "ulong", "ullong"}


def _view(data: dict[str, Any], ty: Any, expr: str) -> tuple[str, list[str]]:
    """printf format and arguments printing expr of type ty as crun's
    structured view does: {m = v, ...} for a struct, its first member for a
    union, {v, ...} for an array, every integer as a decimal number; an
    unnamed bit-field and a flexible array member not shown."""
    if isinstance(ty, dict) and "struct" in ty:
        sd = next(d for d in data["structs"] if d["name"] == ty["struct"])
        fields = [f for f in sd["fields"] if f["name"] and not f.get("flex")]
        fields = fields[:1] if sd.get("union") else fields
        parts = [_view(data, f["type"], f"{expr}.{f['name']}") for f in fields]
        fmt = (
            "{"
            + ", ".join(f"{f['name']} = {p[0]}" for f, p in zip(fields, parts))
            + "}"
        )
        return fmt, [a for p in parts for a in p[1]]
    if isinstance(ty, dict) and "array" in ty:
        n = ty["len"]["value"]
        parts = [_view(data, ty["array"], f"{expr}[{i}]") for i in range(n)]
        return "{" + ", ".join(p[0] for p in parts) + "}", [
            a for p in parts for a in p[1]
        ]
    if isinstance(ty, dict) and "ptr" in ty:
        _die("a pointer in a struct result has no address to compare")
    # an enum: none
    name = ty.get("type") if isinstance(ty, dict) else ty
    if name in _UNSIGNED:
        return "%llu", [f"(unsigned long long){expr}"]
    return "%lld", [f"(long long){expr}"]


def _cross_check(
    header: list[dict[str, Any]],
    jparams: list[dict[str, Any]],
    path: str,
) -> None:
    if len(header) != len(jparams):
        _die(
            f"param count mismatch in {path}: "
            f"header={len(header)} json={len(jparams)}"
        )
    for h, j in zip(header, jparams):
        if h["name"] != j["name"]:
            _die(
                f"param name mismatch in {path}: "
                f"header={h['name']!r} json={j['name']!r}"
            )
        h_arr = h["is_array"]
        j_arr = isinstance(j["type"], dict)
        if h_arr != j_arr:
            _die(
                f"param kind mismatch for {h['name']!r} in {path}: "
                f"header={'array' if h_arr else 'scalar'} "
                f"json={'array' if j_arr else 'scalar'}"
            )


def _gen_harness(
    prog_c: str,
    ret: str,
    func_name: str,
    params: list[dict[str, Any]],
    out_dir: str,
    data: dict[str, Any],
) -> str:
    rel = os.path.relpath(os.path.abspath(prog_c), os.path.abspath(out_dir))

    setup: list[str] = []
    call_args: list[str] = []
    arr_idx = 0

    i = 0
    while i < len(params):
        p = params[i]
        if p["is_array"]:
            if i + 1 >= len(params) or params[i + 1]["is_array"]:
                _die(
                    f"array param {p['name']!r} not followed by a scalar "
                    f"length param in {prog_c}"
                )
            lp = params[i + 1]
            lv = f"_i{arr_idx}"
            arr_idx += 1
            # allocate at least 1 element to avoid a zero-length VLA (UB in C11 6.7.6.2p5)
            setup += [
                f"    int {lp['name']};",
                f"    if (scanf(\"%d\", &{lp['name']}) != 1) return 1;",
                f"    int {p['name']}[{lp['name']} > 0 ? {lp['name']} : 1];",
                f"    for (int {lv} = 0; {lv} < {lp['name']}; {lv}++) {{",
                f"        if (scanf(\"%d\", &{p['name']}[{lv}]) != 1) return 1;",
                "    }",
            ]
            call_args += [p["name"], lp["name"]]
            i += 2
        else:
            setup += [
                f"    int {p['name']};",
                f"    if (scanf(\"%d\", &{p['name']}) != 1) return 1;",
            ]
            call_args.append(p["name"])
            i += 1

    args_str = ", ".join(call_args)
    body = "\n".join(setup)
    if ret == "int":
        fmt, out = "%d", ["_result"]
    else:
        fmt, out = _view(data, {"struct": ret.split()[1]}, "_result")
    out_args = ", ".join(out)

    return (
        # prog.c first, as the front end sees it alone
        f'#include "{rel}"\n'
        f"#include <stdio.h>\n"
        f"\n"
        f"int main(void) {{\n"
        f"{body}\n"
        f"    {ret} _result = {func_name}({args_str});\n"
        f'    printf("{fmt}\\n", {out_args});\n'
        f"    return 0;\n"
        f"}}\n"
    )


def main() -> None:
    if len(sys.argv) not in (2, 3):
        _die("usage: gen_harness.py <prog.c> [<out-dir>]")
    prog_c = sys.argv[1]
    out_dir = sys.argv[2] if len(sys.argv) == 3 else os.getcwd()

    ret, func_name, header_params = _parse_header(prog_c)
    data = _frontend(prog_c)
    json_params = _frontend_params(data, prog_c, func_name)
    _cross_check(header_params, json_params, prog_c)

    src = _gen_harness(prog_c, ret, func_name, header_params, out_dir, data)
    sys.stdout.write(src)


if __name__ == "__main__":
    main()

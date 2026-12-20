"""The public translations of Battery 01's library programs: each one read
from the pinned checkout, and its copied C compared with the battery's.

    python3 bench/translations.py [--root DIR] [--battery DIR]

Without --root the translations are fetched by scripts/fetch_translations.sh,
without --battery the battery by scripts/fetch_battery.sh. Prints a line a
translator, its counts, then a line for each translation excluded, one whose
copied C is not the battery's, with the reason. Stops unless the checkout has
the pinned commit's numbers of translators and translations.

A translation is Test-Corpus/<translator>/<set>/<test case>/, the crate
verified/ where there is one, which the translator made from translated/ and
the published result is of, otherwise translated/. The crate's result.json
has that result, its c_src/ the C it was made from.
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import subprocess
import sys
import tomllib
from typing import Any, NamedTuple

from battery import _ROOT, _stop
from battery_lib import _SETS, find_libs

# translators and translations at the pinned commit
_EXPECT = (17, 1360)

# a test case the checkout has under another name than the battery
_NAMES = {"007_errno-pow_lib": "007_errno_pow_lib"}

_DEPS = ("dependencies", "dev-dependencies", "build-dependencies")

# a comment, a // one going on after a backslash at the line's end
_NOTE = re.compile(r"/\*.*?\*/|//(?:\\\r?\n|[^\n])*", re.S)

# a literal, or a run of comments and white space
_C = re.compile(
    r"(\"(?:[^\"\\\n]|\\.)*\"|'(?:[^'\\\n]|\\.)*')" + rf"|(?:{_NOTE.pattern}|\s)+",
    re.S | re.A,
)


class Trans(NamedTuple):
    # the crate's directory
    crate: str
    # the published result
    passed: bool
    # its own toolchain file's
    channel: str | None
    # whether it has any dependency; none without a Cargo.toml
    deps: bool | None
    # whether it has copied c
    copied: bool
    # why that c is not the battery's, empty when it is
    why: str


def _squash(m: re.Match[str]) -> str:
    return m[1] or ("\n" if "\n" in _NOTE.sub("", m[0]) else " ")


def norm_c(path: str) -> str:
    """A C file's text with each comment a space, runs of white space one
    space, or one newline where they hold any, and literals as they are."""
    with open(path, encoding="latin-1", newline="") as f:
        return _C.sub(_squash, f.read()).strip("\n ")


def diff_c(copy: str, own: str) -> str:
    """The first file, in name order, that keeps the .c and .h files of copy
    from being those of own's src and include; empty when they are."""

    def files(d: str, pat: str) -> set[str]:
        return set(glob.glob(pat, root_dir=d, recursive=True, include_hidden=True))

    a = files(copy, "**/*.[ch]")
    b = files(own, "src/**/*.[ch]") | files(own, "include/**/*.[ch]")
    for f in sorted(a | b):
        if f not in b:
            return f"{f} is not the battery's"
        if f not in a:
            return f"{f} is missing"
        if norm_c(os.path.join(copy, f)) != norm_c(os.path.join(own, f)):
            return f"{f} differs"
    return ""


def _toml(path: str, at: str) -> dict[str, Any] | None:
    """A toml file's table, none when there is no file."""
    if not os.path.exists(path):
        return None
    try:
        with open(path, "rb") as f:
            return tomllib.load(f)
    except ValueError as e:
        _stop(f"{at}: {os.path.basename(path)}: {e}")


def _passed(path: str, at: str) -> bool:
    """A result.json's published result."""
    try:
        with open(path, encoding="utf-8") as f:
            v = json.load(f)
    except (OSError, ValueError) as e:
        _stop(f"{at}: result.json: {e}")
    if not isinstance(v, dict) or "passed" not in v:
        _stop(f"{at}: result.json has no passed")
    if not isinstance(v["passed"], bool):
        _stop(f"{at}: result.json's passed is {v['passed']!r}")
    return v["passed"]


def read_trans(d: str, own: str, at: str) -> Trans:
    """The translation in the test case directory d, own the battery's
    test_case directory."""
    crate = os.path.join(d, "verified")
    if not os.path.isdir(crate):
        crate = os.path.join(d, "translated")
    passed = _passed(os.path.join(crate, "result.json"), at)
    cargo = _toml(os.path.join(crate, "Cargo.toml"), at)
    deps = None
    if cargo is not None:
        tabs = [cargo, *cargo.get("target", {}).values()]
        deps = any(t.get(k) for t in tabs for k in _DEPS)
    channel = None
    tool = _toml(os.path.join(crate, "rust-toolchain.toml"), at)
    if tool is not None:
        channel = tool.get("toolchain", {}).get("channel")
        if not isinstance(channel, str):
            _stop(f"{at}: rust-toolchain.toml names no channel")
    copy = os.path.join(crate, "c_src")
    copied = os.path.isdir(copy)
    why = diff_c(copy, own) if copied else ""
    return Trans(crate, passed, channel, deps, copied, why)


def read_all(root: str, battery: str) -> dict[str, dict[str, Trans]]:
    """Each translator's translations by the battery's test case names, both
    in name order."""
    own = {}
    for n, main, _ in find_libs(battery):
        case = os.path.dirname(os.path.dirname(os.path.dirname(main)))
        s = os.path.basename(os.path.dirname(case))
        own[s, n] = os.path.join(case, "test_case")
    out: dict[str, dict[str, Trans]] = {}
    base = os.path.join(root, "Test-Corpus")
    for t in sorted(os.listdir(base)):
        got = {}
        for s in _SETS:
            for d in sorted(glob.glob(os.path.join(base, t, s, "*"))):
                f = os.path.basename(d)
                n = _NAMES.get(f, f)
                if (s, n) not in own:
                    _stop(f"{t}/{f}: no such library test case in {s}")
                got[n] = read_trans(d, own[s, n], f"{t}/{f}")
        out[t] = dict(sorted(got.items()))
    num = len(out), sum(len(r) for r in out.values())
    if num != _EXPECT:
        _stop(f"translators and translations {num}, not {_EXPECT}")
    return out


def _fetch(script: str) -> str:
    """The checkout a fetch script gives."""
    p = subprocess.run(
        ["bash", f"scripts/{script}"], cwd=_ROOT, stdout=subprocess.PIPE, text=True
    )
    if p.returncode != 0:
        sys.exit(1)
    return p.stdout.strip()


def main() -> None:
    ap = argparse.ArgumentParser(description="Battery 01's public translations")
    ap.add_argument("--root")
    ap.add_argument("--battery")
    a = ap.parse_args()
    root = a.root or _fetch("fetch_translations.sh")
    battery = a.battery or _fetch("fetch_battery.sh")
    trs = read_all(os.path.abspath(root), os.path.abspath(battery))
    cases = len(find_libs(battery))
    for t, rs in trs.items():
        v = rs.values()
        nums = {
            "translations": len(v),
            "test cases lacking": cases - len(v),
            "excluded": sum(bool(r.why) for r in v),
            "with no copied C": sum(not r.copied for r in v),
            "with a toolchain file": sum(r.channel is not None for r in v),
            "with dependencies": sum(bool(r.deps) for r in v),
            "with no Cargo.toml": sum(r.deps is None for r in v),
            "published passes": sum(r.passed for r in v),
        }
        print(f"{t}: " + ", ".join(f"{n} {k}" for k, n in nums.items()))
    for t, rs in trs.items():
        for n, r in rs.items():
            if r.why:
                print(f"{t}/{n}: excluded, {r.why}")


if __name__ == "__main__":
    main()

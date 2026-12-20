"""The public translations of Battery 01's library programs: each one read
from the pinned checkout, and its copied C compared with the battery's; and
the battery's own C run by the battery's own runners, the control; and each
translation built.

    python3 bench/translations.py [--root DIR] [--battery DIR] [--lock] [<name>...]

A name is <test case>, the battery's C, or <translator>/<test case>.

Without --root the translations are fetched by scripts/fetch_translations.sh,
without --battery the battery by scripts/fetch_battery.sh. Prints a line a
translator, its counts, then a line for each translation excluded, one whose
copied C is not the battery's, with the reason. Stops unless the checkout has
the pinned commit's numbers of translators and translations.

Then, unless a checkout was given, every test case's C build runs on its
vectors; with test cases named, only theirs does, and no translation is read.
A runner, a program on the corpus's tool cando2, is built in a temporary copy
by the corpus's Rust with its lock file, bench/battery01/locks/runner/<test
case>.lock; the C is built by gcc as the shared library the runner loads. A
vector runs in a process of its own, one marked has_ub not at all. Prints a
line a test case, and on stderr a line a vector that does not pass; exits 1
when there is one.

Last, every translation not excluded is built, the ones named alone or all,
each in a temporary directory of its own: by its toolchain file's Rust or else
the corpus's, with its lock file, bench/battery01/locks/<translator>/<test
case>.lock, where it has dependencies. Prints a line a translation named, or a
line a translator and one a build failure, which is a result and no error.

--lock writes the lock files that are missing, of the runners and translations
named or of all, and runs nothing. With a checkout given and nothing named it
writes the runners' alone.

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
import shutil
import signal
import subprocess
import sys
import tempfile
import tomllib
from concurrent.futures import ThreadPoolExecutor
from typing import Any, NamedTuple

from battery import _ROOT, _stop
from battery_lib import _SETS, find_libs, load_lib_vector
from gen_baselines import _BASE_FLAGS, _TIMEOUT, _compile_one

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

# the corpus's rust-toolchain.toml's
_RUST = "1.94.1"

# a channel that does not move: a version, or a date
_FIXED = re.compile(r"\d+\.\d+|(stable|beta|nightly)-\d{4}-\d\d-\d\d")

# the fixed toolchain of a moving channel a toolchain file names; at the
# pinned commit no translation has a file
_MOVING: dict[str, str] = {}

_LOCKS = os.path.join(_ROOT, "bench", "battery01", "locks")
# the day --lock made them
_LOCKED = "2026-12-20"

# all that rustup, cargo and a runner see of the machine's environment
_ENV = ("PATH", "HOME", "CARGO_HOME", "RUSTUP_HOME", "XDG_CACHE_HOME")

# seconds for one call of rustup or cargo
_LIMIT = 1200

# a terminal color
_COLOR = re.compile(r"\x1b\[[\d;]*m")

# a test case's name, main.rs and vector files
Lib = tuple[str, str, list[str]]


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


def _run(
    cmd: list[str], cwd: str, limit: int, **env: str
) -> tuple[int, str, str, bool]:
    """cmd's returncode, stdout, stderr and whether it ran past limit
    seconds, its whole process group then killed."""
    own = {k: os.environ[k] for k in _ENV if k in os.environ}
    try:
        p = subprocess.Popen(
            cmd,
            cwd=cwd,
            env=own | env,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            errors="replace",
            start_new_session=True,
        )
    except FileNotFoundError:
        _stop(f"{cmd[0]} is not installed")
    late = False
    try:
        out, err = p.communicate(timeout=limit)
    except subprocess.TimeoutExpired:
        late = True
        os.killpg(p.pid, signal.SIGKILL)
        out, err = p.communicate()
    return p.returncode, out, err, late


def _why(run: tuple[int, str, str, bool]) -> str:
    """Why a run of rustup or cargo failed, empty when it did not."""
    rc, _, err, late = run
    if late:
        return f"still running after {_LIMIT} s"
    return (err.strip() or f"exit status {rc}") if rc else ""


def install(channel: str) -> None:
    """A channel's toolchain, by rustup; once, before any thread."""
    cmd = ["rustup", "toolchain", "install", channel, "--profile", "minimal"]
    # rustup itself is the machine's
    why = _why(_run([*cmd, "--no-self-update"], _ROOT, _LIMIT))
    if why:
        _stop(f"rustup toolchain install {channel}: {why}")


def cargo(crate: str, channel: str, target: str, *args: str, **env: str) -> str:
    """Runs cargo in the directory crate under a channel's toolchain, gcc its
    linker; returns why it failed, empty when it did not."""
    env |= {
        "RUSTUP_TOOLCHAIN": channel,
        "CARGO_TARGET_DIR": target,
        "CC": "gcc",
        "CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER": "gcc",
    }
    return _why(_run(["cargo", *args], crate, _LIMIT, **env))


def _lock(at: str) -> str:
    """The lock file of runner/<test case> or <translator>/<test case>."""
    return os.path.join(_LOCKS, f"{at}.lock")


def resolve(crate: str, channel: str, target: str) -> str:
    """Makes a crate's Cargo.lock, with no version too new for the channel;
    returns why its dependencies do not resolve, empty when they do."""
    return cargo(
        crate,
        channel,
        target,
        "generate-lockfile",
        CARGO_RESOLVER_INCOMPATIBLE_RUST_VERSIONS="fallback",
    )


def lib_name(main: str, n: str) -> str:
    """The file name of the library test case n's runner, main, loads."""
    with open(main, encoding="utf-8") as f:
        m = re.search(r'\blibrary\s*:\s*"([^"]+)"', f.read())
    return f"lib{m[1] if m else n}.so"


def copy_cases(battery: str, libs: list[Lib], work: str) -> dict[str, str]:
    """What the test cases' runners need, copied into work at the same paths;
    returns each one's directory there. Nothing is written in a checkout."""
    tool = os.path.join("tools", "cando2")
    shutil.copytree(os.path.join(battery, tool), os.path.join(work, tool))
    shutil.copy(os.path.join(battery, "rust-toolchain.toml"), work)
    out = {}
    for n, main, _ in libs:
        case = os.path.dirname(os.path.dirname(os.path.dirname(main)))
        out[n] = os.path.join(work, os.path.relpath(case, battery))
        for d in ("test_case", "runner", "test_vectors"):
            shutil.copytree(os.path.join(case, d), os.path.join(out[n], d))
    return out


def make_locks(battery: str, libs: list[Lib]) -> None:
    """The runners' missing lock files, with no version too new for _RUST."""
    libs = [x for x in libs if not os.path.exists(_lock(f"runner/{x[0]}"))]
    install(_RUST)
    os.makedirs(os.path.join(_LOCKS, "runner"), exist_ok=True)
    with tempfile.TemporaryDirectory() as work:
        for n, case in copy_cases(battery, libs, work).items():
            crate = os.path.join(case, "runner")
            why = resolve(crate, _RUST, os.path.join(work, "target"))
            if why:
                _stop(f"{n}: runner: {why}")
            shutil.copyfile(os.path.join(crate, "Cargo.lock"), _lock(f"runner/{n}"))
            print(f"{n}: locked")


def build_runners(cases: dict[str, str], work: str) -> dict[str, str]:
    """Each test case's runner, built one after another in one target
    directory, so that what they share is compiled once."""
    target, bins = os.path.join(work, "target"), os.path.join(work, "bin")
    os.mkdir(bins)
    out = {}
    for n, case in cases.items():
        crate = os.path.join(case, "runner")
        lock = _lock(f"runner/{n}")
        if not os.path.exists(lock):
            _stop(f"{n}: no {os.path.relpath(lock, _ROOT)}, which --lock writes")
        shutil.copyfile(lock, os.path.join(crate, "Cargo.lock"))
        why = cargo(crate, _RUST, target, "build", "--release", "--locked")
        if why:
            _stop(f"{n}: runner: {why}")
        pkg = (_toml(os.path.join(crate, "Cargo.toml"), n) or {})["package"]["name"]
        # moved, as the next package may have the same name
        out[n] = os.path.join(bins, n)
        os.replace(os.path.join(target, "release", pkg), out[n])
    return out


def build_c(case: str, n: str) -> str:
    """Test case n's C, built by gcc where its runner looks for it."""
    name = lib_name(os.path.join(case, "runner", "src", "main.rs"), n)
    lib = os.path.join(case, "build-ninja", name)
    os.mkdir(os.path.dirname(lib))
    src, inc = (os.path.join(case, "test_case", d) for d in ("src", "include"))
    # no -Werror, as battery_lib.py's builds
    flags = [f for f in _BASE_FLAGS if f != "-Werror"]
    flags += ["-I", inc, "-I", src, "-shared", "-fPIC"]
    try:
        _compile_one("gcc", flags, sorted(glob.glob(os.path.join(src, "*.c"))), lib)
    except RuntimeError as e:
        _stop(f"{n}: {e}")
    return lib


def run_cando(exe: str, case: str, vec: str, at: str) -> tuple[str, str]:
    """A runner's outcome on one vector of its test case, pass, fail, crash
    or timeout, with cando2's message or the signal's name; stops on anything
    else it prints."""

    def line(s: str) -> str:
        return " ".join(_COLOR.sub("", s).splitlines())

    cmd = [exe, "-l", "quiet", "-t", case, "-v", vec, "lib"]
    # a killed runner leaves temporary files
    rc, out, err, late = _run(cmd, case, _TIMEOUT, TMPDIR=os.path.dirname(exe))
    if late:
        return "timeout", ""
    if rc < 0:
        return "crash", signal.Signals(-rc).name
    try:
        res = json.loads(out)[vec]
    except (ValueError, KeyError, TypeError):
        res = None
    match rc, res:
        case 0, {"result": "Pass"}:
            return "pass", ""
        case 1, {"result": "VectorComparisonFailed", "diff": str(s)}:
            return "fail", line(s)
        case 1, {"result": "Panic", "output": {"stderr": str(s)}}:
            return "fail", line(f"Panic: {s}")
        case 1, {"result": "SegmentationFault"}:
            return "crash", "SIGSEGV"
        case 1, {"result": "UnknownFailure", "wait_status": int(w)}:
            if os.WIFSIGNALED(w):
                return "crash", signal.Signals(os.WTERMSIG(w)).name
            return "fail", f"exit status {os.WEXITSTATUS(w)}"
    _stop(f"{at}: unknown output, exit status {rc}: {line(out + err)}")


def run_c(battery: str, libs: list[Lib]) -> bool:
    """Whether the C build of each test case passes its vectors."""
    install(_RUST)
    with tempfile.TemporaryDirectory() as work:
        cases = copy_cases(battery, libs, work)
        exes = build_runners(cases, work)

        def one(lib: Lib) -> list[tuple[str, str, str]]:
            n, _, vs = lib
            build_c(cases[n], n)
            rows = []
            for p in vs:
                f = os.path.basename(p)
                if load_lib_vector(p, f"{n}/{f}")["ub"]:
                    rows.append((f, "not run", ""))
                else:
                    rows.append((f, *run_cando(exes[n], cases[n], f, f"{n}/{f}")))
            return rows

        with ThreadPoolExecutor(os.cpu_count()) as pool:
            res = list(pool.map(one, libs))
    good = True
    for (n, _, _), rows in zip(libs, res):
        kinds = [k for _, k, _ in rows]
        ok, no = kinds.count("pass"), kinds.count("not run")
        print(f"{n}: {ok} passed, {len(rows) - ok - no} failed, {no} not run")
        for f, k, why in rows:
            if k not in ("pass", "not run"):
                good = False
                print(f"{n}/{f}: {k}" + (f": {why}" if why else ""), file=sys.stderr)
    return good


def toolchains(trs: dict[str, Trans]) -> dict[str, str]:
    """Each translation's fixed toolchain, all of them then installed."""
    out = {}
    for at, r in trs.items():
        c = r.channel or _RUST
        if not _FIXED.match(c):
            if c not in _MOVING:
                _stop(f"{at}: channel {c} moves and has no fixed toolchain here")
            c = _MOVING[c]
        out[at] = c
    for c in sorted(set(out.values())):
        install(c)
    return out


def _brief(why: str, work: str) -> str:
    """cargo's first error line, or the last line with none, the paths in work
    made relative, so that two runs give one text."""
    lines = why.splitlines()
    line = next((x for x in lines if x.startswith("error")), lines[-1])
    crate = os.path.join(work, "crate")
    for a, b in [(f"{crate}/", ""), (crate, "."), (f"{work}/", "")]:
        line = line.replace(a, b)
    return line


def _unlocked(trs: dict[str, Trans]) -> dict[str, Trans]:
    """The translations to build whose lock file is missing."""
    return {
        at: r
        for at, r in trs.items()
        if r.deps and not r.why and not os.path.exists(_lock(at))
    }


def lock_trans(at: str, r: Trans, channel: str, keep: bool) -> str:
    """Why a translation's dependencies do not resolve, empty when they do,
    its lock file then written with keep."""
    with tempfile.TemporaryDirectory() as tmp:
        work = os.path.realpath(tmp)
        crate = os.path.join(work, "crate")
        shutil.copytree(r.crate, crate)
        why = resolve(crate, channel, os.path.join(work, "target"))
        if why:
            return _brief(why, work)
        if keep:
            os.makedirs(os.path.dirname(_lock(at)), exist_ok=True)
            shutil.copyfile(os.path.join(crate, "Cargo.lock"), _lock(at))
    return ""


def make_trans_locks(trs: dict[str, Trans]) -> None:
    """The translations' missing lock files, none for one that does not
    resolve."""
    trs = _unlocked(trs)
    tools = toolchains(trs)
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        res = pool.map(lambda at: lock_trans(at, trs[at], tools[at], True), trs)
        for at, why in zip(trs, res):
            print(f"{at}: " + (f"no lock, {why}" if why else "locked"))


def build_trans(at: str, r: Trans, channel: str, lib: str, out: str) -> str:
    """Builds a translation, its library lib then where a runner looks for it
    under --rust, the test case's directory being out/<at>; returns why it
    failed, empty when it did not."""
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        work = os.path.realpath(tmp)
        crate, target = (os.path.join(work, d) for d in ("crate", "target"))
        shutil.copytree(r.crate, crate)
        if r.deps:
            shutil.copyfile(_lock(at), os.path.join(crate, "Cargo.lock"))
        args = ["build", "--release", "--jobs", "1"]
        args.append("--locked" if r.deps else "--offline")
        # a killed compiler leaves temporary files
        why = cargo(crate, channel, target, *args, TMPDIR=work)
        if why:
            return _brief(why, work)
        so = os.path.join(target, "release", lib)
        if not os.path.exists(so):
            return f"no shared library {lib}"
        to = os.path.join(out, at, "translated_rust", "target", "release")
        os.makedirs(to)
        os.replace(so, os.path.join(to, lib))
    return ""


def build_all(
    trs: dict[str, Trans], libs: list[Lib], out: str
) -> dict[str, tuple[str, str]]:
    """Each translation's outcome, built, excluded or build failed, with the
    reason; the libraries go in out."""
    names = {n: lib_name(main, n) for n, main, _ in libs}
    todo = {at: r for at, r in trs.items() if not r.why}
    tools = toolchains(todo)
    # before the threads, as one that resolves stops the command
    bad = {}
    for at, r in _unlocked(todo).items():
        bad[at] = lock_trans(at, r, tools[at], False)
        if not bad[at]:
            _stop(f"{at}: no {os.path.relpath(_lock(at), _ROOT)}, which --lock writes")

    def one(at: str) -> tuple[str, str]:
        r = trs[at]
        if r.why:
            return "excluded", r.why
        lib = names[at.split("/")[1]]
        why = bad.get(at) or build_trans(at, r, tools[at], lib, out)
        return ("build failed", why) if why else ("built", "")

    with ThreadPoolExecutor(os.cpu_count()) as pool:
        return dict(zip(trs, pool.map(one, trs)))


def show_builds(res: dict[str, tuple[str, str]], each: bool) -> None:
    """The builds' lines: with each one a translation, otherwise one a
    translator and one a failure."""
    if not each:
        for t in dict.fromkeys(at.split("/")[0] for at in res):
            ks = [k for at, (k, _) in res.items() if at.split("/")[0] == t]
            nums = (f"{ks.count(k)} {k}" for k in ("built", "excluded", "build failed"))
            print(f"{t}: " + ", ".join(nums))
    for at, (k, why) in res.items():
        if each or k == "build failed":
            print(f"{at}: {k}" + (f", {why}" if why else ""))


def show(trs: dict[str, dict[str, Trans]], cases: int) -> None:
    """The translations' lines, cases the number of test cases."""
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


def main() -> None:
    ap = argparse.ArgumentParser(description="Battery 01's public translations")
    ap.add_argument("--root")
    ap.add_argument("--battery")
    ap.add_argument("--lock", action="store_true")
    ap.add_argument("name", nargs="*")
    a = ap.parse_args()
    given = bool(a.root or a.battery)
    battery = os.path.abspath(a.battery or _fetch("fetch_battery.sh"))
    libs = find_libs(battery)
    named = [n for n in a.name if "/" in n]
    cases = [n for n in a.name if "/" not in n]
    for n in cases:
        if n not in [x[0] for x in libs]:
            _stop(f"{n}: no such library test case")
    trs: dict[str, Trans] = {}
    if named or not (a.name or (a.lock and given)):
        root = os.path.abspath(a.root or _fetch("fetch_translations.sh"))
        read = read_all(root, battery)
        trs = {f"{t}/{n}": r for t, rs in read.items() for n, r in rs.items()}
        for at in named:
            if at not in trs:
                _stop(f"{at}: no such translation")
        if named:
            trs = {at: r for at, r in trs.items() if at in named}
        elif not a.lock:
            show(read, len(libs))
            # a checkout given: only read, as in battery_lib.py
            if given:
                return
    own = [x for x in libs if not a.name or x[0] in cases]
    if a.lock:
        if own:
            make_locks(battery, own)
        make_trans_locks(trs)
        return
    # the control first
    if own and not run_c(battery, own):
        sys.exit(1)
    if trs:
        with tempfile.TemporaryDirectory() as out:
            show_builds(build_all(trs, libs, out), bool(named))


if __name__ == "__main__":
    main()

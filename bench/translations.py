"""The public translations of Battery 01's library programs: each one read
from the pinned checkout, and its copied C compared with the battery's; and
the battery's own C run by the battery's own runners, the control; and each
translation built, run on the public vectors by the same runners, and its
result compared with the published one.

    python3 bench/translations.py [--root DIR] [--battery DIR]
                                  [--check | --lock] [<name>...]
    python3 bench/translations.py --subset [--check]

A name is <test case>, the battery's C, or <translator>/<test case>.

Without --root the translations are fetched by scripts/fetch_translations.sh,
without --battery the battery by scripts/fetch_battery.sh. Prints a line a
translator, its counts, then a line for each translation excluded, one whose
copied C is not the battery's, with the reason. Stops unless the checkout has
the pinned commit's numbers of translators and translations.

Then, unless a checkout was given, every test case's C build runs on its
vectors; with test cases named, only theirs does, and no translation is read.
A runner, a program on the corpus's tool cando2, is built in a temporary copy
of the corpus's workspace, by the corpus's Rust with the workspace's one lock
file, bench/battery01/locks/runner.lock; the C is built by gcc as the shared
library the runner loads. A vector runs in a process of its own, one marked
has_ub not at all. Prints a line a test case, and on stderr a line a vector
that does not pass; exits 1 when there is one.

Then every translation not excluded is built, the ones named alone or all,
each in a temporary directory of its own: by its toolchain file's Rust, else
_NIGHTLY where every feature its library's root asks for is one _RUST has,
else the corpus's; with its lock file where it has dependencies, the one
bench/battery01/locks/translations.json names, each text kept once in
bench/battery01/locks/<its sha256's first 16 digits>.lock. One that builds
runs twice on every vector of its test case not marked has_ub. It passes when
every vector passes in both runs, varies when one passes in one run alone,
and fails otherwise; a test case with no vector to run is passed by building.
Prints a line a translation named, a build failure or a failing vector being
a result and no error.

With nothing named the results are written to bench/battery01/translations.md,
and the builds' lines printed, one a translator and one a failure. Each result
that differs from the published one needs an entry in
bench/battery01/translation-causes.json, whose id leads a paragraph of
docs/semantics.md's subsection on the translations; the command exits 1 when
one is unexplained. --check writes nothing, and also exits 1, printing a
unified diff, when the results differ from the committed file.

--subset takes the test cases and translators of _SUBSET as if each were
named, the test cases' C first, and judges them as the whole is judged: it
prints their rows of the results and writes nothing, and exits 1 when one of
them is unexplained. With --check it prints a unified diff of the committed
file's rows and those instead, and also exits 1 when any differs or is not
there. The other translations, and what explains them, are not looked at.

--check and --subset fetch both checkouts and take no name, no --lock and no
checkout given.

--lock writes the lock files that are missing, of the runners' workspace when
a test case is named or none is, and of the translations named or of all, and
runs nothing. With a checkout given and nothing named it writes the runners'
alone.

A translation is Test-Corpus/<translator>/<set>/<test case>/, the crate
verified/ where there is one, which the translator made from translated/ and
the published result is of, otherwise translated/. The crate's result.json
has that result, its c_src/ the C it was made from.
"""

from __future__ import annotations

import argparse
import difflib
import glob
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import tomllib
from collections.abc import Collection
from concurrent.futures import ThreadPoolExecutor
from typing import Any, NamedTuple

from battery import _DOCS, _ROOT, _frac, _stop, _subsection, _table
from battery_lib import _SETS, find_libs, load_lib_vector
from gen_baselines import _BASE_FLAGS, _TIMEOUT, _compile_one

# translators and translations at the pinned commit
_EXPECT = (17, 1360)

_OUT = os.path.join(_ROOT, "bench", "battery01", "translations.md")
_CAUSES = os.path.join(_ROOT, "bench", "battery01", "translation-causes.json")
_HEAD = "### Translations of Battery 01's library programs"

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

# the nightly of the day 1.94 branched to beta, 1.94.0-nightly, for a crate
# whose feature gates are all of _STABLE
_NIGHTLY = "nightly-2026-01-18"

# gates of what _RUST has, stable since 1.82
_STABLE = frozenset({"raw_ref_op"})

# a crate-level feature attribute
_GATE = re.compile(r"^[ \t]*#!\[\s*feature\s*\(([^)]*)\)\s*\]", re.M)

# a channel that does not move: a version, or a date
_FIXED = re.compile(r"\d+\.\d+|(stable|beta|nightly)-\d{4}-\d\d-\d\d")

# the fixed toolchain of a moving channel a toolchain file names; at the
# pinned commit no translation has a file
_MOVING: dict[str, str] = {}

_LOCKS = os.path.join(_ROOT, "bench", "battery01", "locks")
# each translation's lock file by name, in _LOCKS
_INDEX = "translations.json"
# the day --lock made them
_LOCKED = "2026-12-20"

# all that rustup, cargo and a runner see of the machine's environment
_ENV = ("PATH", "HOME", "CARGO_HOME", "RUSTUP_HOME", "XDG_CACHE_HOME")

# seconds for one call of cargo
_LIMIT = 1200

# seconds for one toolchain download
_INSTALL = 3600

# what a runner says, with exit status 3, of a library without the function
_NO_SYMBOL = "Couldn't find symbol/function with given name: "

# runs more of a vector, for its message alone
_AGAIN = 10

# a terminal color
_COLOR = re.compile(r"\x1b\[[\d;]*m")

# the test cases and the translators of --subset
_SUBSET = (
    (
        "003_string_slicing_lib",
        "023_struct_and_errno_lib",
        "contrast_ratio_lib",
        "hsl_to_rgb_lib",
        "merge_sort_lib",
    ),
    ("c2rust", "gpt-5.4", "kimi"),
)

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
    # the vectors the published result names as failing, none when it names none
    names: frozenset[str] | None = None
    # the features its library's root asks for
    gates: frozenset[str] = frozenset()


class Ran(NamedTuple):
    # pass, fail or varies
    outcome: str
    # how many vectors ran
    total: int
    # those that fail in both runs, and in one alone
    bad: list[str]
    varies: list[str]
    # the first of either, and its message
    first: str
    why: str

    def frac(self) -> str:
        return _frac(self.total - len(self.bad) - len(self.varies), self.total)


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


def _passed(path: str, at: str) -> tuple[bool, frozenset[str] | None]:
    """A result.json's published result, and the vectors it names as failing,
    none when it has no failures or the one entry unknown."""
    try:
        with open(path, encoding="utf-8") as f:
            v = json.load(f)
    except (OSError, ValueError) as e:
        _stop(f"{at}: result.json: {e}")
    if not isinstance(v, dict) or "passed" not in v:
        _stop(f"{at}: result.json has no passed")
    if not isinstance(v["passed"], bool):
        _stop(f"{at}: result.json's passed is {v['passed']!r}")
    if "failures" not in v:
        return v["passed"], None
    fs = v["failures"] if isinstance(v["failures"], list) else []
    names = [x.get("vector") if isinstance(x, dict) else None for x in fs]
    if names == ["unknown"] and not v["passed"]:
        return False, None
    if (
        v["passed"]
        or not names
        or not all(isinstance(n, str) and n and n != "unknown" for n in names)
        or not len(set(names)) == len(names) == v.get("vectors_failed")
    ):
        _stop(f"{at}: result.json's failures is malformed")
    return False, frozenset(f"{n}.json" for n in names)


def read_trans(d: str, own: str, at: str) -> Trans:
    """The translation in the test case directory d, own the battery's
    test_case directory."""
    crate = os.path.join(d, "verified")
    if not os.path.isdir(crate):
        crate = os.path.join(d, "translated")
    passed, names = _passed(os.path.join(crate, "result.json"), at)
    cargo = _toml(os.path.join(crate, "Cargo.toml"), at)
    deps = None
    gates: frozenset[str] = frozenset()
    if cargo is not None:
        tabs = [cargo, *cargo.get("target", {}).values()]
        deps = any(t.get(k) for t in tabs for k in _DEPS)
        lib = cargo.get("lib", {}).get("path", os.path.join("src", "lib.rs"))
        if not isinstance(lib, str):
            _stop(f"{at}: Cargo.toml's lib path is {lib!r}")
        if os.path.isfile(os.path.join(crate, lib)):
            with open(
                os.path.join(crate, lib), encoding="utf-8", errors="replace"
            ) as f:
                gs = _GATE.findall(f.read())
            gates = frozenset(g.strip() for x in gs for g in x.split(",") if g.strip())
    channel = None
    tool = _toml(os.path.join(crate, "rust-toolchain.toml"), at)
    if tool is not None:
        channel = tool.get("toolchain", {}).get("channel")
        if not isinstance(channel, str):
            _stop(f"{at}: rust-toolchain.toml names no channel")
    copy = os.path.join(crate, "c_src")
    copied = os.path.isdir(copy)
    why = diff_c(copy, own) if copied else ""
    return Trans(crate, passed, channel, deps, copied, why, names, gates)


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


def _commit(d: str) -> str:
    """The commit of the checkout d."""
    p = subprocess.run(
        ["git", "-C", d, "rev-parse", "HEAD"],
        capture_output=True,
        text=True,
        check=True,
    )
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


def _why(run: tuple[int, str, str, bool], limit: int) -> str:
    """Why a run of rustup or cargo with limit seconds failed, empty when it
    did not."""
    rc, _, err, late = run
    if late:
        return f"still running after {limit} s"
    return (err.strip() or f"exit status {rc}") if rc else ""


def install(channel: str) -> None:
    """A channel's toolchain, by rustup; once, before any thread."""
    cmd = ["rustup", "toolchain", "install", channel, "--profile", "minimal"]
    # rustup itself is the machine's
    why = _why(_run([*cmd, "--no-self-update"], _ROOT, _INSTALL), _INSTALL)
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
    return _why(_run(["cargo", *args], crate, _LIMIT, **env), _LIMIT)


def _index() -> dict[str, str]:
    """Each translation's lock file's name."""
    p = os.path.join(_LOCKS, _INDEX)
    if not os.path.exists(p):
        return {}
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def _lock(at: str) -> str:
    """The lock file of the runners' workspace, runner, or of
    <translator>/<test case>; empty when the index names none."""
    name = "runner" if at == "runner" else _index().get(at)
    return os.path.join(_LOCKS, f"{name}.lock") if name else ""


def keep_locks(made: dict[str, str]) -> None:
    """Translations' lock files' texts, each kept once under its sha256's
    first 16 digits, and named in the index."""
    idx = _index()
    os.makedirs(_LOCKS, exist_ok=True)
    for at, text in made.items():
        idx[at] = hashlib.sha256(text.encode()).hexdigest()[:16]
        p = os.path.join(_LOCKS, f"{idx[at]}.lock")
        if not os.path.exists(p):
            with open(p, "w", encoding="utf-8") as f:
                f.write(text)
    with open(os.path.join(_LOCKS, _INDEX), "w", encoding="utf-8") as f:
        json.dump(dict(sorted(idx.items())), f, indent=2)
        f.write("\n")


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
    """The corpus's workspace, its manifest, toolchain file and members, and
    the test cases' own directories, copied into work at the same paths;
    returns each test case's directory there. Nothing is written in a
    checkout."""
    for f in ("Cargo.toml", "rust-toolchain.toml"):
        shutil.copy(os.path.join(battery, f), work)
    ws = _toml(os.path.join(battery, "Cargo.toml"), "battery") or {}
    for m in ws.get("workspace", {}).get("members", []):
        for d in sorted(glob.glob(m, root_dir=battery)):
            shutil.copytree(os.path.join(battery, d), os.path.join(work, d))
    out = {}
    for n, main, _ in libs:
        case = os.path.dirname(os.path.dirname(os.path.dirname(main)))
        out[n] = os.path.join(work, os.path.relpath(case, battery))
        for d in ("test_case", "test_vectors"):
            shutil.copytree(os.path.join(case, d), os.path.join(out[n], d))
    return out


def make_locks(battery: str) -> None:
    """The runners' workspace's lock file when it is missing, with no version
    too new for _RUST."""
    install(_RUST)
    if os.path.exists(_lock("runner")):
        return
    with tempfile.TemporaryDirectory() as work:
        copy_cases(battery, [], work)
        why = resolve(work, _RUST, os.path.join(work, "target"))
        if why:
            _stop(f"runner: {why}")
        os.makedirs(_LOCKS, exist_ok=True)
        shutil.copyfile(os.path.join(work, "Cargo.lock"), _lock("runner"))
        print("runner: locked")


def build_runners(cases: dict[str, str], work: str) -> dict[str, str]:
    """Each test case's runner, built in the workspace work by one call of
    cargo with the workspace's lock file."""
    lock = _lock("runner")
    if not os.path.exists(lock):
        _stop(f"runner: no {os.path.relpath(lock, _ROOT)}, which --lock writes")
    shutil.copyfile(lock, os.path.join(work, "Cargo.lock"))
    pkgs: dict[str, str] = {}
    for n, case in cases.items():
        man = _toml(os.path.join(case, "runner", "Cargo.toml"), n) or {}
        pkgs[n] = man["package"]["name"]
    target, bins = os.path.join(work, "target"), os.path.join(work, "bin")
    args = [x for p in pkgs.values() for x in ("-p", p)]
    why = cargo(work, _RUST, target, "build", "--release", "--locked", *args)
    if why:
        _stop(f"runner: {why}")
    os.mkdir(bins)
    out = {}
    for n, pkg in pkgs.items():
        # its own directory, where a killed one leaves temporary files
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


def run_cando(
    exe: str, case: str, vec: str, at: str, rust: bool = False
) -> tuple[str, str]:
    """A runner's outcome on one vector of its test case, pass, fail, crash
    or timeout, with cando2's message or the signal's name; stops on anything
    else it prints. With rust it loads the translation in case and not the C,
    and one without the function fails."""

    def line(s: str) -> str:
        return " ".join(_COLOR.sub("", s).splitlines())

    cmd = [exe, "-l", "quiet", "-t", case, "-v", vec]
    cmd += ["--rust", "lib"] if rust else ["lib"]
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
        case 3, None if rust and (out + err).startswith(_NO_SYMBOL):
            return "fail", line(err)
    _stop(f"{at}: unknown output, exit status {rc}: {line(out + err)}")


def run_c(battery: str, libs: list[Lib]) -> tuple[int, int, int]:
    """How many vectors the C builds of the test cases pass, how many they
    fail, and how many are not run."""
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
    for (n, _, _), rows in zip(libs, res):
        kinds = [k for _, k, _ in rows]
        ok, no = kinds.count("pass"), kinds.count("not run")
        print(f"{n}: {ok} passed, {len(rows) - ok - no} failed, {no} not run")
        for f, k, why in rows:
            if k not in ("pass", "not run"):
                print(f"{n}/{f}: {k}" + (f": {why}" if why else ""), file=sys.stderr)
    every = [k for rows in res for _, k, _ in rows]
    ok, no = every.count("pass"), every.count("not run")
    return ok, len(every) - ok - no, no


def _channel(at: str, r: Trans) -> str:
    """A translation's fixed toolchain."""
    c = r.channel or (_NIGHTLY if r.gates and r.gates <= _STABLE else _RUST)
    if not _FIXED.match(c):
        if c not in _MOVING:
            _stop(f"{at}: channel {c} moves and has no fixed toolchain here")
        c = _MOVING[c]
    return c


def toolchains(trs: dict[str, Trans]) -> dict[str, str]:
    """Each translation's fixed toolchain, all of them then installed."""
    out = {at: _channel(at, r) for at, r in trs.items()}
    for c in sorted(set(out.values())):
        install(c)
    return out


def _rel(s: str, *dirs: str) -> str:
    """s with paths in each of dirs made relative to it, so that two runs
    give one text."""
    for d in dirs:
        s = s.replace(f"{d}/", "").replace(d, ".")
    return s


def _brief(why: str, work: str) -> str:
    """cargo's first error line, or the last line with none, the paths in work
    made relative."""
    lines = why.splitlines()
    line = next((x for x in lines if x.startswith("error")), lines[-1])
    return _rel(line, os.path.join(work, "crate"), work)


def _unlocked(trs: dict[str, Trans]) -> dict[str, Trans]:
    """The translations to build whose lock file is missing."""
    return {
        at: r
        for at, r in trs.items()
        if r.deps and not r.why and not os.path.exists(_lock(at))
    }


def lock_trans(r: Trans, channel: str) -> tuple[str, str]:
    """Why a translation's dependencies do not resolve, empty when they do,
    and then its lock file's text."""
    with tempfile.TemporaryDirectory() as tmp:
        work = os.path.realpath(tmp)
        crate = os.path.join(work, "crate")
        shutil.copytree(r.crate, crate)
        why = resolve(crate, channel, os.path.join(work, "target"))
        if why:
            return _brief(why, work), ""
        with open(os.path.join(crate, "Cargo.lock"), encoding="utf-8") as f:
            return "", f.read()


def make_trans_locks(trs: dict[str, Trans]) -> None:
    """The translations' missing lock files, none for one that does not
    resolve."""
    trs = _unlocked(trs)
    tools = toolchains(trs)
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        res = dict(zip(trs, pool.map(lambda at: lock_trans(trs[at], tools[at]), trs)))
    for at, (why, _) in res.items():
        print(f"{at}: " + (f"no lock, {why}" if why else "locked"))
    made = {at: text for at, (why, text) in res.items() if not why}
    if made:
        keep_locks(made)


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
        bad[at] = lock_trans(r, tools[at])[0]
        if not bad[at]:
            _stop(f"{at}: no lock file, which --lock writes")

    def one(at: str) -> tuple[str, str]:
        r = trs[at]
        if r.why:
            return "excluded", r.why
        lib = names[at.split("/")[1]]
        why = bad.get(at) or build_trans(at, r, tools[at], lib, out)
        return ("build failed", why) if why else ("built", "")

    with ThreadPoolExecutor(os.cpu_count()) as pool:
        return dict(zip(trs, pool.map(one, trs)))


def _message(runs: list[tuple[str, str]]) -> str:
    """What a vector's runs that do not pass all say, each number N when they
    differ in numbers alone."""
    said = {k if k == "timeout" else why for k, why in runs if k != "pass"}
    if len(said) > 1:
        said = {re.sub(r"\d+", "N", s) for s in said}
    return said.pop() if len(said) == 1 else "the message is not the same in every run"


def run_trans(at: str, exe: str, case: str, vs: list[str], *dirs: str) -> Ran:
    """A built translation, in the directory case, run twice on the vectors
    vs; paths in dirs made relative in its message."""

    def one(f: str) -> tuple[str, str]:
        k, why = run_cando(exe, case, f, f"{at}/{f}", rust=True)
        return k, _rel(why, case, *dirs)

    # each run over all the vectors
    runs = dict(zip(vs, zip(*([one(f) for f in vs] for _ in range(2)))))
    num = {f: sum(k == "pass" for k, _ in rs) for f, rs in runs.items()}
    bad, varies = ([f for f in vs if num[f] == i] for i in (0, 1))
    first = next((f for f in vs if num[f] < 2), "")
    if not first:
        return Ran("pass", len(vs), [], [], "", "")
    says = list(runs[first])
    if {k for k, _ in says} != {"timeout"}:
        says += [one(first) for _ in range(_AGAIN)]
    kind = "varies" if varies else "fail"
    return Ran(kind, len(vs), bad, varies, first, _message(says))


def run_all(
    built: list[str],
    libs: list[Lib],
    vecs: dict[str, list[str]],
    battery: str,
    out: str,
) -> dict[str, Ran]:
    """The translations built in out, each run on its test case's vectors
    vecs; one whose test case has none passes, and gets no runner."""
    names = {at.split("/")[1] for at in built}
    libs = [x for x in libs if x[0] in names and vecs[x[0]]]
    with tempfile.TemporaryDirectory() as tmp:
        work = os.path.realpath(tmp)
        cases, exes = {}, {}
        if libs:
            install(_RUST)
            cases = copy_cases(battery, libs, work)
            exes = build_runners(cases, work)

        def one(at: str) -> Ran:
            n = at.split("/")[1]
            if n not in exes:
                return Ran("pass", 0, [], [], "", "")
            case = os.path.join(out, at)
            src = os.path.join(cases[n], "test_vectors")
            os.symlink(src, os.path.join(case, "test_vectors"))
            return run_trans(at, exes[n], case, vecs[n], out, work)

        with ThreadPoolExecutor(os.cpu_count()) as pool:
            return dict(zip(built, pool.map(one, built)))


def compare(r: Trans, ran: Ran | None, vs: list[str]) -> str:
    """Whether a translation's result is the published one, same or differs:
    pass or fail, and the failing vectors where those are named. One not
    built, ran none, fails every vector."""
    if ran and ran.outcome == "varies":
        return "differs"
    if r.passed != (ran is not None and ran.outcome == "pass"):
        return "differs"
    bad = ran.bad if ran else vs
    return "same" if r.names is None or r.names == set(bad) else "differs"


def read_causes(path: str) -> list[dict[str, Any]]:
    """The entries {id, cause, translations}, an id and a translation in one
    entry only; stops on any other shape."""
    with open(path, encoding="utf-8") as f:
        es = json.load(f)
    if not isinstance(es, list):
        _stop(f"{path}: not a list")
    seen = set()
    for e in es:
        if (
            not isinstance(e, dict)
            or set(e) != {"id", "cause", "translations"}
            or not (isinstance(e["id"], str) and re.fullmatch(r"T[1-9]\d*", e["id"]))
            or not (isinstance(e["cause"], str) and e["cause"])
            or not (isinstance(e["translations"], list) and e["translations"])
            or not all(isinstance(at, str) for at in e["translations"])
        ):
            _stop(f"{path}: entry {e!r} is not {{id, cause, translations}}")
        for k in [e["id"], *e["translations"]]:
            if k in seen:
                _stop(f"{path}: {k} is there twice")
            seen.add(k)
    return es


def explain(
    cmp: dict[str, str], es: list[dict[str, Any]], docs: str
) -> tuple[dict[str, str], list[list[str]]]:
    """The cause's id of each translation that differs, by cmp, and what is
    unexplained, with the reason: a difference with no entry or whose id leads
    no paragraph of the translations' subsection, an entry's translation that
    does not differ, and a paragraph with no entry."""
    paras = set(re.findall(r"^\*\*(T\d+)\.\*\*", _subsection(docs, _HEAD), re.M))
    ids = {at: e["id"] for e in es for at in e["translations"]}
    unx = [[p, "paragraph, no entry"] for p in paras - {e["id"] for e in es}]
    for at, i in ids.items():
        if at not in cmp:
            unx.append([at, f"entry {i}, no such translation"])
        elif cmp[at] != "differs":
            unx.append([at, f"entry {i}, {cmp[at]}"])
        elif i not in paras:
            unx.append([at, f"no {i} paragraph in docs/semantics.md"])
    unx += [
        [at, "no entry"] for at, k in cmp.items() if k == "differs" and at not in ids
    ]
    no = {at for at, _ in unx}
    return {at: i for at, i in ids.items() if at not in no}, sorted(unx)


def render(
    commits: tuple[str, str],
    c: tuple[int, int, int],
    trs: dict[str, Trans],
    res: dict[str, tuple[str, str]],
    ran: dict[str, Ran],
    cmp: dict[str, str],
    es: list[dict[str, Any]],
    ids: dict[str, str],
    unx: list[list[str]],
) -> str:
    """The results as Markdown: the checkouts' commits, the C build's counts,
    then each translation's record, build, run, comparison and cause."""
    tools = {at: _channel(at, r) for at, r in trs.items() if not r.why}
    kinds = {at: ran[at].outcome if at in ran else k for at, (k, _) in res.items()}
    lines = [
        "# Battery 01 of the public test corpus: public translations of the library"
        " programs",
        "",
        f"battery commit: {commits[0]}",
        f"translations commit: {commits[1]}",
        "",
        "## Summary",
        "",
        f"- Rust, where a translation names none: {_RUST}",
        f"- where its feature gates are all {', '.join(sorted(_STABLE))}: {_NIGHTLY}",
        f"- toolchains in use: {', '.join(sorted(set(tools.values())))}",
        f"- lock files made: {_LOCKED}",
        f"- limit a vector: {_TIMEOUT} s",
        f"- vectors, C build: {c[0]} passed, {c[1]} failed, {c[2]} not run",
        "",
        "## Translators",
        "",
    ]
    body = []
    for t in dict.fromkeys(at.split("/")[0] for at in trs):
        own = [at for at in trs if at.split("/")[0] == t]
        ks, cs = [kinds[at] for at in own], [cmp[at] for at in own]
        nums = [len(own), ks.count("excluded"), ks.count("build failed")]
        nums += [ks.count("pass"), sum(trs[at].passed for at in own)]
        nums += [cs.count("same"), cs.count("differs")]
        body.append([t, *map(str, nums)])
    head = ["translator", "translations", "excluded", "build failed", "pass"]
    lines += _table([*head, "published passes", "same", "differs"], body)
    lines += ["", "## Causes of the differences", ""]
    nums = list(ids.values())
    lines += _table(
        ["id", "translations", "cause"],
        [[e["id"], str(nums.count(e["id"])), e["cause"]] for e in es],
    )
    lines += ["", "## Translations", ""]
    body = []
    for at, r in trs.items():
        row = [*at.split("/"), tools.get(at, ""), kinds[at]]
        row += [ran[at].frac() if at in ran else "", "pass" if r.passed else "fail"]
        body.append([*row, cmp[at], ids.get(at, "")])
    head = ["translator", "test case", "toolchain", "outcome", "vectors passed"]
    lines += _table([*head, "published", "compared", "cause"], body)
    for k, title, what in [
        ("excluded", "Excluded", "reason"),
        ("build failed", "Build failures", "message"),
    ]:
        rows = [[*at.split("/"), why] for at, (x, why) in res.items() if x == k]
        lines += ["", f"## {title}", ""]
        lines += _table(["translator", "test case", what], rows)
    lines += ["", "## Failing and varying", ""]
    head = ["translator", "test case", "outcome", "vectors failing", "vectors varying"]
    lines += _table(
        [*head, "first", "message"],
        [
            [*at.split("/"), x.outcome, " ".join(x.bad), " ".join(x.varies)]
            + [x.first, x.why]
            for at, x in ran.items()
            if x.first
        ],
    )
    if unx:
        lines += ["", "## Unexplained", "", *_table(["what", "reason"], unx)]
    return "\n".join([*lines, "", f"unexplained: {len(unx)}", ""])


def pick(text: str, ats: Collection[str]) -> str:
    """The rows of the translations ats in the results' text."""
    rows = re.finditer(r"^\| (\S+) \| (\S+) \|.*", text, re.M)
    return "".join(f"{m[0]}\n" for m in rows if f"{m[1]}/{m[2]}" in ats)


def report(text: str, check: bool, only: Collection[str] = ()) -> bool:
    """Writes the results, or with check prints how the committed file
    differs; whether it is then the same. With only, the rows of those
    translations alone, printed and never written."""
    if only:
        text = pick(text, only)
    if not check:
        if only:
            sys.stdout.write(text)
            return True
        with open(_OUT, "w", encoding="utf-8") as f:
            f.write(text)
        return True
    old = ""
    if os.path.exists(_OUT):
        with open(_OUT, encoding="utf-8") as f:
            old = f.read()
    if only:
        old = pick(old, only)
    rel = os.path.relpath(_OUT, _ROOT)
    sys.stdout.writelines(
        difflib.unified_diff(
            old.splitlines(True), text.splitlines(True), rel, rel + " (regenerated)"
        )
    )
    return old == text


def show_builds(res: dict[str, tuple[str, str]], each: bool) -> None:
    """The builds' lines: with each one a translation, its run's outcome with
    it, otherwise one a translator and one a failure."""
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
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--lock", action="store_true")
    ap.add_argument("--subset", action="store_true")
    ap.add_argument("name", nargs="*")
    a = ap.parse_args()
    given = bool(a.root or a.battery)
    if (a.check or a.subset) and (a.name or a.lock or given):
        ap.error("--check and --subset run on the fetched checkouts, with no name")
    if a.subset:
        a.name = [*_SUBSET[0], *(f"{t}/{n}" for t in _SUBSET[1] for n in _SUBSET[0])]
    battery = os.path.abspath(a.battery or _fetch("fetch_battery.sh"))
    libs = find_libs(battery)
    named = [n for n in a.name if "/" in n]
    cases = [n for n in a.name if "/" not in n]
    for n in cases:
        if n not in [x[0] for x in libs]:
            _stop(f"{n}: no such library test case")
    trs: dict[str, Trans] = {}
    root = ""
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
            make_locks(battery)
        make_trans_locks(trs)
        return
    es = read_causes(_CAUSES) if trs and (a.subset or not named) else []
    # the control first
    c = run_c(battery, own) if own else (0, 0, 0)
    if c[1]:
        sys.exit(1)
    if not trs:
        return
    vecs = {}
    for n, _, vs in libs:
        fs = {os.path.basename(p): p for p in vs}
        vecs[n] = [f for f, p in fs.items() if not load_lib_vector(p, f"{n}/{f}")["ub"]]
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.realpath(tmp)
        res = build_all(trs, libs, out)
        built = [at for at, (k, _) in res.items() if k == "built"]
        ran = run_all(built, libs, vecs, battery, out)
    if named and not a.subset:
        says = {
            at: (x.outcome, x.frac() + (f", {x.first}: {x.why}" if x.first else ""))
            for at, x in ran.items()
        }
        show_builds(res | says, True)
        return
    cmp = {
        at: "excluded" if r.why else compare(r, ran.get(at), vecs[at.split("/")[1]])
        for at, r in trs.items()
    }
    with open(_DOCS, encoding="utf-8") as f:
        ids, unx = explain(cmp, es, f.read())
    if a.subset:
        # not the others' causes
        unx = [u for u in unx if u[0] in trs]
        for at, why in unx:
            print(f"{at}: unexplained, {why}", file=sys.stderr)
    commits = _commit(battery), _commit(root)
    text = render(commits, c, trs, res, ran, cmp, es, ids, unx)
    same = report(text, a.check, trs if a.subset else ())
    show_builds(res, False)
    print(f"translations: {len(unx)} unexplained", file=sys.stderr)
    if unx or not same:
        sys.exit(1)


if __name__ == "__main__":
    main()

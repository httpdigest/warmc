"""Results the test suites keep, each under exactly what it depends on.

A key is a digest of what goes into a result: strings (a tool's version, a
flag, an export's name) and files' contents (warmc, a runtime archive, a
module).  Three kinds of result live under build/testcache:

  * a reference's answers -- what wasmtime or wasm-interp says a module
    does -- under the tool's version and the module's bytes, which changes
    far less often than warmc does;
  * a run's output, under the program's own bytes, its arguments and every
    WARMC_ setting: a change to warmc that leaves a program as it was costs
    none of its runs.

(Compiled programs are warmc's own WARMC_CACHE's.)  What the cache takes
on disk past CACHE_MB, the least recently used first, goes when run_all.sh
trims it after the rows, and test/mutate.py after its mutants.  On disk:
each result is a file, a run's some 23 bytes, which takes a block of 4 KiB
and an inode -- weighed by its length, ten million of them were under the
cap at 230 MB, never trimmed, and 40 GB.  WARMC_NO_TESTCACHE turns it off,
for a run that must do everything; WARMC_TESTCACHE_REFS_ONLY keeps only
what does not come from warmc's programs (BUILT), for test/mutate.py, whose
mutants' programs and rows nothing asks for again.
"""
import hashlib
import json
import os
import shutil
import stat
import threading

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR = os.path.join(ROOT, os.environ.get("BUILD", "build"), "testcache")
CACHE_MB = int(os.environ.get("WARMC_TESTCACHE_MB", "2000"))
OFF = bool(os.environ.get("WARMC_NO_TESTCACHE"))
REFS_ONLY = bool(os.environ.get("WARMC_TESTCACHE_REFS_ONLY"))
# the kinds whose results come from what warmc built: a program's run, and a
# whole row's under warmc's bytes
BUILT = {"run", "row"}
# what reaches no program and no compile: a limit, how to run a program
IGNORED_ENV = {"WARMC_TIMEOUT", "WARMC_RUN_TIMEOUT", "WARMC_NO_TESTCACHE", "WARMC_TESTCACHE_MB",
               "WARMC_CACHE", "WARMC_TESTCACHE_REFS_ONLY"}

_lock = threading.Lock()
_digests = {}


class File(str):
    """a path whose contents, not its name, go into a key"""


def file_digest(path):
    st = os.stat(path)
    memo = (path, st.st_size, st.st_mtime_ns)
    with _lock:
        if memo in _digests:
            return _digests[memo]
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    d = h.hexdigest()
    with _lock:
        _digests[memo] = d
    return d


def warmc_env():
    """every WARMC_ setting, which may reach a compile or a run"""
    return sorted((k, v) for k, v in os.environ.items()
                  if k.startswith("WARMC_") and k not in IGNORED_ENV)


def key(*parts):
    h = hashlib.sha256()
    for p in parts:
        if isinstance(p, File):
            h.update(b"F" + file_digest(p).encode())
        elif isinstance(p, (list, tuple)):
            h.update(b"L" + key(*p).encode())
        else:
            h.update(b"S" + str(p).encode() + b"\0")
    return h.hexdigest()


def _path(kind, k):
    return os.path.join(DIR, kind, k[:2], k)


def _skip(kind):
    return OFF or (REFS_ONLY and kind in BUILT)


def get(kind, k):
    """the JSON value kept under k, or None"""
    if _skip(kind):
        return None
    p = _path(kind, k)
    try:
        with open(p) as f:
            v = json.load(f)
        os.utime(p)
        return v
    except (OSError, ValueError):
        return None


def _windows():
    """Windows, also under MSYS2's Python, a POSIX one by os.name"""
    import platform
    return os.name == "nt" or "NT" in platform.system()


def _keep(tmp, p):
    """tmp, written whole, becomes what is kept at p.  Windows refuses the
    rename while another process has p open -- a row reading the same
    result, or one that has just put it there -- and what is at p then is
    this: a key is of everything its result is made of.  Not kept at all,
    it is made again the next time; a row does not fail for it."""
    try:
        os.replace(tmp, p)
    except PermissionError:
        if not _windows():
            raise
        try:
            os.remove(tmp)
        except OSError:
            pass


def put(kind, k, value):
    if _skip(kind):
        return
    p = _path(kind, k)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    tmp = "%s.%d.%d" % (p, os.getpid(), threading.get_ident())
    with open(tmp, "w") as f:
        json.dump(value, f)
    _keep(tmp, p)


def tree(path):
    """an installed tool's directory by its files' names and sizes: it
    changes only by being installed anew, and its contents are hundreds of
    megabytes"""
    out = []
    for dp, dns, fns in os.walk(path):
        dns.sort()
        for fn in sorted(fns):
            p = os.path.join(dp, fn)
            try:
                out.append("%s %d" % (os.path.relpath(p, path), os.path.getsize(p)))
            except OSError:
                pass
    return "\n".join(out)


_versions = {}


def version(cmd):
    """what cmd prints of its version (java -version: on stderr), once a process"""
    k = tuple(cmd)
    if k not in _versions:
        import subprocess
        try:
            r = subprocess.run(cmd, capture_output=True, text=True)
            _versions[k] = r.stdout + r.stderr
        except OSError:
            _versions[k] = "missing"
    return _versions[k]


def put_file(kind, k, src):
    """a file, kept under k"""
    if _skip(kind):
        return
    p = _path(kind, k)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    tmp = "%s.%d.%d" % (p, os.getpid(), threading.get_ident())
    shutil.copyfile(src, tmp)
    _keep(tmp, p)


def put_bytes(kind, k, data):
    if _skip(kind):
        return
    p = _path(kind, k)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    tmp = "%s.%d.%d" % (p, os.getpid(), threading.get_ident())
    with open(tmp, "wb") as f:
        f.write(data)
    _keep(tmp, p)


def get_bytes(kind, k):
    """the bytes kept under k, or None"""
    if _skip(kind):
        return None
    p = _path(kind, k)
    try:
        with open(p, "rb") as f:
            data = f.read()
        os.utime(p)
        return data
    except OSError:
        return None


def get_file(kind, k, dest):
    """the file kept under k, copied to dest: whether there was one"""
    if _skip(kind):
        return False
    p = _path(kind, k)
    tmp = "%s.%d.%d" % (dest, os.getpid(), threading.get_ident())
    try:
        with open(p, "rb") as f:
            # open, it stays whole while a trim takes the name away
            with open(tmp, "wb") as out:
                shutil.copyfileobj(f, out, 1 << 20)
    except OSError:
        if os.path.exists(tmp):
            os.remove(tmp)
        return False
    os.replace(tmp, dest)
    try:
        os.utime(p)
    except OSError:
        pass
    return True


def run(exe, argv, runner):
    """runner() -> (rc, stdout, stderr) of exe given argv, kept under the
    program's bytes, the arguments and the WARMC_ settings; an rc of None,
    a run that did not end in time, is not kept"""
    k = key(File(exe), list(argv), warmc_env())
    v = get("run", k)
    if v is not None:
        return tuple(v)
    v = runner()
    if v[0] is not None:
        put("run", k, list(v))
    return v


def _disk(st):
    """what a file takes on disk: its blocks, at least one however short"""
    return max(st.st_blocks * 512, 4096)


def _weigh(p):
    """what an item takes on disk: a file, or a directory and its files"""
    try:
        st = os.lstat(p)
        if not stat.S_ISDIR(st.st_mode):
            return _disk(st)
        return _disk(st) + sum(_disk(os.lstat(os.path.join(p, f))) for f in os.listdir(p))
    except OSError:
        return 0


def trim(root=DIR, cap=CACHE_MB << 20, depth=3):
    """root down to 90% of cap bytes on disk where it takes more, the least
    recently used items first.  An item is what lies depth levels down
    (here a result, kind/xx/KEY; in warmc's cache a compile's directory,
    xx/KEY): made once, put in place whole by a rename, never changed after
    -- a use touches its time alone.  So what each takes is kept in
    root/.blocks by the directory it is in, and a directory is listed anew only where its
    own time says an item came or went: hundreds of thousands of items are
    weighed in a fraction of a second, and only a cache past its cap has
    each item's time read.  run_all.sh trims after the rows, on its own
    once make check has ended; a later run that reads an item meanwhile
    holds it open first, warmc's compiles as get_file here, so it reads
    the whole of it or finds none."""
    import pickle
    ledger = os.path.join(root, ".blocks")
    # the ledger of lengths, which weighed a result by its bytes alone
    try:
        os.remove(os.path.join(root, ".sizes"))
    except OSError:
        pass
    try:
        with open(ledger, "rb") as f:
            old = pickle.load(f)
    except Exception:
        old = {}

    def dirs(rel, level):
        if level == 0:
            yield rel
            return
        try:
            names = sorted(os.listdir(os.path.join(root, rel)))
        except OSError:
            return
        for n in names:
            r = os.path.join(rel, n) if rel else n
            if not n.startswith(".") and os.path.isdir(os.path.join(root, r)):
                yield from dirs(r, level - 1)

    new, changed = {}, False
    for d in dirs("", depth - 1):
        try:
            t = os.stat(os.path.join(root, d)).st_mtime_ns
        except OSError:
            continue
        prev = old.get(d)
        if prev and prev[0] == t:
            new[d] = prev
            continue
        known = prev[1] if prev else {}
        new[d] = (t, {n: known[n] if n in known else _weigh(os.path.join(root, d, n))
                      for n in os.listdir(os.path.join(root, d))})
        changed = True
    changed = changed or len(new) != len(old)
    total = sum(sum(sizes.values()) for _t, sizes in new.values())
    if total > cap:
        items = []
        for d, (_t, sizes) in new.items():
            for n, size in sizes.items():
                try:
                    items.append((os.lstat(os.path.join(root, d, n)).st_mtime_ns, size, d, n))
                except OSError:
                    pass
        items.sort()
        for _t, size, d, n in items:
            if total <= cap // 10 * 9:
                break
            p = os.path.join(root, d, n)
            if os.path.isdir(p) and not os.path.islink(p):
                shutil.rmtree(p, ignore_errors=True)
            else:
                try:
                    os.remove(p)
                except OSError:
                    pass
            total -= size
            del new[d][1][n]
            # its directory's time changed: listed anew next time
            new[d] = (None, new[d][1])
        changed = True
    if changed:
        tmp = "%s.%d" % (ledger, os.getpid())
        with open(tmp, "wb") as f:
            pickle.dump(new, f, pickle.HIGHEST_PROTOCOL)
        os.replace(tmp, ledger)


def clear():
    shutil.rmtree(DIR, ignore_errors=True)


def selftest():
    """The trim weighs a result by the block it takes, the oldest going
    first, and WARMC_TESTCACHE_REFS_ONLY keeps a reference but no run or
    row.  The build shims (test/shims) key a build of a package by its
    directory on what is in it, and give a kept executable back runnable.
    Exits 1 with what went wrong."""
    import subprocess
    import sys
    import tempfile
    bad = []
    d = tempfile.mkdtemp(prefix="testcache")
    try:
        # 300 results of 23 bytes: 7 KB long, 1.2 MB on disk
        now = 1_700_000_000 * 10**9
        for i in range(300):
            k = "%064x" % i
            p = os.path.join(d, "run", k[:2], k)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "w") as f:
                f.write('[0, "i32:241\\n", ""]')
            os.utime(p, ns=(now + i, now + i))
        trim(d, 600 << 10, 3)
        left = sorted(os.listdir(os.path.join(d, "run", "00")))
        # 90% of 600 KiB, a block each: the 135 last used
        if len(left) != 135 or left[0] != "%064x" % 165:
            bad.append("trim of 300 results of a block each to 600 KiB left %d, from %s"
                       % (len(left), left[0][-4:] if left else "none"))
        env = dict(os.environ, BUILD=os.path.join(d, "b"), WARMC_TESTCACHE_REFS_ONLY="1")
        env.pop("WARMC_NO_TESTCACHE", None)
        for kind in ("run", "row", "ref"):
            subprocess.run([sys.executable, os.path.abspath(__file__), "put", kind, "k" * 64],
                           input="x", text=True, env=env, check=True)
        kept = sorted(kind for kind in ("run", "row", "ref")
                      if os.path.exists(os.path.join(d, "b", "testcache", kind, "kk", "k" * 64)))
        if kept != ["ref"]:
            bad.append("with WARMC_TESTCACHE_REFS_ONLY kept %s, not ref alone" % (kept or "nothing"))
        bad += selftest_buildcache(d)
        bad += selftest_keep(d)
    finally:
        shutil.rmtree(d, ignore_errors=True)
    for b in bad:
        print("FAIL[testcache]: " + b)
    if not bad:
        print("testcache: the trim weighs blocks on disk; refs-only keeps references alone; "
              "a package's build is kept by what is in it, runnable; a rename Windows "
              "refuses loses a result, not a row")
    return 1 if bad else 0


def selftest_keep(d):
    """_keep where the rename is refused, as Windows refuses one onto a file
    another process has open: on Windows nothing is raised, the temporary
    file is gone and what was kept is kept; elsewhere the error is the
    caller's.  Unrefused, the new result is what is kept."""
    bad = []
    p = os.path.join(d, "kept")
    tmp = p + ".tmp"
    with open(p, "w") as f:
        f.write("old")

    def refuse(src, dst):
        raise PermissionError(13, "Permission denied")

    real = os.replace, globals()["_windows"]
    try:
        os.replace = refuse
        for windows in (True, False):
            globals()["_windows"] = lambda: windows
            with open(tmp, "w") as f:
                f.write("new")
            try:
                _keep(tmp, p)
                raised = False
            except PermissionError:
                raised = True
            if windows and raised:
                bad.append("a rename Windows refused was raised to the row")
            if windows and os.path.exists(tmp):
                bad.append("a rename Windows refused left its temporary file")
            if not windows and not raised:
                bad.append("a refused rename was let pass off Windows")
    finally:
        os.replace, globals()["_windows"] = real
    with open(p) as f:
        if f.read() != "old":
            bad.append("a refused rename changed what was kept")
    with open(tmp, "w") as f:
        f.write("new")
    _keep(tmp, p)
    with open(p) as f:
        if f.read() != "new" or os.path.exists(tmp):
            bad.append("a rename did not keep the new result")
    return bad


def selftest_buildcache(d):
    """go build -o OUT . through the go shim, with a go of its own that
    builds an executable of the package's sources: what the shim gives back
    is the sources' as they are now, and runnable, kept or not."""
    import stat
    import subprocess
    import sys
    bad = []
    fake = os.path.join(d, "fakego")
    with open(fake, "w") as f:
        f.write("#!/bin/sh\n"
                "[ \"$1\" = version ] && { echo go version fake; exit 0; }\n"
                "cat *.go > \"$3\" && chmod 755 \"$3\"\n")
    os.chmod(fake, 0o755)
    pkg = os.path.join(d, "pkg")
    os.makedirs(pkg)
    shim = os.path.join(os.path.dirname(os.path.abspath(__file__)), "shims", "go")
    env = dict(os.environ, BUILD=os.path.join(d, "bc"))
    env.pop("WARMC_NO_TESTCACHE", None)
    env.pop("WARMC_TESTCACHE_REFS_ONLY", None)
    out = os.path.join(d, "out")
    for want in ("one", "one", "two"):
        with open(os.path.join(pkg, "a.go"), "w") as f:
            f.write(want)
        if os.path.exists(out):
            os.remove(out)
        subprocess.run([sys.executable, shim, "build", "-o", out, "."], cwd=pkg, check=True,
                       env=dict(env, WARMC_SHIM_REAL=fake), capture_output=True)
        with open(out) as f:
            got = f.read()
        if got != want:
            bad.append("go build . through the shim gave %r where the package is %r" % (got, want))
        # (Windows keeps no such bit: a file is a program there by its name
        # or its first bytes, which is all MSYS2's Python, a POSIX one by
        # os.name, makes a mode of)
        if not _windows() and not os.stat(out).st_mode & stat.S_IXUSR:
            bad.append("go build . through the shim gave a program that does not run")
    # a tinygo build is given the shim's limit on its interp pass where it
    # names none, kept or not, and its own where it names one
    fake = os.path.join(d, "faketinygo")
    with open(fake, "w") as f:
        f.write("#!/bin/sh\n"
                "[ \"$1\" = version ] && { echo tinygo version fake; exit 0; }\n"
                "printf '%s\\n' \"$@\" > \"$FAKE_ARGS\"\n"
                "while [ $# -gt 1 ]; do [ \"$1\" = -o ] && out=$2; shift; done\n"
                "cat *.go > \"$out\"\n")
    os.chmod(fake, 0o755)
    shim = os.path.join(os.path.dirname(os.path.abspath(__file__)), "shims", "tinygo")
    seen = os.path.join(d, "tinygo.args")
    for off in (False, True):
        for given, limit in (([], "-interp-timeout=30m"), (["-interp-timeout=5m"], None)):
            with open(os.path.join(pkg, "a.go"), "w") as f:
                f.write("tinygo %s %s" % (off, given))
            e = dict(env, WARMC_SHIM_REAL=fake, FAKE_ARGS=seen)
            if off:
                e["WARMC_NO_TESTCACHE"] = "1"
            subprocess.run([sys.executable, shim, "build"] + given + ["-o", out, "."], cwd=pkg,
                           check=True, env=e, capture_output=True)
            with open(seen) as f:
                got = f.read().split("\n")[:-1]
            want = ["build"] + ([limit] if limit else []) + given + ["-o", out, "."]
            if got != want:
                bad.append("tinygo build%s through the shim%s was run as %s"
                           % (" " + given[0] if given else "",
                              " with no cache" if off else "", " ".join(got)))
    return bad


def main(argv):
    """For the bash suites:
      testcache.py key [--file F | --str S | --env PREFIX]...   print a key
      testcache.py get KIND KEY      print what is kept; exit 1 where nothing
      testcache.py put KIND KEY      keep stdin
      testcache.py trim              down to WARMC_TESTCACHE_MB
      testcache.py trim DIR MB DEPTH another such cache: warmc's, depth 2
      testcache.py selftest          see selftest()
    --env adds every setting whose name starts with PREFIX."""
    import sys
    if argv[:1] == ["key"]:
        parts, i = [], 1
        while i + 1 < len(argv):
            o, v = argv[i], argv[i + 1]
            if o == "--file":
                parts.append(File(v) if os.path.exists(v) else "missing " + v)
            elif o == "--str":
                parts.append(v)
            elif o == "--env":
                parts.append(sorted((k, x) for k, x in os.environ.items()
                                    if k.startswith(v) and k not in IGNORED_ENV))
            i += 2
        print(key(*parts))
        return 0
    if argv[:1] == ["get"] and len(argv) == 3:
        v = get(argv[1], argv[2])
        if v is None:
            return 1
        sys.stdout.write(v)
        return 0
    if argv[:1] == ["trim"] and len(argv) in (1, 4):
        if len(argv) == 1:
            trim()
        else:
            trim(argv[1], int(argv[2]) << 20, int(argv[3]))
        return 0
    if argv[:1] == ["put"] and len(argv) == 3:
        put(argv[1], argv[2], sys.stdin.read())
        return 0
    if argv == ["selftest"]:
        return selftest()
    print(main.__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    import sys
    sys.exit(main(sys.argv[1:]))

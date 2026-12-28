"""Mutation testing: each mutant of a transform -- a test it makes dropped
or loosened, a bound moved, an operand swapped -- must change what some
test sees, or the tests do not pin the transform down.

  python3 test/mutate.py SPEC.py [-j J] [NAME ...]
  python3 test/mutate.py --check [SPEC.py ...]    # that the specs fit the source

SPEC.py, one per transform under test/mutants, defines

    M = {name: (path, [(old, new), ...]), ...}
    SUITES = ((label, argv, env), ...)
    EQUIVALENT = {name: why, ...}        (optional)
    TARGETS = [make target, ...]         (optional; build/warmc by default)
    SOURCES = [directory, ...]           (optional; ["src"] by default)
    OWN = [name under build/, ...]       (optional)

A mutant replaces each old, which must occur in path exactly once, by its
new.  The suites run in order, from the repository's root, with BUILD set;
the first that fails kills the mutant, and one that passes them all
survives.  Each runs once without a mutant first, and has to pass: one that
fails as it is would kill them all.  EQUIVALENT names the mutants no test
can kill because they change nothing a program can see -- each with the
reason -- which are reported but do not fail the run.  The run fails where
any other survives, where one does not build, which no suite then sees, where
an old no longer occurs once in the source as it is now, or where its new is
the same text -- a spec that makes the one of the other by a str.replace
finds nothing to replace once the source's lines break elsewhere, and what
survives then is no mutant.  The last two are all that --check looks at, of
every spec by default, in a second or two (a row of make check).

Without rebuilding the world: each of J workers (4 by default) is a
directory under build/mut, the run's alone until it ends (runs may go side by
side), with a copy of src/ of its own beside symlinks to
the rest of the repository and of build/ -- corpora, tools, runtimes, the
test cache, whose references are keyed by contents and so are as good for
a mutant's programs as for any -- and builds only warmc there (and what
TARGETS adds: `jit`, the library, for a mutant of the JIT), without LTO,
so that a mutant costs one object's compile and a link.  A spec whose
mutants are of the runtime names rt in SOURCES, which the workers then
copy as well, and in OWN the runtimes' archives and objects, which they
build of their own (TARGETS) rather than share the tree's; a later spec
that does not finds rt/ the tree's again.
A worker's warmc,
built, must compile the optimiser's cases (test/cases_opt) to the bytes the
tree's build/warmc does -- once more after building it all anew -- or the
run stops: a mutant tried on some other warmc tells nothing.  What a suite
writes into build/ is the worker's own (OWN): two mutants' programs must
never meet under one name.  Workers run mutants side by side.

A mutant's programs are its own: their runs and rows, kept in the test
cache, nothing would ask for again, so the suites keep references alone
(WARMC_TESTCACHE_REFS_ONLY).  The compiles still fill warmc's cache, which,
with the test cache, is cut to its size after the mutants as run_all.sh
cuts it after the rows: in the background, which a later run waits for.
"""
import concurrent.futures
import glob
import hashlib
import os
import shlex
import shutil
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WS = os.path.join(ROOT, "build", "mut")
CFLAGS = ("-std=c11 -O2 -fvisibility=hidden -fno-exceptions -g0 "
          "-Wall -Wextra -Wno-unused-parameter")
TRIM_PID = os.path.join(ROOT, "build", ".cache-trim.pid")
OWN = {"obj", "warmc", "testrun", "checklogs", "obj-asan", "obj-tsan", "warmc.dSYM", "mut",
       "gobench", "rsbench", "cbench", "zigbench", "hsbench", "asbench", "cppbench",
       "vecbench", "stdgo", "ktbench", "javabench",
       # the JIT's (make jit), which a worker builds of its own src/
       "jit", "obj-pic", "libwarmc.dylib", "libwarmc.dylib.dSYM", "libwarmc.so",
       "libwarmc.dll", "libwarmc.dll.a", "warmrun", "warmrun.exe", "warmrun.dSYM", "capi",
       # run_gcthread.sh's program, which two workers' runtimes must not share
       "gcthread"}


def sh(cmd, cwd, env=None, t=900):
    try:
        r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=t,
                           env=dict(os.environ, **(env or {})))
        return r.returncode, r.stdout + r.stderr
    except subprocess.TimeoutExpired:
        return -9, "TIMEOUT"


def sync(src, dst):
    """dst's files made src's: one that differs copied with the time now, so
    that make compiles it again.  Not a copy that keeps src's times: a
    worker's last mutant, written back after its suites, is compiled back
    only by the next mutant's make -- a copy dated as the tree's file, older
    than that mutant's object, left the next run's worker built with it,
    and every mutant of that run killed or not by the leftover one."""
    os.makedirs(dst, exist_ok=True)
    want = set(os.listdir(src))
    for e in os.listdir(dst):
        if e not in want:
            p = os.path.join(dst, e)
            shutil.rmtree(p) if os.path.isdir(p) and not os.path.islink(p) else os.remove(p)
    for e in want:
        a, b = os.path.join(src, e), os.path.join(dst, e)
        if os.path.isdir(a):
            sync(a, b)
            continue
        with open(a, "rb") as f:
            data = f.read()
        try:
            with open(b, "rb") as f:
                if f.read() == data:
                    continue
        except OSError:
            pass
        with open(b, "wb") as f:
            f.write(data)


def objects(warmc, mods):
    """The digest of what warmc compiles the modules to, at -O2"""
    h = hashlib.sha256()
    tmp = os.path.join(WS, "check-%d.o" % abs(hash(warmc)))
    for m in mods:
        r = subprocess.run([warmc, "-O2", "-c", "-o", tmp, m], capture_output=True)
        h.update(b"%d" % r.returncode)
        if r.returncode == 0:
            with open(tmp, "rb") as f:
                h.update(f.read())
    os.remove(tmp)
    return h.hexdigest()


def hold(jobs):
    """The numbers of as many workers as jobs that no other run has, with the
    files that keep them this run's until it ends.  Two runs in one tree had
    the same directories, and each tried its mutants on a warmc with the
    other's: what they said of either was chance."""
    import fcntl
    mine, k = [], 0
    while len(mine) < jobs:
        f = open(os.path.join(WS, "w%d.lock" % k), "w")
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            mine.append((k, f))
        except OSError:
            f.close()
        k += 1
    return mine


def reference(k):
    """The optimiser's cases as modules, beside worker k, and what build/warmc
    makes of them"""
    d = os.path.join(WS, "cases%d" % k)
    os.makedirs(d, exist_ok=True)
    wt = os.path.join(ROOT, "build", "tools", "bin", "wasm-tools")
    mods = []
    for p in sorted(glob.glob(os.path.join(HERE, "cases_opt", "*.wat"))):
        out = os.path.join(d, os.path.basename(p)[:-4] + ".wasm")
        r = subprocess.run([wt, "parse", p, "-o", out], capture_output=True, text=True)
        if r.returncode:
            sys.exit("mutate: %s does not assemble (make wasm-tools)\n%s" % (p, r.stderr))
        mods.append(out)
    return mods, objects(os.path.join(ROOT, "build", "warmc"), mods)


def setup(k, ref, targets, sources, own):
    """Worker k's directory, its sources (src/, and rt/ for a spec of the
    runtime) the tree's as they are now, warmc (and targets) built"""
    w = os.path.join(WS, "w%d" % k)
    os.makedirs(w, exist_ok=True)
    for e in os.listdir(ROOT):
        p = os.path.join(w, e)
        if e in ("build", ".git") or e in sources:
            continue
        # a copy an earlier spec's worker made, the tree's again
        if os.path.isdir(p) and not os.path.islink(p):
            shutil.rmtree(p)
        if not os.path.lexists(p):
            os.symlink(os.path.join(ROOT, e), p)
    for e in sources:
        p = os.path.join(w, e)
        # never synced into through a link: that would be the tree's
        if os.path.islink(p):
            os.remove(p)
        sync(os.path.join(ROOT, e), p)
    b = os.path.join(w, "build")
    os.makedirs(b, exist_ok=True)
    for e in os.listdir(b):
        p = os.path.join(b, e)
        if e not in OWN and e not in own and not os.path.islink(p):
            # the runtimes an earlier spec's worker built, the tree's again
            shutil.rmtree(p) if os.path.isdir(p) else os.remove(p)
    for e in OWN | set(own):
        if os.path.islink(os.path.join(b, e)):
            os.remove(os.path.join(b, e))
    for e in os.listdir(os.path.join(ROOT, "build")):
        p = os.path.join(b, e)
        if e not in OWN and e not in own and not os.path.lexists(p):
            os.symlink(os.path.join(ROOT, "build", e), p)
    rc, out = sh(["make", "-j8", "BUILD=build", "CFLAGS=" + CFLAGS] + targets, w)
    if rc:
        sys.exit("mutate: worker %d's warmc does not build\n%s" % (k, out[-2000:]))
    for again in (True, False):
        if objects(os.path.join(w, "build", "warmc"), ref[0]) == ref[1]:
            return w
        if again:
            # an object newer than its source and still not of it: all anew
            rc, out = sh(["make", "-B", "-j8", "BUILD=build", "CFLAGS=" + CFLAGS] + targets, w)
            if rc:
                sys.exit("mutate: worker %d's warmc does not build\n%s" % (k, out[-2000:]))
    sys.exit("mutate: worker %d's warmc compiles test/cases_opt otherwise than build/warmc "
             "does: build/warmc is not src/'s (make), or warmc's code depends on how warmc "
             "was built" % k)


def trim_wait():
    """the last run's trim of the caches, still unlinking: taking entries
    away while compiles run starves them of the disk (run_all.sh)"""
    try:
        with open(TRIM_PID) as f:
            pid = int(f.read())
    except (OSError, ValueError):
        return
    said = False
    while True:
        try:
            os.kill(pid, 0)
        except OSError:
            return
        if not said:
            print("waiting for the last run's cache trim to finish", flush=True)
            said = True
        time.sleep(1)


def trim_start():
    """the test cache and warmc's cut to their sizes, in the background"""
    cache = os.environ.get("WARMC_CACHE") or os.path.join(ROOT, "build", "warmc-cache")
    tc = os.path.join(HERE, "testcache.py")
    py, tc, cache = (shlex.quote(x) for x in (sys.executable, tc, cache))
    script = "%s %s trim; %s %s trim %s %s 2" % (
        py, tc, py, tc, cache, shlex.quote(os.environ.get("WARMC_CACHE_MB", "20000")))
    p = subprocess.Popen(["sh", "-c", script], cwd=ROOT, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    with open(TRIM_PID, "w") as f:
        f.write(str(p.pid))


def load(spec):
    ns = {}
    with open(spec) as f:
        exec(f.read(), ns)
    return ns


def first_error(out):
    """what the compiler said first, of all that make printed"""
    return next((l for l in out.splitlines() if "error" in l), out[-160:]).strip()[:200]


def misfits(M, names, orig):
    """What of the named mutants' texts does not occur once, or stays as it is;
    orig: the files read, by path"""
    stale = []
    for n in names:
        path, edits = M[n]
        if path not in orig:
            with open(os.path.join(ROOT, path)) as f:
                orig[path] = f.read()
        for a, b in edits:
            if orig[path].count(a) != 1:
                stale.append("%s: %s occurs %d times in %s"
                             % (n, a.splitlines()[0].strip()[:60], orig[path].count(a), path))
            elif a == b:
                stale.append("%s: leaves %s as it is" % (n, a.splitlines()[0].strip()[:60]))
    return stale


def check(specs):
    """--check"""
    orig, n, rc = {}, 0, 0
    for spec in specs or sorted(glob.glob(os.path.join(HERE, "mutants", "*.py"))):
        M = load(spec)["M"]
        n += len(M)
        for l in misfits(M, list(M), orig):
            print("mutants: %s no longer fits the source: %s" % (os.path.basename(spec), l))
            rc = 1
    if not rc:
        print("mutants: the texts of %d mutants occur once each in the source, which each changes" % n)
    return rc


def main():
    args = sys.argv[1:]
    if args and args[0] == "--check":
        return check(args[1:])
    if not args or args[0].startswith("-"):
        sys.exit(__doc__)
    spec = args.pop(0)
    jobs = 4
    if "-j" in args:
        i = args.index("-j")
        jobs = int(args[i + 1])
        del args[i:i + 2]
    ns = load(spec)
    M, SUITES, EQUIV = ns["M"], ns["SUITES"], ns.get("EQUIVALENT", {})
    targets = ns.get("TARGETS", ["build/warmc"])
    sources = ns.get("SOURCES", ["src"])
    own = ns.get("OWN", [])
    names = args or list(M)
    orig = {}
    stale = misfits(M, names, orig)
    if stale:
        sys.exit("mutate: the spec no longer fits the source\n  " + "\n  ".join(stale))
    t0 = time.time()
    trim_wait()
    os.makedirs(WS, exist_ok=True)
    held = hold(jobs)
    ref = reference(held[0][0])
    with concurrent.futures.ThreadPoolExecutor(jobs) as ex:
        workers = list(ex.map(lambda h: setup(h[0], ref, targets, sources, own), held))
    print("%d workers built in %.0fs" % (jobs, time.time() - t0), flush=True)
    free = list(workers)
    lock = threading.Lock()

    def suite(w, cmd, env):
        return sh(cmd, w, dict(env, BUILD="build", WARMC_TESTCACHE_REFS_ONLY="1"))

    def unmutated(one):
        label, cmd, env = one
        with lock:
            w = free.pop()
        try:
            rc, out = suite(w, cmd, env)
            return "%s:\n%s" % (label, out[-2000:]) if rc else None
        finally:
            with lock:
                free.append(w)

    with concurrent.futures.ThreadPoolExecutor(jobs) as ex:
        failing = [x for x in ex.map(unmutated, SUITES) if x]
    if failing:
        sys.exit("mutate: a suite fails without any mutant, and would kill them all\n" + "\n".join(failing))

    def one(n):
        with lock:
            w = free.pop()
        try:
            path, edits = M[n]
            s = orig[path]
            for a, b in edits:
                s = s.replace(a, b)
            dst = os.path.join(w, path)
            with open(dst, "w") as f:
                f.write(s)
            t = time.time()
            rc, out = sh(["make", "BUILD=build", "CFLAGS=" + CFLAGS] + targets, w)
            if rc:
                res, killed = "DOES NOT BUILD: " + first_error(out), None
            else:
                res, killed = [], False
                for label, cmd, env in SUITES:
                    rc, out = suite(w, cmd, env)
                    res.append("%s:%s" % (label, "KILL" if rc else "pass"))
                    if rc:
                        killed = True
                        break
                res = " ".join(res)
            # the next mutant's make compiles this file back, being newer
            with open(dst, "w") as f:
                f.write(orig[path])
            print("%-18s %s  %.0fs" % (n, res, time.time() - t), flush=True)
            return n, killed
        finally:
            with lock:
                free.append(w)

    with concurrent.futures.ThreadPoolExecutor(jobs) as ex:
        results = list(ex.map(one, names))
    trim_start()
    broken = [n for n, killed in results if killed is None]
    survivors = [n for n, killed in results if killed is False]
    bad = [n for n in survivors if n not in EQUIV]
    print("--- %d mutants in %.0fs: %d killed, %d equivalent, %d survive%s"
          % (len(names), time.time() - t0, len(names) - len(survivors) - len(broken),
             len(survivors) - len(bad), len(bad),
             ", %d do not build and test nothing" % len(broken) if broken else ""))
    for n in broken:
        print("  %-18s DOES NOT BUILD" % n)
    for n in survivors:
        print("  %-18s %s" % (n, EQUIV.get(n, "SURVIVES")))
    return 1 if bad or broken else 0


if __name__ == "__main__":
    sys.exit(main())

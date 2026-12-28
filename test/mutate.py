"""Mutation testing: each mutant of a transform -- a test it makes dropped
or loosened, a bound moved, an operand swapped -- must change what some
test sees, or the tests do not pin the transform down.

  python3 test/mutate.py SPEC.py [SPEC.py ...] [-j J] [-q] [--apart] [NAME ...]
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
fails as it is would kill them all, and none of its mutants is tried.
EQUIVALENT names the mutants no test can kill because they change nothing a
program can see -- each with the reason -- which are reported but do not
fail the run.  The run fails where any other survives, where one does not
build, which no suite then sees, where an old no longer occurs once in the
source as it is now, or where its new is the same text -- a spec that makes
the one of the other by a str.replace finds nothing to replace once the
source's lines break elsewhere, and what survives then is no mutant.  The
last two are all that --check looks at, of every spec by default, in a
second or two (a row of make check).  -q says nothing of a mutant that is
killed.

Without rebuilding the world: all the mutants that lie in functions of src/
are in one warmc (test/mutweave.py), which is each of them in turn as
WARMC_MUTANT, the number of one, says -- a setting that goes into every key
of the caches, as all of them do -- so that a mutant costs its suites and no
compile.  The others -- a macro, a table, a structure, the runtime's -- and
all of them with --apart are built one by one, a mutant for one object's
compile and a link.

Each of J workers (4 by default) is a directory under build/mut, the run's
alone until it ends (runs may go side by side), with a copy of src/ of its
own beside symlinks to the rest of the repository and of build/ -- corpora,
tools, runtimes, the test cache, whose references are keyed by contents and
so are as good for a mutant's programs as for any -- and builds only warmc
there (and what TARGETS adds: `jit`, the library, for a mutant of the JIT),
without LTO.  A spec whose mutants are of the runtime names rt in SOURCES,
which the workers then copy as well, and in OWN the runtimes' archives and
objects, which they build of their own (TARGETS) rather than share the
tree's; a later spec that does not finds rt/ the tree's again.
A worker's warmc, built, must compile the optimiser's cases (test/cases_opt)
to the bytes the tree's build/warmc does -- once more after building it all
anew -- or the run stops: a mutant tried on some other warmc tells nothing.
What a suite writes into build/ is the worker's own (OWN): two mutants'
programs must never meet under one name.  Workers run mutants side by side.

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
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import threading
import time

import mutweave

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WS = os.path.join(ROOT, "build", "mut")
CFLAGS = ("-std=c11 -O2 -fvisibility=hidden -fno-exceptions -g0 "
          "-Wall -Wextra -Wno-unused-parameter")
# of a warmc with mutants in it, whose errors all count and warnings do not
WOVEN = "-std=c11 -O1 -fvisibility=hidden -fno-exceptions -g0 -w -ferror-limit=0"
ERROR = re.compile(r"^(src/[^:\n]+):(\d+):\d+: (?:fatal )?(error: .*)$", re.M)
TRIM_PID = os.path.join(ROOT, "build", ".cache-trim.pid")
# What a worker's build/ holds for itself; the rest are links to the tree's.
# Make's stamp of the compilers and their flags too: a worker's flags are
# others, and written through a link its stamp made everything in the tree
# older than its compiler, in the middle of a `make check` there.
OWN = {".toolchain", "obj", "warmc", "testrun", "checklogs", "obj-asan", "obj-tsan", "warmc.dSYM", "mut",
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


def sync(src, dst, over, name):
    """dst's files made src's, but those over has a text for, by their names
    from the root (name: src's): one that differs is written with the time
    now, so that make compiles it again.  Not a copy that keeps src's times:
    a worker's last mutant, written back after its suites, is compiled back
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
        a, b, n = os.path.join(src, e), os.path.join(dst, e), name + "/" + e
        if os.path.isdir(a):
            sync(a, b, over, n)
            continue
        if n in over:
            data = over[n].encode()
        else:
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
    env = {k: v for k, v in os.environ.items() if k != "WARMC_MUTANT"}
    with tempfile.TemporaryDirectory(dir=WS) as d, concurrent.futures.ThreadPoolExecutor(4) as ex:
        def one(im):
            tmp = os.path.join(d, "%d.o" % im[0])
            r = subprocess.run([warmc, "-O2", "-c", "-o", tmp, im[1]], capture_output=True, env=env)
            if r.returncode:
                return b"%d" % r.returncode
            with open(tmp, "rb") as f:
                return hashlib.sha256(f.read()).digest()
        return hashlib.sha256(b"".join(ex.map(one, enumerate(mods)))).hexdigest()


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


def reference():
    """The optimiser's cases, and what build/warmc makes of them, which is
    kept for the next run"""
    mods = sorted(glob.glob(os.path.join(HERE, "cases_opt", "*.wat")))
    warmc, h = os.path.join(ROOT, "build", "warmc"), hashlib.sha256()
    for p in [warmc] + mods:
        with open(p, "rb") as f:
            h.update(hashlib.sha256(f.read()).digest())
    kept = os.path.join(WS, "cases.ref")
    try:
        with open(kept) as f:
            key, ref = f.read().split()
        if key == h.hexdigest():
            return mods, ref
    except (OSError, ValueError):
        pass
    ref = objects(warmc, mods)
    with open(kept + ".%d" % os.getpid(), "w") as f:
        f.write(h.hexdigest() + " " + ref)
    os.replace(f.name, kept)
    return mods, ref


def lay(k, sources, own, over):
    """Worker k's directory, its sources (src/, and rt/ for a spec of the
    runtime) the tree's as they are now, but for the texts of over"""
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
        sync(os.path.join(ROOT, e), p, over, e)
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
    return w


def make(w, targets, flags, *more):
    return sh(["make", *more, "BUILD=build", "CFLAGS=" + flags] + targets, w)


def same(w, ref, targets, flags):
    """That worker w's warmc, built, is the tree's: it says so or ends the run"""
    for again in (True, False):
        if objects(os.path.join(w, "build", "warmc"), ref[0]) == ref[1]:
            return
        if again:
            # an object newer than its source and still not of it: all anew
            rc, out = make(w, targets, flags, "-B", "-j8")
            if rc:
                sys.exit("mutate: a worker's warmc does not build\n%s" % out[-2000:])
    sys.exit("mutate: a worker's warmc compiles test/cases_opt otherwise than build/warmc "
             "does: build/warmc is not src/'s (make), or warmc's code depends on how warmc "
             "was built")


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


class Mutant:
    """One of a spec's, with its number in the run"""
    def __init__(self, spec, name, ns, number):
        self.name, self.number = name, number
        self.path, self.edits = ns["M"][name]
        self.label = name if spec is None else spec + ":" + name
        self.suites = ns["SUITES"]
        self.why = ns.get("EQUIVALENT", {}).get(name)
        self.how = (tuple(ns.get("TARGETS", ["build/warmc"])), tuple(ns.get("SOURCES", ["src"])),
                    tuple(ns.get("OWN", [])))
        self.killed, self.untried = None, False


class Run:
    """The mutants of one run that are built alike (how), on its workers"""

    def __init__(self, held, ref, how, orig, quiet):
        self.held, self.ref, self.orig, self.quiet = held, ref, orig, quiet
        self.targets, self.sources, self.own = list(how[0]), list(how[1]), list(how[2])
        self.lock = threading.Lock()

    def suite(self, w, suite, number=None):
        """What is wrong with what the suite says in worker w, or None"""
        label, cmd, env = suite
        env = dict(env, BUILD="build", WARMC_TESTCACHE_REFS_ONLY="1")
        if number is not None:
            env["WARMC_MUTANT"] = str(number)
        rc, out = sh(cmd, w, env)
        return "%s:\n%s" % (label, out[-2000:]) if rc else None

    def on_workers(self, f, items):
        """[f(a worker of its own, item)]"""
        def one(x):
            with self.lock:
                w = self.free.pop()
            try:
                return f(w, x)
            finally:
                with self.lock:
                    self.free.append(w)
        with concurrent.futures.ThreadPoolExecutor(len(self.workers)) as ex:
            return list(ex.map(one, items))

    def ready(self, workers, mutants, t0):
        """The workers are built: the mutants whose suites pass as they are"""
        self.workers, self.free = workers, list(workers)
        print("%d workers built in %.0fs" % (len(workers), time.time() - t0), flush=True)
        key = lambda s: repr((s[1], sorted(s[2].items())))
        suites = {key(s): s for m in mutants for s in m.suites}
        wrong = dict(zip(suites, self.on_workers(self.suite, suites.values())))
        for x in filter(None, wrong.values()):
            print("mutate: a suite fails without any mutant, and would kill them all\n" + x, flush=True)
        for m in mutants:
            m.untried = any(wrong[key(s)] for s in m.suites)
        return [m for m in mutants if not m.untried]

    def judge(self, w, m, number, t):
        """The suites, one after the other until one fails"""
        said, m.killed = [], False
        for s in m.suites:
            m.killed = bool(self.suite(w, s, number))
            said.append("%s:%s" % (s[0], "KILL" if m.killed else "pass"))
            if m.killed:
                break
        if not (m.killed and self.quiet):
            print("%-18s %s  %.0fs" % (m.label, " ".join(said), time.time() - t), flush=True)

    def broken(self, m, what):
        m.killed = None
        print("%-18s DOES NOT BUILD: %s" % (m.label, what), flush=True)

    def woven(self, mutants):
        """All of them in one warmc; returns those no number can choose"""
        t0, others = time.time(), [m.number for m in mutants if not m.path.startswith("src/")]
        mutants = [m for m in mutants if m.number not in others]
        while mutants:
            by, over, lines = {}, {}, {}
            for m in mutants:
                by.setdefault(m.path, []).append((m.number, m.edits))
            util = "src/util.c"
            for path in set(by) | {util}:
                text, lines[path], left = mutweave.weave(self.orig[path], by.get(path, []))
                over[path] = text + (mutweave.CHOICE if path == util else "")
                others += left
            mutants = [m for m in mutants if m.number not in others]
            if not mutants:
                return others
            w = lay(self.held[0][0], self.sources, self.own, over)
            rc, out = make(w, self.targets, WOVEN, "-j8")
            if not rc:
                break
            bad = {k: what for path, line, what in ERROR.findall(out)
                   for a, b, k in lines.get(path, []) if a <= int(line) <= b}
            if not bad:
                sys.exit("mutate: the warmc with the mutants in it does not build\n%s" % out[-2000:])
            for m in mutants:
                if m.number in bad:
                    self.broken(m, bad[m.number])
            mutants = [m for m in mutants if m.number not in bad]
        else:
            return others
        same(w, self.ref, self.targets, WOVEN)
        workers = [w]
        for k, _ in self.held[1:len(mutants)]:
            v = lay(k, self.sources, self.own, over)
            if self.targets == ["build/warmc"]:
                shutil.copy(os.path.join(w, "build", "warmc"), os.path.join(v, "build", "warmc"))
            else:
                rc, out = make(v, self.targets, WOVEN, "-j8")
                if rc:
                    sys.exit("mutate: a worker's warmc does not build\n%s" % out[-2000:])
            workers.append(v)
        mutants = self.ready(workers, mutants, t0)
        self.on_workers(lambda w, m: self.judge(w, m, m.number, time.time()), mutants)
        return others

    def apart(self, mutants):
        """Each built for itself"""
        t0 = time.time()

        def worker(h):
            w = lay(h[0], self.sources, self.own, {})
            rc, out = make(w, self.targets, CFLAGS, "-j8")
            if rc:
                sys.exit("mutate: worker %d's warmc does not build\n%s" % (h[0], out[-2000:]))
            same(w, self.ref, self.targets, CFLAGS)
            return w

        held = self.held[:len(mutants)]
        with concurrent.futures.ThreadPoolExecutor(len(held)) as ex:
            workers = list(ex.map(worker, held))
        mutants = self.ready(workers, mutants, t0)

        def one(w, m):
            s, t = self.orig[m.path], time.time()
            for a, b in m.edits:
                s = s.replace(a, b)
            dst = os.path.join(w, m.path)
            with open(dst, "w") as f:
                f.write(s)
            rc, out = make(w, self.targets, CFLAGS)
            if rc:
                self.broken(m, first_error(out))
            else:
                self.judge(w, m, None, t)
            # the next mutant's make compiles this file back, being newer
            with open(dst, "w") as f:
                f.write(self.orig[m.path])

        self.on_workers(one, mutants)


def main():
    args = sys.argv[1:]
    if args and args[0] == "--check":
        return check(args[1:])
    jobs = 4
    if "-j" in args:
        i = args.index("-j")
        jobs = int(args[i + 1])
        del args[i:i + 2]
    alone, quiet = "--apart" in args, "-q" in args
    specs = [a for a in args if a.endswith(".py")]
    names = [a for a in args if not a.endswith(".py") and a not in ("--apart", "-q")]
    if not specs or any(n.startswith("-") for n in names):
        sys.exit(__doc__)
    orig, stale, mutants = {}, [], []
    for spec in specs:
        ns = load(spec)
        mine = [n for n in ns["M"] if not names or n in names]
        stale += misfits(ns["M"], mine, orig)
        short = os.path.basename(spec)[:-3] if len(specs) > 1 else None
        mutants += [Mutant(short, n, ns, len(mutants) + i + 1) for i, n in enumerate(mine)]
    unknown = set(names) - {m.name for m in mutants}
    if unknown:
        sys.exit("mutate: no mutant is called " + ", ".join(sorted(unknown)))
    if stale:
        sys.exit("mutate: the spec no longer fits the source\n  " + "\n  ".join(stale))
    with open(os.path.join(ROOT, "src", "util.c")) as f:
        orig["src/util.c"] = f.read()
    t0 = time.time()
    trim_wait()
    os.makedirs(WS, exist_ok=True)
    held, ref = hold(jobs), reference()
    for how in dict.fromkeys(m.how for m in mutants):
        run, ms = Run(held, ref, how, orig, quiet), [m for m in mutants if m.how == how]
        if not alone:
            left = run.woven(ms)
            ms = [m for m in ms if m.number in left]
        if ms:
            run.apart(ms)
    trim_start()
    untried = [m for m in mutants if m.untried]
    broken = [m for m in mutants if m.killed is None and not m.untried]
    survivors = [m for m in mutants if m.killed is False]
    bad = [m for m in survivors if m.why is None]
    print("--- %d mutants in %.0fs: %d killed, %d equivalent, %d survive%s%s"
          % (len(mutants), time.time() - t0, len(mutants) - len(survivors) - len(broken) - len(untried),
             len(survivors) - len(bad), len(bad),
             ", %d do not build and test nothing" % len(broken) if broken else "",
             ", %d not tried" % len(untried) if untried else ""))
    for m in untried:
        print("  %-18s NOT TRIED: a suite of its fails without it" % m.label)
    for m in broken:
        print("  %-18s DOES NOT BUILD" % m.label)
    for m in survivors:
        print("  %-18s %s" % (m.label, m.why or "SURVIVES"))
    return 1 if bad or broken or untried else 0


if __name__ == "__main__":
    sys.exit(main())

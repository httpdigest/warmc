"""What test/fuzz_gc.py, test/fuzz_loops.py, test/fuzz_ways.py and
test/fuzz_exits.py share: a seed's module compiled several ways, the answers of
its programs held against the first's, and the command line around that.

Limits are of CPU time (hostbuild.run_program): a run has as many jobs as the
machine has cores, and is seldom the only work there.
"""
import argparse
import concurrent.futures
import os
import shutil
import subprocess
import sys
import tempfile

import hostbuild
import run_combos

COMPILE_LIMIT = 10      # seconds: a module of a few functions takes some hundredths of one
RUN_LIMIT = 30

# the compiler's checks of its own work: the IR's form after each pass, the
# registers handed out, the use counts, and what a gate says need not be done
VERIFY = {"WARMC_" + v: "1" for v in ("VERIFY_SSA", "VERIFY_RA", "VERIFY_UC", "VERIFY_GATES", "THREAD_VERIFY")}
# with one processor's code to run, the other's is made too, and thrown away
OTHER = ["-c", "--target", "macos" if hostbuild.WINDOWS else "windows"]
SETTINGS = run_combos.pairs_array(len(run_combos.PASSES))[1:]


def some_off(r, passes):
    """-f flags that turn one to three of the passes off, or now and then the
    half of all there are that one of test/run_combos.py's settings does"""
    off = r.sample(passes, r.randint(1, 3))
    if r.random() < .25:
        off = [p for p, no in zip(run_combos.PASSES, r.choice(SETTINGS)) if no]
    return " ".join("-fno-" + p for p in off)


def beside(seed):
    """the collector's settings for a cycle after about every kilobyte, on its
    own thread: it sleeps once a mark is on and dawdles here and there, so
    that the program runs, reads and moves references meanwhile"""
    return {"WARMC_GC_" + k: v for k, v in (
        ("MIN_KB", "1"), ("FIRST_KB", "1"), ("MARK_STALL", "40"), ("JITTER", "64"),
        ("JITTER_SEED", str(seed)), ("VERIFY", "1"))}


class Wrong(Exception):
    """What is wrong with a seed's module, and the details."""


class Runner:
    """A fuzzer.  A subclass gives `name`, of its script (fuzz_NAME.py) and
    of the modules it keeps (NAME-SEED.wat); `option` and `families`, the
    choice its command line has; text(seed, family), the module; and
    check(seed, text, wat, exe), which compiles the module in the file wat to
    exe as often as it likes and returns how many answers it compared and how
    many of them were traps, or raises Wrong."""

    def __init__(self, a):
        self.a = a
        self.warmc = [hostbuild.exe(os.path.join(a.build, "warmc"))] + hostbuild.host_flags(a.build)
        jit = hostbuild.exe(os.path.join(a.build, "warmrun"))
        self.warmrun = jit if os.path.isfile(jit) else None     # (`make jit` makes it)

    def compile(self, wat, exe, flags, check=False, warmc=None, env={}):
        """with `check`, a program that tests what the optimiser took for
        granted; `env`, more of the compiler's environment"""
        at = flags + (" WARMC_CHECK_TYPES=1" if check else "")
        env = dict(os.environ, **VERIFY, **env)
        env.pop("WARMC_CHECK_TYPES", None)
        if check:
            env["WARMC_CHECK_TYPES"] = "1"
        try:
            q = hostbuild.run_program((warmc or self.warmc) + ["-o", exe, wat] + flags.split(), COMPILE_LIMIT, env=env)
        except subprocess.TimeoutExpired:
            raise Wrong("does not compile at " + at, "no end after %d s" % COMPILE_LIMIT)
        if q.returncode:
            raise Wrong("does not compile at " + at, q.stderr.strip()[:600] or "exit code %d" % q.returncode)

    def other(self, wat, exe, flags):
        """that the module compiles for the other processor as well"""
        self.compile(wat, exe + ".obj", " ".join([flags] + OTHER), warmc=self.warmc[:1])

    def jit(self, wat, flags, calls, env={}):
        """what the JIT's runner prints of calls, up to the first trap, which
        ends it, or None if it does not end"""
        return self.run([self.warmrun, "-j1"] + flags.split() + [wat] + calls, dict(VERIFY, **env),
                        stderr=subprocess.STDOUT)

    def run(self, argv, gc={}, limit=RUN_LIMIT, **more):
        """a program with the settings `gc`, the collector's and others, and
        none of the caller's for the collector, or None if it does not end"""
        env = {k: v for k, v in os.environ.items() if not k.startswith("WARMC_GC_")}
        env.update(gc)
        try:
            return hostbuild.run_program(argv, limit, env=env, **more)
        except subprocess.TimeoutExpired:
            return None

    def wasmtime(self, args):
        """wasmtime with args, or None if it does not end, which says nothing
        about warmc"""
        try:
            return hostbuild.run_program([self.a.wasmtime] + args, COMPILE_LIMIT)
        except subprocess.TimeoutExpired:
            return None

    def one(self, seed):
        """(seed, what is wrong or None, the details, answers, traps)"""
        text = self.text(seed, self.a.family)
        with tempfile.TemporaryDirectory(prefix="fuzz_" + self.name) as td:
            wat = os.path.join(td, "m.wat")
            with open(wat, "w") as fh:
                fh.write(text)
            try:
                n, traps = self.check(seed, text, wat, hostbuild.exe(os.path.join(td, "m")))
                return seed, None, "", n, traps
            except Wrong as e:
                what, detail = e.args
                os.makedirs(self.a.out, exist_ok=True)
                with open(os.path.join(self.a.out, "%s-%d.wat" % (self.name, seed)), "w") as fh:
                    fh.write(";; %s\n;; %s\n%s" % (what, detail.replace("\n", "\n;; "), text))
                return seed, what, detail, 0, 0


def main(fuzzer, doc):
    tool = "fuzz_" + fuzzer.name
    ap = argparse.ArgumentParser(description=doc.split("\n")[0])
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--count", type=int, default=300)
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    ap.add_argument("--" + fuzzer.option, dest="family", choices=("all",) + fuzzer.families, default="all")
    build = os.environ.get("BUILD", os.path.join(hostbuild.ROOT, "build"))
    ap.add_argument("--build", default=build)
    ap.add_argument("--out", default=os.path.join(build, "fuzz-" + fuzzer.name))
    ap.add_argument("--wasmtime", action="store_true")
    ap.add_argument("--print", action="store_true", help="only write the seed's module to stdout")
    a = ap.parse_args()
    if a.print:
        sys.stdout.write(fuzzer.text(a.seed, a.family))
        return 0
    a.build = os.path.abspath(a.build)
    if a.wasmtime:
        a.wasmtime = shutil.which("wasmtime")
        if not a.wasmtime:
            sys.exit(tool + ": no wasmtime on PATH")
    run = fuzzer(a)
    nbad = answers = traps = 0
    with concurrent.futures.ThreadPoolExecutor(a.jobs) as ex:
        for seed, what, detail, n, t in ex.map(run.one, range(a.seed, a.seed + a.count)):
            answers += n
            traps += t
            if what:
                nbad += 1
                if nbad <= 20:
                    print("seed %d: %s\n    %s" % (seed, what, detail.replace("\n", "\n    ")[:900]), flush=True)
    print("%s: %d modules, %d wrong; %d of %d answers traps" % (tool, a.count, nbad, traps, answers))
    return 1 if nbad else 0

"""The optimiser's own regressions: small modules each of which some pass
once compiled wrong, run at every level against the answer it must give.

Each test/cases_opt/*.wat says what to run and what comes out, one line per
call:

    ;; run: EXPORT ARGS... => i32:42
    ;; run: EXPORT ARGS... => trap: out of bounds memory access

or, for one level, where -O3 takes a liberty with what wasm says (an
address that wraps, a float sum's order), the answer there in place of the
other's:

    ;; run -O3: EXPORT ARGS... => trap: out of bounds memory access

and a module can say what warmc's --stats counts for it, at -O0, where no
pass changes what there is to count, or at a level it names:

    ;; stats: slot_tests=20 slot_nullchks=7
    ;; stats -O2: once_dead=1

or, with a64, what only the AArch64 back end's target counts, checked where
warmc makes AArch64 code (everywhere but Windows, whose is x86-64):

    ;; stats -O2 a64: wrap_params=3

or, with -f flags after the level, what it counts without a pass that would
change the counts of the one the module is for:

    ;; stats -O2 -fno-tails: gc_nonnull_params=10

or, with -c among them, for an object that other modules can be linked with
in place of a program, whose only module it is:

    ;; stats -O2 -c: devirt_ref=0

and how many instructions of a function's AArch64 code at -O2 match a
pattern, checked on an AArch64 host -- for what changes the code and not
what it computes:

    ;; shape: FUNCTION REGEX=N

or, with late, of the instructions after its first ret, which are the blocks
emitted after the rest of the function (ir.c ir_emit_order's late ones):

    ;; late: FUNCTION REGEX=N

or, with last, of the instructions after its last ret -- what is emitted
after even the copies of its ends, the blocks two rare ways lead to:

    ;; last: FUNCTION REGEX=N

or, with loop, of the instructions in its loops, those that can run again
after themselves:

    ;; loop: FUNCTION REGEX=N

or, with x64, of its x86-64 code at -O2, in an object for Windows, which
every host's warmc makes -- where only a run there would tell:

    ;; x64: FUNCTION REGEX=N

and with what flags besides the levels the module is compiled -- on its own,
every call checked against that too -- for a pass a flag the levels never
give would expose:

    ;; flags: -O2 -fno-mem

Both that line and a stats line can start with settings of the environment,
as a shell's would, for what only one of the compiler's variables turns on, or
for a collector that has the module's runs, which see them too, go through it
often:

    ;; flags: WARMC_RA2=1 WARMC_RA2_ASSIGN=1 -O2
    ;; flags: WARMC_GC_STRESS=1 -O2

The answer is worked out by hand from the module, so it holds whichever
level is wrong, -O0 included; the module is compiled at -O0, -O1, -O2 and
-O3 and each call's output must be it.  A fifth program is -O2's with
WARMC_CHECK_TYPES=1, which tests what the optimiser took for granted -- that
a reference is of its value's type, that an access left without its null or
bounds check needs none -- and traps where it does not hold, though the
answer be right.  A pass the module was written for is named in its header.
A case may be a component, for what two modules linked to each other show: its
exports are lifted functions, and it is a program of its own at every level,
without shapes.
wasm-tools assembles the modules, since several use garbage collection, which
wabt does not read.

  python3 test/run_optcases.py [MODULE ...]

runs them all, or the modules named (test/cases_opt/MODULE.wat) alone:
what a spec of mutants gives for its transform's own cases.
"""
import concurrent.futures
import glob
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
# every compile checks the IR is in SSA form where it verifies it (ir.c
# ir_verify): a pass that leaves a value read where its definition does not
# reach can still give every answer right, by the register it happens to get;
# and that no two values hold one register at once (regalloc.inc)
VERIFY = dict(os.environ, WARMC_VERIFY_SSA="1", WARMC_VERIFY_RA="1")
VERIFY.pop("WARMC_CHECK_TYPES", None)
sys.path.insert(0, HERE)
import gen_gosp
import hostbuild
import testcache

LEVELS = ["-O0", "-O1", "-O2", "-O3"]
# the program that checks what was taken for granted (ir.c ir_check_assumed)
CHECKED = "-O2 checked"
RUN_TIMEOUT = float(os.environ.get("WARMC_RUN_TIMEOUT", "30"))
RUN_LINE = re.compile(r"^;; run(?: (-O[0-3]))?: (\S+)((?: \S+)*) => (.*)$")
STATS_LINE = re.compile(r"^;; stats((?: [A-Z0-9_]+=\S+)*)(?: (-O[0-3]))?((?: -(?:c|f[a-z0-9-]+))*)( a64)?: (.*)$")
SHAPE_LINE = re.compile(r"^;; (shape|late|last|loop|x64): (\S+) (.*)=(\d+)$")
FLAGS_LINE = re.compile(r"^;; flags: (.+)$")
OBJDUMP = shutil.which("llvm-objdump") or shutil.which("objdump")
# the shapes are in Apple's syntax for vectors, add.4s v0, v1, v2, which an
# LLVM disassembler prints for a Darwin triple whatever the object: Linux's
# ELF program, by its own, prints add v0.4s, v1.4s, v2.4s, and every shape
# of a vector instruction found none there
OBJDUMP_SYNTAX = ["--triple=arm64-apple-darwin"]
AARCH64 = platform.machine() in ("arm64", "aarch64")


def calls(path, level=None):
    """(export, args, answer) of a module's run lines at level: a line that
    names a level gives the answer there in place of the one for every
    level"""
    out, over = [], {}
    for line in open(path):
        m = RUN_LINE.match(line.rstrip("\n"))
        if not m:
            continue
        key = (m.group(2), tuple(m.group(3).split()))
        if m.group(1):
            if m.group(1) == level:
                over[key] = m.group(4).strip()
        else:
            out.append((m.group(2), m.group(3).split(), m.group(4).strip()))
    return [(e, a, over.get((e, tuple(a)), x)) for e, a, x in out]


def level_of(flags):
    """the -O level a flag set compiles at, the last one given"""
    lv = [f for f in flags if re.match(r"^-O[0-3]$", f)]
    return lv[-1] if lv else "-O2"


def stats(path):
    """{settings, level and flags: [name=value, ...]} of a module's stats
    lines"""
    out = {}
    for line in open(path):
        m = STATS_LINE.match(line.rstrip("\n"))
        if m and not (m.group(4) and hostbuild.WINDOWS):
            level = m.group(1).split() + [m.group(2) or "-O0"] + m.group(3).split()
            out.setdefault(" ".join(level), []).extend(m.group(5).split())
    return out


def settings(words):
    """(environment, flags, what the environment sets) of a flag set, whose
    first words may set variables"""
    n = 0
    while n < len(words) and re.match(r"[A-Z0-9_]+=", words[n]):
        n += 1
    own = dict(w.split("=", 1) for w in words[:n])
    return dict(VERIFY, **own), words[n:], own


def flag_sets(path):
    out = []
    for line in open(path):
        m = FLAGS_LINE.match(line.rstrip("\n"))
        if m:
            out.append(m.group(1).split())
    return out


def shapes(path, x64=False):
    """a module's shape lines, of its AArch64 code or of its x86-64 code"""
    out = []
    for line in open(path):
        m = SHAPE_LINE.match(line.rstrip("\n"))
        if m and "\\\\" in m.group(3):
            sys.exit("%s: no instruction has the backslash this asks for, so it counts none: %s" % (path, m.group(0)))
        if m and (m.group(1) == "x64") == x64:
            out.append((m.group(2), m.group(3), int(m.group(4)), m.group(1)))
    return out


def in_loops(lines):
    """The instructions of a function that can run again after themselves:
    not what merely stands between a branch back and where it goes, which a
    cold way placed after the function and joining it again passes over.  A
    jump through a register may go to any place a branch or another such
    jump goes to."""
    at, ins = {}, []
    for l in lines:
        m = re.match(r"\s*([0-9a-f]+):\s*(\S+)\s*(.*)", l)
        if m:
            at[int(m.group(1), 16)] = len(ins)
            ins.append((m.group(2), m.group(3), l))
    succ, jumps, places = [], [], set()
    for i, (op, args, _) in enumerate(ins):
        to = [i + 1] if i + 1 < len(ins) and op not in ("b", "br", "ret", "brk") else []
        if re.match(r"(b|b\.\w+|cbn?z|tbn?z)$", op):
            # (tbz w1, #0x0, 0x100001000: the bit is no address)
            m = re.search(r"(?:^|,)\s*0x([0-9a-f]+)[^,]*$", args)
            if m and int(m.group(1), 16) in at:
                to.append(at[int(m.group(1), 16)])
                places.add(to[-1])
        elif op == "br":
            jumps.append(i)
        succ.append(to)
    # after an unconditional jump stands what something goes to
    places |= {i + 1 for i, (op, _, _) in enumerate(ins[:-1]) if op in ("b", "br", "ret", "brk")}
    for i in jumps:
        succ[i] = sorted(places)
    # the strongly connected parts of more than one instruction (Tarjan's)
    num, low, on, stack, comp, count = {}, {}, set(), [], [False] * len(ins), 0
    for root in range(len(ins)):
        if root in num:
            continue
        work = [(root, 0)]
        while work:
            v, k = work.pop()
            if k == 0:
                num[v] = low[v] = count
                count += 1
                stack.append(v)
                on.add(v)
            elif succ[v][k - 1] in on:
                low[v] = min(low[v], low[succ[v][k - 1]])
            while k < len(succ[v]):
                w = succ[v][k]
                k += 1
                if w not in num:
                    work.append((v, k))
                    work.append((w, 0))
                    break
                if w in on:
                    low[v] = min(low[v], num[w])
            else:
                if low[v] == num[v]:
                    part = [stack.pop()]
                    while part[-1] != v:
                        part.append(stack.pop())
                    on.difference_update(part)
                    if len(part) > 1 or v in succ[v]:
                        for w in part:
                            comp[w] = True
    return [l for (_, _, l), c in zip(ins, comp) if c]


def functions(dump):
    """objdump's text by function: a name, without the _ Mach-O puts first,
    to its lines"""
    out = {}
    for part in dump.split("\n\n"):
        head, _, body = part.lstrip("\n").partition("\n")
        m = re.match(r"[0-9a-f]+ <_?(.*)>:$", head)
        if m:
            out.setdefault(m.group(1), body)
    return out


def shape_fails(name, funcs, want, alone=False):
    """Each (function, pattern, count, late) of want against the disassembly
    (functions()), where the case's functions are named CASE.FUNCTION -- or
    FUNCTION, in a program of the one module (alone)"""
    fails = []
    pre = "" if alone else name + "."

    def code(sym):
        if sym not in funcs:
            return None
        # nops after the function's last instruction are the padding the
        # next function starts after, not its own
        lines = funcs[sym].rstrip("\n").split("\n")
        while lines and re.search(r"\snop$", lines[-1]):
            lines.pop()
        return lines

    for fn, pat, n, late in want:
        lines = code(pre + fn)
        if lines is None:
            fails.append("%s -O2: no function %s in the code" % (name, fn))
            continue
        # a shrink-wrapped function (src/codegen.c sw_start) is a start, which
        # runs again in its full body, and the full body: the function as it
        # is compiled whole, which the shapes are of
        full = code(pre + fn + "$full")
        if full is not None:
            lines = full
        if late == "late":
            first = next((i for i, l in enumerate(lines) if re.search(r"\sret$", l)), len(lines))
            lines = lines[first + 1:]
        elif late == "last":
            rets = [i for i, l in enumerate(lines) if re.search(r"\sret$", l)]
            lines = lines[(rets[-1] if rets else len(lines)) + 1:]
        elif late == "loop":
            lines = in_loops(lines)
        got = len([l for l in lines if re.search(pat, l)])
        if got != n:
            fails.append("%s -O2: %s has %d instructions%s matching %s, not %d"
                         % (name, fn, got, {"late": " after its ret", "last": " after its last ret",
                                            "loop": " in its loops", "x64": " for x86-64"}.get(late, ""),
                            pat, n))
    return fails


def check_all(cases, build, warmc, target, run, tmp):
    """Every case at every level: one program a level holding them all
    (warmc given several modules), asked for a case by its name -- a program
    of each case at each level was a hundred and sixty that macOS checks on
    their first run.  A case's --stats come from compiling it alone, to an
    program of its own that never runs, and its shapes from the -O2 program,
    where its functions are CASE.FUNCTION.  A mutant's (test/mutate.py) is
    done with at the first failure, which is why what is soonest done and what
    says most come first."""
    wt = os.path.join(build, "tools", "bin", "wasm-tools")
    fails, names, wasms, components = [], [], [], []
    for c in cases:
        name = os.path.splitext(os.path.basename(c))[0]
        if not calls(c):
            fails.append("%s: no ;; run: lines" % name)
            continue
        wasm = os.path.join(tmp, name + ".wasm")
        r = subprocess.run([wt, "parse", c, "-o", wasm], capture_output=True, text=True)
        if r.returncode:
            fails.append("%s: not assembled: %s" % (name, r.stderr.strip()[:200]))
            continue
        with open(wasm, "rb") as fh:
            if fh.read(8)[4:] == b"\x0d\0\1\0":
                components.append(((name, c), wasm))
                if shapes(c):
                    fails.append("%s: a component's shapes are not looked at" % name)
                continue
        names.append((name, c))
        wasms.append(wasm)

    def env_of(level):
        return dict(VERIFY, WARMC_CHECK_TYPES="1") if level == CHECKED else VERIFY

    def program(level):
        if not wasms:
            return None, []
        exe = hostbuild.exe(os.path.join(tmp, "all" + level.replace(" ", "-")))
        env = env_of(level)
        opt = level.split()[0]
        r = subprocess.run([warmc, opt] + target + ["-o", exe] + wasms,
                           capture_output=True, text=True, timeout=600, env=env)
        if r.returncode == 0:
            return exe, []
        # which case: each alone
        out = []
        for (name, _), wasm in zip(names, wasms):
            r = subprocess.run([warmc, opt] + target + ["-c", "-o", exe + ".o", wasm],
                               capture_output=True, text=True, timeout=120, env=env)
            if r.returncode:
                out.append("%s %s: warmc: %s" % (name, level, r.stderr.strip()[:300]))
        return None, out or ["%s: warmc: %s" % (level, r.stderr.strip()[:300])]

    def counted(job):
        (name, c), wasm, level, want = job
        # a program, as the cases' is (an object's module is not its program's
        # only instance, which some counts depend on) where no -c says an
        # object, but never run
        env, flags, _ = settings(level.split())
        r = subprocess.run([warmc] + flags + target + ["--stats", "-o",
                            hostbuild.exe(os.path.join(tmp, "%s%s" % (name, level.replace(" ", "")))), wasm],
                           capture_output=True, text=True, timeout=120, env=env)
        got = r.stderr.split()
        out = []
        for w in want:
            if w not in got:
                have = [g for g in got if g.startswith(w.split("=")[0] + "=")]
                out.append("%s %s: --stats has %s, not %s"
                           % (name, level, " ".join(have) or "nothing", w))
        return out

    def x64_shaped(job):
        (name, c), wasm = job
        want = shapes(c, x64=True)
        if not want:
            return []
        obj = os.path.join(tmp, name + ".obj")
        r = subprocess.run([warmc, "-O2", "--target", "windows", "-c", "-o", obj, wasm],
                           capture_output=True, text=True, timeout=120, env=VERIFY)
        if r.returncode:
            return ["%s -O2 for x86-64: warmc: %s" % (name, r.stderr.strip()[:300])]
        dump = functions(subprocess.run([OBJDUMP, "-d", "--no-show-raw-insn", obj],
                                        capture_output=True, text=True).stdout)
        return shape_fails(name, dump, want, True)

    def launch(argv, own):
        try:
            p = hostbuild.run_program(run + argv, RUN_TIMEOUT, env=dict(os.environ, **own))
            return p.returncode, p.stdout, p.stderr
        except subprocess.TimeoutExpired:
            return None, "", ""

    def done():
        return testcache.REFS_ONLY and fails

    def ran(job):
        exe, level, name, export, args, expect, alone, own = job
        if done():
            return []
        # a program of one module is asked for its export alone
        argv = ([] if alone else [name]) + [export] + args
        # kept under the program's bytes (test/testcache.py): a program warmc
        # made again the same answers the same
        rc, out, err = testcache.run(exe, run + argv + sorted("%s=%s" % s for s in own.items()),
                                     lambda: launch([exe] + argv, own))
        if rc is None:
            return ["%s %s: %s %s runs past %g s, not %s"
                    % (name, level, export, " ".join(args), RUN_TIMEOUT, expect)]
        got = out.strip()
        if expect.startswith("trap"):
            err = err.strip()
            ok = rc != 0 and ("trap" in err) and expect[5:].strip() in err
            got = err.splitlines()[-1] if err else "exit %d" % rc
        else:
            ok = rc == 0 and got == expect
        return [] if ok else ["%s %s: %s %s gives %s, not %s"
                              % (name, level, export, " ".join(args), got or "nothing", expect)]

    width = os.cpu_count() or 4
    with concurrent.futures.ThreadPoolExecutor(width) as ex:
        progs = {}

        def make(levels):
            for level, (exe, f) in zip(levels, ex.map(program, levels)):
                progs[level] = exe
                fails.extend(f)

        def ask(runs):
            for f in ex.map(ran, runs):
                fails.extend(f)

        others = [level for level in LEVELS + [CHECKED] if level != "-O2"]
        make(["-O2"] if testcache.REFS_ONLY else ["-O2"] + others)
        if done():
            return fails
        cores = list(zip(names, wasms))
        jobs = [(nc, w, lv, want) for nc, w in cores + components
                for lv, want in stats(nc[1]).items()]
        for f in ex.map(counted, jobs):
            fails += f
        if OBJDUMP:
            for f in ex.map(x64_shaped, zip(names, wasms)):
                fails += f
        exe = progs["-O2"]
        if exe and AARCH64 and OBJDUMP:
            dump = functions(subprocess.run([OBJDUMP, "-d", "--no-show-raw-insn"] + OBJDUMP_SYNTAX + [exe],
                                            capture_output=True, text=True).stdout)
            for name, c in names:
                want = shapes(c)
                if want:
                    fails += shape_fails(name, dump, want, len(names) == 1)

        def at(level):
            """the programs of all the modules at a level, asked every call"""
            exe = progs[level]
            if exe is None:
                return []
            return [(exe, level, name, e, a, x, len(names) == 1, {})
                    for name, c in names for e, a, x in calls(c, level.split()[0])]

        runs = at("-O2")
        # a module's own flag sets, each a program of the module alone, and a
        # component's levels
        for (name, c), wasm in cores + components:
            own = [(" ".join(flags), flags) for flags in flag_sets(c)]
            if (name, c) not in names:
                own += [(level, level.split()[:1]) for level in LEVELS + [CHECKED]]
            if testcache.REFS_ONLY:
                ask(runs)
                if done():
                    return fails
                runs = []
            for n, (label, flags) in enumerate(own):
                exe = hostbuild.exe(os.path.join(tmp, "%s.flags%d" % (name, n)))
                env, opts, sets = (env_of(label), flags, {}) if label == CHECKED else settings(flags)
                r = subprocess.run([warmc] + opts + target + ["-o", exe, wasm],
                                   capture_output=True, text=True, timeout=120, env=env)
                if r.returncode:
                    fails.append("%s %s: warmc: %s" % (name, label, r.stderr.strip()[:300]))
                    continue
                runs += [(exe, label, name, e, a, x, True, sets)
                         for e, a, x in calls(c, level_of(flags))]
        if testcache.REFS_ONLY:
            ask(runs)
            if done():
                return fails
            runs = []
            make(others)
        for level in others:
            runs += at(level)
        ask(runs)
    return fails


def main():
    root = os.path.dirname(HERE)
    os.chdir(root)
    build = os.environ.get("BUILD", "build")
    warmc = os.path.join(build, "warmc")
    target = gen_gosp.target_flags(build)
    run = os.environ.get("WARMC_RUN", "").split()
    cases = sorted(glob.glob(os.path.join("test", "cases_opt", "*.wat")))
    # the modules named alone, for a mutant's run, which what the others say
    # is not to kill
    names = sys.argv[1:]
    if names:
        have = {os.path.splitext(os.path.basename(c))[0] for c in cases}
        if set(names) - have:
            print("FAIL[optcases]: no test/cases_opt/%s.wat" % sorted(set(names) - have)[0])
            return 1
        cases = [c for c in cases if os.path.splitext(os.path.basename(c))[0] in names]
    fails = []
    with tempfile.TemporaryDirectory() as tmp:
        fails = check_all(cases, build, warmc, target, run, tmp)
    for f in fails:
        print("FAIL[optcases]: %s" % f)
    if not fails:
        print("optcases: %d modules the optimiser once compiled wrong give their answers at %s and %s"
              % (len(cases), ", ".join(LEVELS), CHECKED))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())

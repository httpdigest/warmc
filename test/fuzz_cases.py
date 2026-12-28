"""The case modules with a few instructions changed, each optimisation level
against -O0.

test/cases_opt has a module for most of the faults the optimiser has had,
made so that one pass has its work to do and what must not be touched stands
beside it.  A random program seldom comes near any of that.  The modules here
are those and test/cases', printed by wasm-tools and changed in one to forty
places of a few functions: a constant, an operator for another of its type, a
load or store for a narrower one, a local for another, an offset, a test
turned round, an operation more or one less, a call of another function.
What a pass took for granted of the module holds in most of its neighbours,
and in some it only seems to.

A module is called as its case's run lines call it, now and then with other
arguments, or each export once where a case has none; a few calls make a
process, which goes on after a trap.  What they answer must be what -O0 has,
whichever traps too, and with -fexact-trap what follows a trap; without it
the state after one is not specified, so a process counts up to its first.
A NaN's sign and payload are left open, and so all NaNs are one.  With
--wasmtime, -O0 itself is held against wasmtime.  A change can leave a loop
without an end: what does not end at -O0 is not called again.  The compiler
checks its own work throughout, half of the modules compile for the other
processor, too, and a third go through the JIT's runner where `make jit` has
made it (fuzzrun.py).

A failure prints its seed and leaves the module in --out with its calls at
the top; the same seed makes the same module of the same case.  This is a
soak tool like test/fuzz.py, not part of `make check`.

Usage: fuzz_cases.py [--seed N] [--count N] [--jobs N] [--case NAME]
                     [--build DIR] [--out DIR] [--wasmtime]
"""
import functools
import glob
import os
import random
import re
import struct
import subprocess
import sys

import fuzzrun
import hostbuild
import run_combos
from fuzzrun import Wrong, some_off

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = hostbuild.exe(os.path.join(os.environ.get("BUILD", os.path.join(hostbuild.ROOT, "build")), "tools", "bin", "wasm-tools"))
FILES = {os.path.basename(p)[:-4]: p for d in ("cases", "cases_opt") for p in glob.glob(os.path.join(HERE, d, "*.wat"))
         if os.path.getsize(p) < 600000}
# (a stack that a changed number starts at 0 is left without the trap of its first store)
EXACT_O3 = "-O3 -fno-fma -fno-float-reassoc -fno-addr-nowrap -fno-dead-frames"
RUN_LINE = re.compile(r"^;; run(?: -O[0-3])?: (\S+)((?: \S+)*) => ", re.M)
# a case that says it is of Go's compiler, whose ways an optimiser may rely on, and a changed one need not keep
OF_GO = re.compile(r'^ *\(@custom "go:buildid"', re.M)
CALLS = ";; calls: "
LOOPS = .07             # seconds of CPU after which a process at -O0 is taken for one without an end
# an engine running out of what it may use, which another need not
LIMITS = ("GC heap out of memory", "allocation size too large", "allocation failed", "call stack exhausted")
NUMBERS = ("i32", "i64", "f32", "f64")

# ---- what stands for what

INTS = (0, 1, -1, 2, 3, 4, 7, 8, 15, 16, 31, 32, 33, 63, 64, 100, 127, 128, 255, 256, 32767, 32768, 65535, 65536,
        0x7fffffff, -0x80000000, -2, -128, -32768)
LONGS = INTS + (0xffffffff, 1 << 32, 1 << 62, 0x7fffffffffffffff, -1 << 63, -0xffffffff)
FLOATS = ("0", "-0", "1", "-1", "0.5", "2", "1.5", "nan", "inf", "-inf", "0x1p-149", "1e10", "255", "-128.5",
          "4294967296", "2147483647", "16777217", "-2147483648")
IBIN = "add sub mul and or xor shl shr_s shr_u rotl rotr".split()
ICMP = "eq ne lt_s lt_u gt_s gt_u le_s le_u ge_s ge_u".split()
FBIN = "add sub mul div min max copysign".split()
FUNA = "abs neg ceil floor trunc nearest sqrt".split()
OPS = {"i32": (IBIN, ICMP, ["div_s", "div_u", "rem_s", "rem_u"], "clz ctz popcnt extend8_s extend16_s".split()),
       "i64": (IBIN, ICMP, ["div_s", "div_u", "rem_s", "rem_u"], "clz ctz popcnt extend8_s extend16_s extend32_s".split()),
       "f32": (FBIN, "eq ne lt gt le ge".split(), FUNA), "f64": (FBIN, "eq ne lt gt le ge".split(), FUNA),
       "v128": ("and or xor andnot".split(),),
       "i8x16": ("add sub add_sat_s add_sat_u sub_sat_s sub_sat_u min_s min_u max_s max_u avgr_u".split(), ICMP),
       "i16x8": ("add sub mul add_sat_s add_sat_u sub_sat_s sub_sat_u min_s min_u max_s max_u avgr_u".split(), ICMP),
       "i32x4": ("add sub mul min_s min_u max_s max_u".split(), ICMP), "i64x2": (["add", "sub", "mul"], ["eq", "ne", "lt_s", "gt_s"]),
       "f32x4": ("add sub mul div min max pmin pmax".split(),), "f64x2": ("add sub mul div min max pmin pmax".split(),)}
KIN = {}                # an instruction -> those that take and give the same
for t, groups in OPS.items():
    for g in groups + ((("shl", "shr_s", "shr_u"),) if t[0] == "i" and "x" in t else ()):
        KIN.update(("%s.%s" % (t, o), ["%s.%s" % (t, x) for x in g]) for o in g)
for g in ("i64.extend_i32_s i64.extend_i32_u", "i32.load i32.load8_s i32.load8_u i32.load16_s i32.load16_u",
          "i64.load i64.load8_s i64.load8_u i64.load16_s i64.load16_u i64.load32_s i64.load32_u",
          "i32.store i32.store8 i32.store16", "i64.store i64.store8 i64.store16 i64.store32", "array.get_s array.get_u",
          "struct.get_s struct.get_u", "i31.get_s i31.get_u"):
    KIN.update((o, g.split()) for o in g.split())
for t in ("i32", "i64"):
    for f in ("f32", "f64"):
        for a, b in (("%s.convert_%s_" % (f, t),) * 2, ("%s.trunc_sat_%s_" % (t, f),) * 2, ("%s.trunc_%s_" % (t, f),) * 2):
            KIN.update((a + o, [a + "s", b + "u"]) for o in "su")
GIVES = {"i64.extend_i32_s": "i64", "i64.extend_i32_u": "i64", "i32.wrap_i64": "i32", "array.len": "i32", "ref.is_null": "i32"}
for t in NUMBERS:       # the type of what an instruction gives, where its name says it
    GIVES.update(("%s.%s" % (t, o), "i32" if o in OPS[t][1] else t) for g in OPS[t] for o in g)
    GIVES.update({t + ".const": t, t + ".load": t})


class Function:
    """one of the printed module: its name or number, the number of its type,
    [(local, type)], parameters, results, and its instructions, lines
    first..end"""

    def __init__(self, lines, first, end):
        head, k = lines[first], first + 1
        while k < end and lines[k].lstrip().startswith("(local "):
            head += " " + lines[k].strip()
            k += 1
        self.first, self.end = k, end
        m = re.match(r"  \(func (\$\S+)?(?: ?\(;(\d+);\))?", head)
        self.names = [x for x in m.groups() if x]
        m = re.search(r"\(type (\S+)\)", head)
        self.type, self.locals, self.params, self.results = m and m[1], [], [], []
        for m in re.finditer(r"\((param|local|result) ((?:[^()]|\([^()]*\))*)\)", head):
            name, types = None, m[2].strip()
            if types[0] == "$":
                name, types = types.split(None, 1)
            for t in re.findall(r"\([^()]*\)|\S+", types):
                if m[1] != "result":
                    self.locals.append((name or str(len(self.locals)), t))
                if m[1] != "local":
                    (self.params if m[1] == "param" else self.results).append(t)


@functools.lru_cache(None)
def case(name):
    """a case's module: (its lines as wasm-tools prints them, its functions,
    {export: function}, the calls of its run lines), or None where it does
    not print, is a component, passes for Go's or wants something of a host"""
    with open(FILES[name]) as fh:
        text = fh.read()
    q = subprocess.run([TOOL, "print", FILES[name]], capture_output=True, text=True)
    lines = q.stdout.split("\n")
    if q.returncode or not lines[0].startswith("(module") or OF_GO.search(text) or \
            any(l.startswith("  (import ") for l in lines):
        return None
    at = [i for i, l in enumerate(lines) if l.startswith("  (func ")]
    fs = [Function(lines, i, next(j for j in range(i + 1, len(lines)) if lines[j].startswith("  (") or lines[j][:1] == ")"))
          for i in at]
    named = {n: f for f in fs for n in f.names}
    ex = dict(m.groups() for m in re.finditer(r'^  \(export "([^"\\ -][^"\\ ]*)" \(func (\S+?)\)\)', q.stdout, re.M))
    ex = {e: named[n] for e, n in ex.items() if n in named and all(p in NUMBERS for p in named[n].params)}
    runs = [(m[1], m[2].split()) for m in RUN_LINE.finditer(text)]
    runs = [(e, a) for e, a in runs if e in ex and len(a) == len(ex[e].params)]
    return lines, fs, ex, runs or [(e, []) for e in ex if not ex[e].params] or [(e, [None] * len(ex[e].params)) for e in ex]


# ---- one change

def number(r, v, t):
    bits = int(t[1:])
    v = r.choice((v + 1, v - 1, v * 2, v >> 1, -v, ~v, v ^ 1 << r.randrange(bits)) + tuple(r.sample(INTS if bits == 32 else LONGS, 5)))
    v &= (1 << bits) - 1
    return "%s.const %d" % (t, v - (1 << bits) if v >> bits - 1 else v)


def change(r, lines, fs, f):
    """(a line of f, what stands there now), or None: not every line has a
    change"""
    i = r.randrange(f.first, f.end)
    s = lines[i]
    w = s.split()
    if not w or s.count(")") > s.count("("):    # (the last of the function closes it)
        return None
    op, pad = w[0], s[:len(s) - len(s.lstrip())]
    local = next((t for n, t in f.locals if op[:6] == "local." and n == w[1]), None)
    how = r.random()
    if op[4:] == "const" or op[3:] == ".const":
        t = op[:3]
        if how < .8:
            return i, [pad + (number(r, int(w[1], 0), t) if t[0] == "i" else "%s %s" % (op, r.choice(FLOATS)))]
    elif local and how < .5:
        others = [n for n, t in f.locals if t == local and n != w[1]]
        return (i, [pad + "%s %s" % (op, r.choice(others))]) if others else None
    elif op in ("br_if", "if", "select"):
        return (i, [pad + "i32.eqz", s]) if how < .5 else None
    elif "offset=" in s and how < .3:
        step = r.choice((1, -1, 4, -4, 8, -8, 16, 65536))
        return i, [re.sub(r"offset=(\d+)", lambda m: "offset=%d" % max(0, int(m[1]) + step), s)]
    elif op == "call" and how < .5:
        me = next((g for g in fs if w[1] in g.names), None)
        others = [g.names[0] for g in fs if me and g is not me and g.type == me.type]
        return (i, [pad + "call " + r.choice(others)]) if others else None
    elif op in KIN and how < .7:
        t = op.split(".")[0]
        if t in NUMBERS and op[len(t) + 1:] in OPS[t][-1] and how < .2:
            return i, []                        # one that takes what it gives, gone
        return i, [s.replace(op, r.choice(KIN[op]), 1)]
    t = GIVES.get(op) or (local if op != "local.set" else None)
    if t not in NUMBERS:
        return None
    if t[0] == "f":                             # one more
        more = [["%s.%s" % (t, r.choice(FUNA))], ["%s.const %s" % (t, r.choice(FLOATS)), "%s.%s" % (t, r.choice(FBIN))]]
    else:
        k = number(r, 0, t)
        more = [["%s.%s" % (t, r.choice(OPS[t][3]))], [k, "%s.%s" % (t, r.choice(IBIN))], [k, "%s.%s" % (t, r.choice(IBIN))],
                [k, "%s.%s" % (t, r.choice(ICMP))] + ["i64.extend_i32_u"] * (t == "i64")]
    return i, [s] + [pad + x for x in r.choice(more)]


# ---- a module and its calls

def argument(r, t, given):
    if given is not None and r.random() < .85:
        return given
    if t[0] == "i":
        return str(r.choice(INTS if t == "i32" else LONGS))
    x = r.choice((0.0, -0.0, 1.0, -1.5, 1e10, 3.25, float("nan"), float("inf"), 255.5))
    return "0x%x" % int.from_bytes(struct.pack(">f" if t == "f32" else ">d", x), "big")


def make(seed, name):
    """the module as text, its processes' calls ahead of it, or None where no
    try is valid"""
    r = random.Random(seed)
    c = None
    while not c:
        name_ = name if name != "all" else r.choice(sorted(FILES))
        c = case(name_)
        if not c and name != "all":
            return None
    lines, fs, ex, runs = c
    for _ in range(4):
        new, some = list(lines), r.sample(fs, min(len(fs), r.choice((1, 2, 4, 8, 30))))
        want, did = r.choice((1, 2, 4, 8, 16, 40)), {}
        for _ in range(want * 12):
            f = r.choice(some)
            x = change(r, lines, fs, f) if f.first < f.end else None
            if x and len(did) < want:
                did.setdefault(*x)
        for i in sorted(did, reverse=True):
            new[i:i + 1] = did[i]
        text = "\n".join(new)
        if subprocess.run([TOOL, "validate", "--features", "all", "-"], input=text.encode(), capture_output=True).returncode == 0:
            break
    else:
        return None
    # what was changed is called, and forty others of a long list
    pick = set(r.sample(range(len(runs)), min(len(runs), 40)))
    runs = [x for i, x in enumerate(runs) if i in pick or ex[x[0]] in some][:120]
    calls = [" ".join([e] + [argument(r, t, g) for t, g in zip(ex[e].params, a)]) for e, a in runs]
    n = r.choice((3, 8, 15))
    return ";; %s\n" % name_ + "".join("%s%s\n" % (CALLS, " -- ".join(calls[i:i + n])) for i in range(0, len(calls), n)) + text


# ---- what comes out

NAN = re.compile(r"f32:0x[7f]f(?:[89a-f][0-9a-f]{5})(?<!800000)|f64:0x[7f]ff(?:[0-9a-f]{13})(?<!0000000000000)")


def constant(t, bits):
    if t[0] == "i":
        return "(%s.const %d)" % (t, bits)
    size = 4 if t == "f32" else 8
    x = struct.unpack(">f" if size == 4 else ">d", bits.to_bytes(size, "big"))[0]
    if x != x:
        return "(%s.const %snan:0x%x)" % (t, "-" * (bits >> 8 * size - 1), bits & (1 << (23 if size == 4 else 52)) - 1)
    return "(%s.const %s)" % (t, str(x) if x in (float("inf"), float("-inf")) else x.hex())


def result(token):
    """a printed value as wast has it, or None: any will do"""
    t, v = token.split(":", 1)
    if NAN.fullmatch(token):
        return "(%s.const nan:arithmetic)" % t if int(v, 16) >> (22 if t == "f32" else 51) & 1 else None
    return constant(t, int(v, 0)) if t in NUMBERS else None


class Cases(fuzzrun.Runner):
    name, option, families = "cases", "case", tuple(sorted(FILES))

    @staticmethod
    def text(seed, family):
        return make(seed, family) or ""

    @staticmethod
    def lines(q):
        """what a run printed, a reference where it is not null by that alone"""
        out = re.sub(r"ref:0x0*[1-9a-f][0-9a-f]*", "ref:some", q.stdout).split("\n") if q else ["no end"]
        return [NAN.sub(lambda m: m[0][:4] + "nan", l) for l in out if l]

    def against_wasmtime(self, text, runs, wast):
        sig = case(text.split()[1])[2]
        w = [re.sub(r"\(module(?: \$\S+)?", "(module definition $M", text, count=1)]
        for i, (calls, out) in enumerate(runs):
            w.append("(module instance $I%d $M)" % i)
            for c, o in zip(calls, out):
                e, *a = c.split()
                inv = '(invoke $I%d "%s" %s)' % (i, e, " ".join(
                    constant(t, int(x, 0) & (1 << int(t[1:])) - 1) for t, x in zip(sig[e].params, a)))
                res = [result(x) if ":" in x else None for x in o.split()]
                w.append("(assert_exception %s)" % inv if "uncaught exception" in o else
                         '(assert_trap %s "")' % inv if o.startswith("trap: ") else
                         inv if None in res or len(res) != len(sig[e].results) else
                         "(assert_return %s %s)" % (inv, " ".join(res)))
        with open(wast, "w") as fh:
            fh.write("\n".join(w) + "\n")
        q = self.wasmtime(["wast", "-W", "gc=y,function-references=y,exceptions=y,multi-memory=y,memory64=y,tail-call=y,"
                           "extended-const=y,relaxed-simd=y", wast])
        # an instruction of relaxed SIMD answers as each engine likes, and each has its own idea of how far to grow
        if q and q.returncode and not re.search(r"relaxed|(table|memory)\.grow", text) and not any(x in q.stderr for x in LIMITS):
            raise Wrong("-O0 is not wasmtime's", q.stderr.strip()[:600])

    def check(self, seed, text, wat, exe):
        if not text:
            return 0, 0
        r = random.Random(seed ^ 0x5a5a)
        self.compile(wat, exe, "-O0 -fexact-trap")
        runs, dead = [], set()
        for l in text.split("\n"):
            calls = [c for c in l[len(CALLS):].split(" -- ") if c.split()[0] not in dead] if l.startswith(CALLS) else []
            if not calls:
                continue
            q = self.run([exe, "--catch"] + " -- ".join(calls).split(), stderr=subprocess.STDOUT, limit=LOOPS)
            if not q:
                dead.update(c.split()[0] for c in calls)
            elif not any("trap: " + x in q.stdout for x in LIMITS):
                runs.append((calls, q))
        if self.a.wasmtime:
            self.against_wasmtime(text, [(c, q.stdout.split("\n")) for c, q in runs], wat + ".wast")
        objects = "(struct " in text or "(array " in text
        stress = {"WARMC_GC_STRESS": "1", "WARMC_GC_VERIFY": "1"}
        for flags, check, gc in (("-O2", False, objects and r.random() < .3), ("-O2 -fexact-trap", False, False),
                                 (r.choice(("-O1", EXACT_O3, EXACT_O3)), objects and r.random() < .5, False),
                                 ("-O2 " + some_off(r, run_combos.PASSES), objects and r.random() < .5, False)):
            self.compile(wat, exe, flags, check)
            if seed % 2:
                self.other(wat, exe, flags)
            at = " ".join([flags] + ["WARMC_CHECK_TYPES=1"] * check + ["%s=%s" % x for x in stress.items()] * gc)
            for calls, q in runs:
                if "-fexact-trap" not in flags:
                    calls = self.before_and_at_trap(calls, q)
                got = self.run([exe, "--catch"] + " -- ".join(calls).split(), stress if gc else {}, stderr=subprocess.STDOUT)
                # a cycle at each of the objects a changed length asks for may take minutes
                if got or not gc:
                    self.same(at, calls, q, got, "-fexact-trap" in flags)
        if self.warmrun and seed % 3 == 0:
            flags = r.choice(("-O2", "-O2 -fexact-trap", EXACT_O3, "-O1", "-O0"))
            for calls, q in runs[:3]:
                self.same(flags + " in the JIT", calls, q, self.jit(wat, flags, " -- ".join(calls).split()), False)
        return sum(len(c) for c, _ in runs), sum(l.startswith("trap") for _, q in runs for l in q.stdout.split("\n"))

    @staticmethod
    def before_and_at_trap(calls, q):
        """a run's calls up to the first that traps: without -fexact-trap it may leave behind anything, with which the
        next ones need not even end"""
        return calls[:next((i + 1 for i, l in enumerate(q.stdout.split("\n")) if l.startswith("trap")), len(calls))]

    def same(self, at, calls, ref, q, whole):
        """that a run printed what -O0's did, up to its first trap or whole"""
        want, got = self.lines(ref), self.lines(q)
        if any("trap: " + x in l for l in got for x in LIMITS):
            return
        if not whole:
            n = next((i + 1 for i, l in enumerate(want) if l.startswith("trap")), len(want))
            want, got = want[:n], got[:n]
        if got != want:
            i = next((i for i, (x, y) in enumerate(zip(got, want)) if x != y), min(len(got), len(want)))
            raise Wrong("wrong at " + at, "call %d of %s: %s, -O0 %s" % (
                i, " -- ".join(calls), got[i] if i < len(got) else "nothing", want[i] if i < len(want) else "nothing"))


if __name__ == "__main__":
    if not os.path.exists(TOOL):
        sys.exit("fuzz_cases: wasm-tools not built (run `make wasm-tools`)")
    sys.exit(fuzzrun.main(Cases, __doc__))

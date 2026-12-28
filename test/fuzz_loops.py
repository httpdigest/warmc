"""Random loops over memory and arrays, each optimisation level against -O0.

test/fuzz.py makes few loops that read and write arrays, and no program that
traps; test/fuzz_gc.py makes objects.  The passes that rewrite loops see most
of their work here: the vectoriser, stores to neighbours made one store,
bounds checks moved out of a loop or put into a second version of it,
unrolling, rotation, one choice made of a branch, addresses folded into the
instruction.  A module is made of

  * a kind: whole numbers of every width in one linear memory (now and then
    two memories, or one with 64-bit addresses), f32 or f64 alone in it, or
    GC arrays of i8, i16, i32, i64, f32, f64 and of references to boxes, held
    in globals, in the fields of one object, in locals -- where two names
    may stand for one array, or one for none -- made by the function itself
    or handed to it;
  * two to four functions of (n, k), each a loop -- counted up or down, by
    one or more, compared signed or not, tested at the top or the bottom or
    at the bottom alone, wherever the bound lies, or going on until the end
    is met, past which a few of them start, a fixed number of times, to the
    end of an array, a pointer in place of the counter, a second counter
    beside it, a counter of 64 bits whose addresses are wrapped, one loop in
    another -- a search and nothing else, or a run of neighbouring stores.
    What a loop does is a few of: a store of a random expression, a
    reduction, a value that ifs change -- the best so far and its place, a
    count, a sum of what they pick, one if in another -- a value carried to
    the next round, a store or an exit on a condition, or one of the shapes
    compilers know by name: copies up and down with overlap, saturating and
    widening arithmetic, sums of differences, searches, table lookups,
    interleaving, records of two to four fields, pairs read and written in any
    order, prefix sums, stores under a mask, constants of sixteen bytes picked
    by a test and stored.
    Half of the functions on whole numbers are plain: one element type, and
    only what vectors can do.  Some leave early by their counter, as a
    bounds check does, at the top of the round or behind some of its work,
    some loops over references only move them, and some functions have a
    handler around their loops, or one in them, for a call that throws in
    some round;
  * accesses that leave the memory or the array at some round, in a share of
    them;
  * `state`, a hash of all there is in memory, arrays and globals; it puts
    new boxes in the place of some, too, which is garbage for the collector.

Each function is called with several (n, k), `state` after each, many calls
in one process.  What the calls answer, and the state, must be what -O0 has;
and where one traps, which trap, and with -fexact-trap the state after it.
Without that flag the state after a trap is not specified, so a run counts up
to its first.  With --wasmtime, -O0 itself is held against wasmtime, the
state after traps included.  The compiler checks its own work throughout
(fuzzrun.py's VERIFY), half of the programs over arrays test what it took for
granted, and half of the modules compile for the other processor, too.  What
moves references makes all its calls twenty times over once more, beside a
collector that begins a cycle at every kilobyte; and where `make jit` has
made it, a third of the modules go through the JIT's runner.

The specification leaves a NaN's sign and payload open.  Memory that holds
floats is therefore never read as whole numbers, and `state` takes every NaN
for one.

A failure prints its seed and leaves the module in --out; the same seed makes
the same module.  This is a soak tool like test/fuzz.py, not part of `make
check`.

Usage: fuzz_loops.py [--seed N] [--count N] [--jobs N] [--kind all|int|f32|f64|gc]
                     [--build DIR] [--out DIR] [--wasmtime]
"""
import random
import subprocess
import sys

import fuzzrun
from fuzzrun import Wrong, some_off

PAGE = 65536

# passes a level may be run without, one to three at a time: those that work
# on loops and on memory, and those that make the shapes these see
OFF = ("fold dce cse licm branch thread nodesplit key-split mem bce strength inline reassoc "
       "rotate addroff memptr align guard-pages split vectorize edge-tests ldcomb gloop "
       "loopclose cpool gssa small-loop-align barelide merge reach prune unroll ifconv mulwide "
       "cmp-sink test-chain way-split arr-bias").split()
# what -O3 adds that may change an answer (fma, sums in another order) or
# take an address that wraps round for one that does not
EXACT_O3 = "-O3 -fno-fma -fno-float-reassoc -fno-addr-nowrap"

# storage kinds: (type of the value, bytes, load, store, array type)
ELEMS = {
    "i8s": ("i32", 1, "i32.load8_s", "i32.store8", "b"),
    "i8u": ("i32", 1, "i32.load8_u", "i32.store8", "b"),
    "i16s": ("i32", 2, "i32.load16_s", "i32.store16", "h"),
    "i16u": ("i32", 2, "i32.load16_u", "i32.store16", "h"),
    "i32": ("i32", 4, "i32.load", "i32.store", "w"),
    "i64": ("i64", 8, "i64.load", "i64.store", "l"),
    "l8u": ("i64", 1, "i64.load8_u", "i64.store8", None),
    "l16s": ("i64", 2, "i64.load16_s", "i64.store16", None),
    "l32s": ("i64", 4, "i64.load32_s", "i64.store32", None),
    "l32u": ("i64", 4, "i64.load32_u", "i64.store32", None),
    "f32": ("f32", 4, "f32.load", "f32.store", "f"),
    "f64": ("f64", 8, "f64.load", "f64.store", "d"),
}
INTS = ("i8s", "i8u", "i16s", "i16u", "i32", "i32", "i64", "l8u", "l16s", "l32s", "l32u")
LONG = "(i32.wrap_i64 (local.get $i))"          # the number of a round that an i64 counts


def wide(s):
    """an index in terms of LONG with all of it in 64 bits: one that is put
    together in 32 and then extended may have wrapped, for all the compiler
    knows, and no loop with such an address becomes vectors"""
    op, _, rest = s[1:-1].partition(" ")
    if op == "i32.wrap_i64":
        return rest
    if op == "i32.const":
        return "(i64.const %s)" % rest
    if op not in ("i32.add", "i32.sub", "i32.mul", "i32.shl"):
        return "(i64.extend_i32_u %s)" % s
    depth = 0
    for i, c in enumerate(rest):                # the first operand's end
        depth += (c == "(") - (c == ")")
        if not depth:
            return "(i64.%s %s %s)" % (op[4:], wide(rest[:i + 1]), wide(rest[i + 2:]))
ARRS = ("i8s", "i8u", "i16s", "i16u", "i32", "i32", "i64", "f32", "f64")
CONST = {
    "i32": (0, 1, 2, 3, 5, 7, 8, 15, 16, 31, 100, 127, 128, 255, 256, 1000, 32767, 32768, 65535,
            0x7fffffff, -1, -2, -5, -128, -129, -32768, -0x80000000, 0x01010101, 0x55555555),
    "i64": (0, 1, 2, 3, 7, 10, 63, 127, 255, 256, 65535, 0xffffffff, 0x100000000, -1, -3, -128,
            0x7fffffffffffffff, -0x8000000000000000, 0x0101010101010101),
    "f32": ("0", "-0", "1", "-1", "0.5", "2", "3.25", "-7.5", "0.1", "1e10", "1e-3", "255", "inf"),
    "f64": ("0", "-0", "1", "-1", "0.5", "2", "3.25", "-7.5", "0.1", "1e100", "1e-3", "255", "inf"),
}


class Module:
    def __init__(self, r, kind="all"):
        self.r = r
        self.kind = r.choice(("int", "int", "int", "f32", "f64", "gc", "gc")) if kind == "all" else kind
        self.gc = self.kind == "gc"
        self.mem64 = self.kind == "int" and r.random() < .12
        self.mems = 2 if self.kind == "int" and not self.mem64 and r.random() < .15 else 1
        self.bad = r.choice((0, 0, .1, .3))     # how often an access may leave what it reads
        self.floaty = r.choice((0, 0, .1, .3))  # in a module of whole numbers
        # GC arrays: type letter and number -> length
        self.arrs = {}
        # functions that compare a counter with n unsigned: -1 is four
        # billion rounds
        self.unsigned = set()
        self.steps = 1                          # how often a loop may step by more than one
        self.turn = None                        # (start, step) of a loop that steps by a power of two
        self.long = False                       # the loop's counter is an i64
        self.whole = False                      # and what a 64-bit memory is asked for reckoned from it in 64 bits
        self.throws = False                     # a function has a handler
        self.pokes = False                      # a loop calls what writes
        self.lists = False                      # an object holds the arrays
        self.many = r.random() < .15            # hundreds of rounds: vectors four at a time, again and again

    def p(self, q):
        return self.r.random() < q

    def length(self):
        return self.r.randrange(310, 600) if self.many else self.r.randrange(90, 130)

    def lit(self, t, v=None):
        return "(%s.const %s)" % (t, self.r.choice(CONST[t]) if v is None else v)

    # ---- where an access goes

    def place(self, f, load, e=None):
        """an array or a stretch of memory the function f reads or writes, of
        elements e if it matters: a dict that elem and put take"""
        r = self.r
        if self.gc:
            e = e or f["plain"] or (r.choice(ARRS + ("ref",) * 2) if self.p(.7) or not f["types"] else r.choice(f["types"]))
            f["types"].append(e)
            a = ("r" if e == "ref" else ELEMS[e][4]) + str(r.randrange(2))
            if a not in self.arrs:
                self.arrs[a] = r.choice((0, 1, 5, 16, 33, 64)) if self.p(self.bad) else self.length()
            how = r.random()
            v = "(global.get $%s)" % a          # read again in every round
            if how < .8:
                v = "(local.get $%s)" % a
                if a not in f["init"]:
                    f["init"][a] = "(local.set $%s %s)" % (a, self.held(a))
                    f["locals"][a] = "(ref null $%s)" % a[0]
                    if self.p(f["sure"]):       # never none: the function ends here where it is
                        f["init"][a] = "(local.set $%s (ref.as_non_null %s))" % (a, self.held(a))
                        f["locals"][a] = "(ref $%s)" % a[0]
            elif how < .92:
                v = "(struct.get $list $%s %s)" % (a, self.list(f))
            return {"e": e, "arr": a, "v": v}
        turn = self.turn if self.p(.5) else None
        if self.kind == "int":
            e = f["plain"] or (r.choice(INTS) if self.p(.1 if turn else .6) or not f["types"] else r.choice(f["types"]))
        else:
            e = self.kind
        f["types"].append(e)
        size = ELEMS[e][1]
        if self.p(self.bad):                    # some rounds before the end of the memory
            base = PAGE - size * r.choice((0, 1, 2, 7, 16, 31, 40, 64))
        elif self.p(.1):
            base = 0                            # an index under it is far beyond the end
        else:
            base = 1024 * r.randrange(1, 40) + size * r.choice((0, 0, 0, 1, 2, 3))
        if self.kind == "int" and self.p(.15):
            base += r.randrange(size)
        if f["bases"] and self.p(.8 if turn else .35):      # near another one: they overlap
            base = max(0, r.choice(f["bases"]) + size * r.randrange(-5, 6))
            if self.kind != "int":
                base -= base % size
        f["bases"].append(base)
        m = {"e": e, "base": base, "mem": r.randrange(self.mems), "how": r.choice("cccopk"), "turn": turn}
        if m["how"] in "pk":
            # the base in a local: a number, or one that k moves, which is
            # what the compiler cannot tell
            m["l"] = "p%d" % len(f["locals"])
            f["locals"][m["l"]] = "i64" if self.mem64 else "i32"
            b = "(i32.const %d)" % base
            if m["how"] == "k":
                b = "(i32.add %s (i32.mul (i32.and (local.get $k) (i32.const %d)) (i32.const %d)))" % (
                    b, r.choice((1, 3, 7, 15)), size)
            if self.mem64:
                b = "(i64.extend_i32_u %s)" % b
            f["init"][m["l"]] = "(local.set $%s %s)" % (m["l"], b)
        return m

    def held(self, a):
        """the array a function calls a: a's own, a new one, or for some k the
        other one of the type, which has a name of its own there too, or none"""
        r = self.r
        w = r.random()
        if w < .1:
            n = "(i32.const %d)" % self.length() if self.p(.6) else "(i32.and (local.get $n) (i32.const 511))"
            return "(array.new_default $%s %s)" % (a[0], n)
        if w < .7:
            return "(global.get $%s)" % a
        b = a[0] + "10"[int(a[1])]
        if w < .95:
            self.arrs.setdefault(b, self.length())
        return "(select (result (ref null $%s)) (global.get $%s) %s (i32.and (local.get $k) (i32.const %d)))" % (
            a[0], a, "(global.get $%s)" % b if w < .95 else "(ref.null $%s)" % a[0], r.choice((1, 2, 4, 8)))

    def list(self, f):
        """the object that holds every array and a number of elements"""
        self.lists = True
        if self.p(.3):
            return "(global.get $list)"
        f["init"]["list"] = "(local.set $list (global.get $list))"
        f["locals"]["list"] = "(ref null $list)"
        return "(local.get $list)"

    def index(self, f, wild=True):
        """an element's number in this round, as (text of an i32, constant to add)"""
        r = self.r
        i = f["i"]
        if f["beside"] and wild and self.p(.4):
            i = f["beside"]
        if i == LONG and wild and self.p(.12):
            i = "(i32.wrap_i64 (i64.add (local.get $i) (i64.extend_i32_%s (i32.and (local.get $k) (i32.const 15)))))" % (
                r.choice("su"))
        if f["plain"]:
            return i, r.choice((0,) * 14 + (1, 2, -1, 4)) if wild else 0
        c = r.choice((0, 0, 0, 0, 0, 1, 1, 2, 3, 4, 7, -1, -1, -2)) if wild else 0
        w = r.random() if wild else 0
        if w < .8:
            return i, c
        if w < .86:
            return "(i32.sub (i32.sub (local.get $n) (i32.const 1)) %s)" % i, 0
        if w < .92:
            s = r.choice((2, 3, 4))
            return ("(i32.shl %s (i32.const %d))" % (i, s // 2) if s != 3 else "(i32.mul %s (i32.const 3))" % i,
                    r.randrange(s))
        if w < .95:
            return "(i32.and %s (i32.const %d))" % (i, r.choice((1, 3, 7, 15))), 0
        if w < .96:
            return "(i32.mul %s (i32.const %d))" % (i, r.choice((1 << 28, 1 << 30, (1 << 28) + 1, -1 << 31, 0xffffffff))), c
        return "(i32.and (local.get $k) (i32.const 15))", c

    def where(self, m, ix):
        """the operands of an access to element ix of the place m"""
        i, c = ix
        r = self.r
        if "arr" in m:
            if c and i == LONG and self.p(.5):
                i = "(i32.wrap_i64 (i64.add (local.get $i) (i64.const %d)))" % c
            elif c:
                i = "(i32.add %s (i32.const %d))" % (i, c) if c > 0 or self.p(.5) else \
                    "(i32.sub %s (i32.const %d))" % (i, -c)
            return "%s %s" % (m["v"], i)
        size = ELEMS[m["e"]][1]
        whole = self.whole and LONG in i
        long = self.long and i == LONG and not self.mem64 and self.p(.5)
        w, ext = ("i64", "(i64.extend_i32_%s %%s)" % r.choice("su")) if self.mem64 else ("i32", "%s")
        off, base = 0, None
        if m["how"] in "pk":
            base = "(local.get $%s)" % m["l"]
        elif m["how"] == "o" or m["base"] + c * size < 0:
            off = m["base"]
        else:
            base = "(%s.const %d)" % (w, m["base"])
        if c > 0 and self.p(.6):
            off += c * size
        elif c:
            if off + c * size >= 0 and off and self.p(.5):
                off += c * size
            elif not long:
                i = "(i32.add %s (i32.const %d))" % (i, c)
        lg = {1: 0, 2: 1, 4: 2, 8: 3}[size]
        if long:                                # the shift before the wrap, or one that leaves nothing for it
            i = "(i64.add (local.get $i) (i64.const %d))" % c if c else "(local.get $i)"
            i = "(i32.wrap_i64 (i64.shl %s (i64.const %d)))" % (i, lg + r.choice((0, 0, 0, 0, 0, 64, 32, 32)))
            lg = 0
        i = wide(i) if whole else ext % i
        if lg:
            i = "(%s.shl %s (%s.const %d))" % (w, i, w, lg) if self.p(.7) else \
                "(%s.mul %s (%s.const %d))" % (w, i, w, size)
        if base:
            i = "(%s.add %s %s)" % ((w, base, i) if self.p(.7) else (w, i, base))
        if m["turn"]:                           # nothing, mod 2^32, but a step of its own to look at
            start, step = m["turn"]
            i = "(i32.add %s (i32.mul (i32.sub (local.get $i) (i32.const %d)) (i32.const %d)))" % (i, start, (1 << 32) // step)
        a = "" if size == 1 or self.p(.6) else " align=%d" % r.choice([x for x in (1, 2, 4, 8) if x <= size])
        return "%s%s%s %s" % ("$m1" if m["mem"] else "", " offset=%d" % off if off else "", a, i)

    def elem(self, m, ix):
        """the element, as a value of ELEMS' type (a reference's number)"""
        e = m["e"]
        if e == "ref":
            return "(struct.get $box $v (array.get $r %s))" % self.where(m, ix)
        if "arr" in m:
            t = ELEMS[e][4]
            return "(array.get%s $%s %s)" % ("_" + e[-1] if t in "bh" else "", t, self.where(m, ix))
        return "(%s %s)" % (ELEMS[e][2], self.where(m, ix))

    def put(self, m, ix, v):
        if m["e"] == "ref":
            return "(array.set $r %s (struct.new $box %s))" % (self.where(m, ix), v)
        if "arr" in m:
            return "(array.set $%s %s %s)" % (ELEMS[m["e"]][4], self.where(m, ix), v)
        return "(%s %s %s)" % (ELEMS[m["e"]][3], self.where(m, ix), v)

    @staticmethod
    def vt(m):
        return "i32" if m["e"] == "ref" else ELEMS[m["e"]][0]

    # ---- expressions

    def conv(self, v, f, t):
        """v of type f as a t"""
        if f == t:
            return v
        su = self.r.choice("su")
        return {
            ("i32", "i64"): "(i64.extend_i32_%s %s)" % (su, v),
            ("i64", "i32"): "(i32.wrap_i64 %s)" % v,
            ("i32", "f32"): "(f32.convert_i32_%s %s)" % (su, v),
            ("i32", "f64"): "(f64.convert_i32_%s %s)" % (su, v),
            ("i64", "f32"): "(f32.convert_i64_%s %s)" % (su, v),
            ("i64", "f64"): "(f64.convert_i64_%s %s)" % (su, v),
            ("f32", "i32"): "(i32.trunc_sat_f32_%s %s)" % (su, v),
            ("f64", "i32"): "(i32.trunc_sat_f64_%s %s)" % (su, v),
            ("f32", "i64"): "(i64.trunc_sat_f32_%s %s)" % (su, v),
            ("f64", "i64"): "(i64.trunc_sat_f64_%s %s)" % (su, v),
            ("f32", "f64"): "(f64.promote_f32 %s)" % v,
            ("f64", "f32"): "(f32.demote_f64 %s)" % v,
        }[f, t]

    def read(self, f, t):
        if f["src"] and self.p(.6):
            m = self.r.choice(f["src"])
        else:
            m = self.place(f, True)
            f["src"].append(m)
        return self.conv(self.elem(m, self.index(f)), self.vt(m), t)

    def leaf(self, f, t):
        w = self.r.random()
        if w < .6:
            return self.read(f, t)
        if w < .78:
            return self.lit(t)
        if w < .88:
            return self.conv("(local.get $k)", "i32", t)
        if w < .95 or not f["carry"]:
            return self.conv(f["i"], "i32", t)
        v, vt = self.r.choice(f["carry"])
        return self.conv("(local.get $%s)" % v, vt, t)

    def cmp(self, t):
        return "%s.%s" % (t, self.r.choice(("eq", "ne", "lt", "gt", "le", "ge") if t[0] == "f" else
                                           ("eq", "ne", "lt_s", "lt_u", "gt_s", "gt_u", "le_s", "le_u",
                                            "ge_s", "ge_u")))

    def cond(self, f, depth):
        t = self.vt(self.r.choice(f["src"])) if f["src"] else self.home(f)
        a = self.expr(f, t, depth)
        return "(%s %s %s)" % (self.cmp(t), a, self.lit(t) if self.p(.5) else self.expr(f, t, depth))

    def clamp(self, f, t, v):
        """v held between two numbers, in the ways compilers write it"""
        lo, hi = self.r.choice(((0, 255), (-128, 127), (0, 65535), (-32768, 32767), (-100, 1000), (0, 1)))
        if t[0] == "f":
            return "(%s.min (%s.max %s %s) %s)" % (t, t, v, self.lit(t, lo), self.lit(t, hi))
        x = f["tmp"](t)
        s = lambda op, k, w: "(select %s %s (%s.%s_s %s %s))" % (self.lit(t, k), w, t, op, w, self.lit(t, k))
        return "(block (result %s) (local.set $%s %s) (local.set $%s %s) %s)" % (
            t, x, v, x, s("lt", lo, "(local.get $%s)" % x), s("gt", hi, "(local.get $%s)" % x))

    def expr(self, f, t, depth):
        r = self.r
        if depth <= 0 or self.p(.12):
            return self.leaf(f, t)
        e = lambda d=1, u=t: self.expr(f, u, depth - d)
        if self.p(.02 if f["plain"] else .12):  # by way of another type
            o = r.choice(("i32", "i64") if not (self.gc or self.kind != "int" or self.p(self.floaty)) else
                         ("i32", "i64", "f32", "f64"))
            return self.conv(e(1, o), o, t)
        if self.p(.12):                         # a choice
            c = r.choice((t, self.home(f)))
            a, b = e(), e()
            if self.p(.5):                      # of the two compared: a minimum or maximum
                x, y = f["tmp"](t), f["tmp"](t)
                gx, gy = "(local.get $%s)" % x, "(local.get $%s)" % y
                v = (gx, gy) if self.p(.5) else (gy, gx)
                return "(block (result %s) (local.set $%s %s) (local.set $%s %s) (select %s %s (%s %s %s)))" % (
                    t, x, a, y, b, *v, self.cmp(t), gx, gy)
            return "(select %s %s (%s %s %s))" % (a, b, self.cmp(c), e(1, c), e(1, c))
        if self.p(.08):
            return self.clamp(f, t, e())
        if t[0] == "f":
            if self.p(.25):
                return "(%s.%s %s)" % (t, r.choice(("abs", "neg", "sqrt", "floor", "ceil", "trunc", "nearest")), e())
            return "(%s.%s %s %s)" % (t, r.choice(("add", "add", "sub", "mul", "mul", "div", "min", "max")), e(), e())
        bits = int(t[1:])
        w = r.random()
        if w < (.01 if f["plain"] else .1):
            return "(%s.%s %s)" % (t, r.choice(("clz", "ctz", "popcnt", "extend8_s", "extend16_s")), e())
        if w < .35:                             # by a number or one the loop does not change
            by = self.lit(t, r.choice((1, 2, 3, 4, 7, 8, 15, 16, 24, bits - 1) * 2 + (0, bits, bits + 1, bits + 7, 2 * bits))) \
                if self.p(.8) else self.conv("(local.get $k)", "i32", t)
            return "(%s.%s %s %s)" % (t, r.choice(("shl", "shr_s", "shr_u", "shr_u", "rotl", "rotr")), e(), by)
        if w < .4 and not f["plain"]:
            return "(%s.%s %s %s)" % (t, r.choice(("div_s", "div_u", "rem_s", "rem_u")), e(),
                                      self.lit(t, r.choice((2, 3, 5, 7, 8, 10, 16, 100, 255, 1000))))
        if w < .45:                             # the mean of two, rounded
            return "(%s.shr_u (%s.add (%s.add %s %s) %s) %s)" % (t, t, t, e(), e(), self.lit(t, 1), self.lit(t, 1))
        b = self.lit(t) if self.p(.25) else e()
        return "(%s.%s %s %s)" % (t, r.choice(("add", "add", "add", "sub", "sub", "mul", "and", "or", "xor")),
                                  e(), b)

    def home(self, f):
        """the type the function works in"""
        return f["home"]

    # ---- what a round does

    def st_store(self, f):
        m = self.place(f, False)
        return [self.put(m, self.index(f), self.expr(f, self.vt(m), self.r.randint(0, 3)))]

    def acc(self, f, t):
        v = "a%d" % len(f["locals"])
        f["locals"][v] = t
        f["out"].append((v, t))
        return v

    def st_reduce(self, f):
        r = self.r
        t = self.home(f) if f["plain"] or self.p(.6) else r.choice(("i32", "i64"))
        v = self.acc(f, t)
        g = "(local.get $%s)" % v
        x = self.expr(f, t, r.randint(0, 3))
        w = r.random()
        if w < .25:                             # the least or the most
            f["init"][v] = "(local.set $%s %s)" % (v, self.lit(t))
            if t[0] == "f" and self.p(.6):
                return ["(local.set $%s (%s.%s %s %s))" % (v, t, r.choice(("min", "max")), g, x)]
            y = f["tmp"](t)
            gy = "(local.get $%s)" % y
            a = (g, gy) if self.p(.5) else (gy, g)
            return ["(local.set $%s %s)" % (y, x),
                    "(local.set $%s (select %s %s (%s %s %s)))" % (v, *a, self.cmp(t), g, gy)]
        if w < .4 and t[0] == "i":              # how many
            c = self.cond(f, 1)
            return ["(local.set $%s (%s.add %s %s))" % (v, t, g, self.conv(c, "i32", t))]
        if w > .92:                             # the last one, which nothing reads before the loop's end
            return ["(local.set $%s %s)" % (v, x)]
        op = r.choice(("add", "add", "sub", "mul") if t[0] == "f" else ("add", "add", "xor", "or", "and") if f["plain"] else
                      ("add", "add", "add", "sub", "mul", "xor", "or", "and"))
        if op in ("and", "mul"):
            f["init"][v] = "(local.set $%s %s)" % (v, self.lit(t, 1 if op == "mul" else -1))
        ops = (g, x) if self.p(.7) or op == "sub" else (x, g)
        return ["(local.set $%s (%s.%s %s %s))" % (v, t, op, *ops)]

    def st_carry(self, f):
        """a value the next round reads"""
        t = self.home(f)
        v = self.acc(f, t)
        f["init"][v] = "(local.set $%s %s)" % (v, self.lit(t))
        f["carry"].append((v, t))
        s = ["(local.set $%s %s)" % (v, self.expr(f, t, 2))]
        return s + self.st_store(f) if self.p(.6) else s

    def st_if(self, f):
        c = self.cond(f, 1)
        then = self.r.choice((self.st_store, self.st_store, self.st_reduce, self.st_global))(f)
        if self.p(.3):
            other = self.r.choice((self.st_store, self.st_reduce))(f)
            return ["(if %s (then %s) (else %s))" % (c, " ".join(then), " ".join(other))]
        if self.p(.2):
            return ["(block $skip (br_if $skip %s) %s)" % (c, " ".join(then))]
        return ["(if %s (then %s))" % (c, " ".join(then))]

    def when(self, f):
        """a condition: a compare, two of them, its opposite, some bits"""
        r = self.r
        c = self.cond(f, r.choice((0, 0, 1)))
        if self.p(.2):
            c = "(i32.%s %s %s)" % (r.choice(("and", "or")), c, self.cond(f, 0))
        elif self.p(.2):                        # a range, asked for in one compare
            t = "i32" if self.home(f)[0] == "f" else self.home(f)
            lo, n = r.choice(((97, 26), (48, 10), (0, 128), (1, 255), (200, 56), (200, 57), (-128, 60), (-100, 128), (-1, 40),
                              (1000, 60000), (32768, 32768), (5, 65531), (5, 65532), (-20, 40)))
            c = "(%s.%s (%s.sub %s %s) %s)" % (t, r.choice(("lt_u", "lt_u", "ge_u", "le_u", "gt_u", "lt_s")), t, self.read(f, t),
                                               self.lit(t, lo), self.lit(t, n))
        elif self.p(.1):
            t = "i32" if self.home(f)[0] == "f" else self.home(f)
            c = self.conv("(%s.and %s %s)" % (t, self.read(f, t), self.lit(t, r.choice((1, 4, 128, 255)))), t, "i32")
        return "(i32.eqz %s)" % c if self.p(.15) else c

    def st_keep(self, f):
        """a value that ifs change: the best so far, a count, a sum of what
        they pick, one if in another or after it"""
        r = self.r
        t = self.home(f) if f["plain"] and self.p(.6) or self.p(.3) else r.choice(("i32", "i32", "i64", self.home(f)))
        v = self.acc(f, t)
        g = "(local.get $%s)" % v
        if self.p(.6):
            f["init"][v] = "(local.set $%s %s)" % (v, self.lit(t))
        def branch(c, a, b=()):
            if not b and self.p(.3):
                return ["(block $skip (br_if $skip %s) %s)" % (c, " ".join(a))]
            if not b and self.p(.1):
                a, b = (), a
            return ["(if %s (then %s) (else %s))" % (c, " ".join(a), " ".join(b))]
        if self.p(.35):
            x = f["tmp"](t)
            gx = "(local.get $%s)" % x
            keep = ["(local.set $%s %s)" % (v, gx)]
            if self.p(.25):                     # and where it was
                at = self.acc(f, "i32")
                keep.append("(local.set $%s %s)" % (at, f["i"]))
            c = "(%s %s %s)" % ((self.cmp(t),) + ((gx, g) if self.p(.5) else (g, gx)))
            return ["(local.set $%s %s)" % (x, self.expr(f, t, r.choice((0, 0, 0, 1))))] + branch(c, keep)
        ops = r.choice((("add",), ("add",), ("add", "sub"), ("sub",), ("mul",)) if t[0] == "f" else
                       (("add",), ("add",), ("add",), ("add", "sub"), ("sub",), ("and",), ("or",), ("xor",)))
        def way(depth):
            if self.p(.15):
                return []
            if depth and self.p(.4):
                return test(depth - 1)
            s = []
            for _ in range(r.choice((1, 1, 1, 1, 2, 3, 5))):
                x = self.lit(t, r.choice((1, 1, 1, 2, 3, 100))) if self.p(.35) else self.expr(f, t, r.choice((0, 0, 1)))
                a = (g, x) if self.p(.8) or ops == ("sub",) else (x, g)
                s.append("(local.set $%s (%s.%s %s %s))" % (v, t, r.choice(ops), *a))
            return s
        def test(depth):
            return branch(self.when(f), way(depth), way(depth) if self.p(.45) else ())
        s = []
        for _ in range(r.choice((1, 1, 1, 1, 2, 3))):
            s += test(r.choice((0, 0, 0, 1, 2)))
        return s

    def st_exit(self, f):
        return ["(br_if $%s %s)" % (f["exit"], self.cond(f, 1))]

    def st_limit(self, f):
        """a way out by the counter: a bounds check, a second end"""
        r = self.r
        i = f["i"]
        if f["beside"] and self.p(.4):
            i = f["beside"]
        x = r.choice((i,) * 5 + ("(i32.add %s (i32.const %d))" % (i, r.choice((1, 2, 3, -1, -4))),
                                 "(i32.shl %s (i32.const %d))" % (i, r.choice((1, 2))),
                                 "(i32.sub (local.get $n) %s)" % i,
                                 "(i32.add %s (i32.and (local.get $k) (i32.const 31)))" % i))
        if self.gc and self.p(.7):
            m = r.choice(f["src"]) if f["src"] and self.p(.5) else self.place(f, True)
            y = "(array.len %s)" % m["v"]
        else:
            y = r.choice(("(i32.const %d)" % r.choice((0, 2, 3, 4, 15, 16, 17, 40, 60, 100)), "(local.get $k)",
                          "(i32.and (local.get $k) (i32.const 127))", "(i32.shr_u (local.get $n) (i32.const 1))"))
        op = r.choice(("ge_s", "ge_u", "ge_u", "gt_s", "gt_u", "eq") * 2 + ("lt_s", "lt_u", "le_s", "ne"))
        w = "i32"
        if self.p(.5 if i == LONG else .08):    # in 64 bits, of the counter itself where it has them
            w, su = "i64", r.choice("su")
            x = "(i64.extend_i32_%s %s)" % (su, x)
            if i == LONG:
                x = "(local.get $i)" if self.p(.7) else "(i64.%s (local.get $i) (i64.const %d))" % (
                    r.choice(("add", "add", "sub", "shl")), r.choice((1, 2, 3)))
            y = "(i64.extend_i32_%s %s)" % (su, y) if self.p(.8) else "(i64.const %d)" % r.choice((-1, 5, 33, 90, 1 << 33))
        c = "(%s.%s %s %s)" % (w, op, x, y)
        if self.p(.3):                          # the other side first
            c = "(%s.%s %s %s)" % (w, {"g": "l", "l": "g"}.get(op[0], op[0]) + op[1:], y, x)
        if self.p(.2):
            c = "(i32.or (i32.lt_s %s (i32.const 0)) %s)" % (i, c)
        if f["handled"] and self.p(.4):
            return ["(if %s (then (throw $out %s)))" % (c, i)]
        w = r.random()
        if w < .7:
            return ["(br_if $%s %s)" % (f["exit"], c)]
        return ["(if %s (then %s))" % (c, "(return (i64.extend_i32_s %s))" % i if w < .9 else "(unreachable)")]

    def moves(self, f):
        """references moved and nothing else: a shift, a copy, a fill"""
        r = self.r
        d = self.place(f, False, "ref")
        a = d if self.p(.6) else self.place(f, True, "ref")
        v = "(array.get $r %s)" % self.where(a, (f["i"], r.choice((0, 1, 1, 1, -1, 2, 5, 30, -30))))
        w = r.random()
        if w < .08:
            v = "(ref.null $box)"
        elif w < .2:                            # one box, none for some k
            b = "box%d" % len(f["locals"])
            f["locals"][b] = "(ref null $box)"
            f["init"][b] = "(local.set $%s (struct.new $box (local.get $k)))" % b
            if self.p(.3):
                f["init"][b] += " (if (i32.and (local.get $k) (i32.const 1)) (then (local.set $%s (ref.null $box))))" % b
            v = "(local.get $%s)" % b
        elif w < .3:
            v = "(ref.cast (ref null $box) %s)" % v
        elif w < .35:
            v = "(ref.as_non_null %s)" % v
        s = ["(array.set $r %s %s)" % (self.where(d, (f["i"], r.choice((0, 0, 0, 0, 1, 7)))), v)]
        return self.st_limit(f) + s if self.p(.4) else s

    def st_push(self, f):
        """one more element behind the last, while there is room, or another
        array in a's place"""
        r = self.r
        m = self.place(f, False)
        l = self.list(f)
        if self.p(.2):
            b = m["arr"][0] + str(r.randrange(2))
            self.arrs.setdefault(b, self.length())
            return ["(struct.set $list $%s %s (global.get $%s))" % (m["arr"], l, b)]
        m["v"] = "(struct.get $list $%s %s)" % (m["arr"], l)
        size = "(struct.get $list $size %s)" % l
        return ["(if (i32.lt_%s %s (array.len %s)) (then %s (struct.set $list $size %s (i32.add %s (i32.const 1)))))" % (
            r.choice("su"), size, m["v"], self.put(m, (size, 0), self.expr(f, self.vt(m), 1)), l, size)]

    def st_global(self, f):
        if self.gc and self.p(.5):
            return self.st_push(f)
        t = self.r.choice(("i32", "i64"))
        return ["(global.set $g%s (%s.%s (global.get $g%s) %s))" % (
            t[1:], t, self.r.choice(("add", "xor")), t[1:], self.expr(f, t, 1))]

    def st_call(self, f):
        """a call that throws in some round, to the handler around the loop or
        to one of its own in it, or one that writes what loops do"""
        w = self.r.random()
        if w < .4 and f["handled"]:
            return ["(call $may %s)" % f["i"]]
        if w < .6:
            self.throws = True
            v = self.acc(f, "i32")
            return ["(local.set $%s (i32.add (local.get $%s) (block $c (result i32)\n        "
                    "(try_table (catch $out $c) (call $may %s)) (i32.const 1))))" % (v, v, f["i"])]
        self.pokes = True
        return ["(call $poke %s)" % f["i"]]

    def st_known(self, f):
        """the shapes compilers know by name"""
        r = self.r
        a, b, d = self.place(f, True), self.place(f, True), self.place(f, False)
        i = (f["i"], 0)
        t = self.vt(d)
        ea = lambda ix=i, u=t: self.conv(self.elem(a, ix), self.vt(a), u)
        eb = lambda ix=i, u=t: self.conv(self.elem(b, ix), self.vt(b), u)
        same = lambda c: self.conv(self.elem(d, (f["i"], c)), t, t)
        which = r.choice(("copy", "sad", "widen", "inter", "deinter", "blend", "sat", "axpy", "ways", "ways", "satmul",
                          "record", "record", "mask", "mask") if f["plain"] else
                         ("shift", "shift", "prefix", "copy", "lookup", "sad", "widen", "inter", "deinter", "blend",
                          "sat", "search", "swap", "stencil", "histogram", "axpy", "ways", "satmul", "record", "mask"))
        if which == "shift":                    # the neighbour's value, up or down: a move, or a fill
            c = r.choice((1, 1, -1, 2, -2, 5))
            return [self.put(d, i, same(c))]
        if which == "prefix":
            return [self.put(d, (f["i"], 1), "(%s.add %s %s)" % (t, same(0), ea()))]
        if which == "copy":
            return [self.put(d, i, ea())]
        if which == "lookup":
            x = "(i32.and %s (i32.const %d))" % (ea(i, "i32"), r.choice((7, 15, 63)))
            return [self.put(d, i, eb((x, 0)))]
        if which == "sad":
            v, x = self.acc(f, "i32"), f["tmp"]("i32")
            g = "(local.get $%s)" % x
            return ["(local.set $%s (i32.sub %s %s))" % (x, ea(i, "i32"), eb(i, "i32")),
                    "(local.set $%s (i32.add (local.get $%s) (select %s (i32.sub (i32.const 0) %s) "
                    "(i32.ge_s %s (i32.const 0)))))" % (v, v, g, g, g)]
        if which == "widen":
            u = r.choice(("i32", "i64"))
            v = self.acc(f, u)
            return ["(local.set $%s (%s.add (local.get $%s) (%s.mul %s %s)))" % (v, u, v, u, ea(i, u), eb(i, u))]
        if which in ("inter", "deinter"):
            two = "(i32.shl %s (i32.const 1))" % f["i"]
            if self.p(.3):                      # within one array, at two speeds
                d, i = a, (f["i"], r.choice((0, 1, 8, 16, 33, 64)))
                t = self.vt(d)
            if which == "inter":
                return [self.put(d, (two, 0), ea(i, t)), self.put(d, (two, 1), eb(i, t))]
            return [self.put(d, i, "(%s.add %s %s)" % (t, ea((two, 0), t), ea((two, 1), t)))]
        if which == "record":                   # two to four fields side by side, most of them read
            n = r.choice((2, 3, 3, 3, 4, 4))
            at = "(i32.mul %s (i32.const %d))" % (f["i"], n) if n == 3 or self.p(.3) else \
                "(i32.shl %s (i32.const %d))" % (f["i"], n // 2)
            part = [x for x in range(n) if self.p(.9)] or [0]
            r.shuffle(part)
            if self.p(.4):                      # a sum of each, or of all
                u = "i32" if t == "i32" else self.vt(a)
                vs = [self.acc(f, u)] * n if self.p(.5) else [self.acc(f, u) for _ in range(n)]
                return ["(local.set $%s (%s.add (local.get $%s) %s))" % (vs[x], u, vs[x], ea((at, x), u)) for x in part]
            v = ea((at, part[0]), t)
            for x in part[1:]:
                y = ea((at, x), t)
                if self.p(.5):
                    y = "(%s.mul %s %s)" % (t, y, self.lit(t, r.choice((2, 3, 5, 77, 150))))
                v = "(%s.%s %s %s)" % (t, r.choice(("add", "add", "sub") + (("xor", "or") if t[0] == "i" else ())), v, y)
            if t[0] == "i" and self.p(.4):
                v = "(%s.shr_%s %s %s)" % (t, r.choice("su"), v, self.lit(t, r.choice((1, 2, 8))))
            return [self.put(d, i, v)]
        if which == "mask":                     # written where a test says so, or read there
            u = self.vt(a)
            c = "(%s %s %s)" % (self.cmp(u), ea(i, u), self.lit(u) if self.p(.7) else eb(i, u))
            v = r.choice((eb(), self.lit(t), "(%s.add %s %s)" % (t, same(0), eb()), "(%s.sub %s %s)" % (t, eb(), ea())))
            if self.p(.25):                     # both of a pair
                two = "(i32.shl %s (i32.const 1))" % f["i"]
                return ["(if %s (then %s %s))" % (c, self.put(d, (two, 0), v), self.put(d, (two, 1), eb()))]
            other = "(else %s)" % self.put(d, i, r.choice((ea(), self.lit(t)))) if self.p(.2) else ""
            return ["(if %s (then %s) %s)" % (c, self.put(d, i, v), other)]
        if which == "blend":
            k = "(i32.and (local.get $k) (i32.const 255))"
            v = "(i32.shr_u (i32.add (i32.mul %s %s) (i32.mul %s (i32.sub (i32.const 255) %s))) (i32.const 8))" % (
                ea(i, "i32"), k, eb(i, "i32"), k)
            return [self.put(d, i, self.conv(v, "i32", t))]
        if which == "sat":
            v = self.clamp(f, "i32", "(i32.%s %s %s)" % (r.choice(("add", "sub")), ea(i, "i32"), eb(i, "i32")))
            return [self.put(d, i, self.conv(v, "i32", t))]
        if which == "satmul":                   # a product held to 8 or 16 bits, made at the top of 32
            bits = {"i8s": 8, "i16s": 16}.get(a["e"]) or r.choice((8, 16))
            up, x = 32 - bits, ea(i, "i32")
            dn = r.randint(1, up) if self.p(.6) else 0
            x = "(i32.shl %s (i32.const %d))" % (x, up - dn)
            if dn:                              # shifted down first
                x = "(i32.and %s (i32.const %d))" % (x, -(1 << up))
            k = "(i64.const %d)" % r.choice((3, -5, 7, 16, 100, 127, -128, 128, 300, 32767)) if self.p(.6) else \
                self.conv("(local.get $k)" if self.p(.5) else eb(i, "i32"), "i32", "i64")
            v = f["tmp"]("i64")
            lo, hi = "(i32.wrap_i64 (local.get $%s))" % v, "(i32.wrap_i64 (i64.shr_u (local.get $%s) (i64.const 32)))" % v
            x = "(block (result i32) (local.set $%s (i64.mul (i64.extend_i32_s %s) %s)) (i32.shr_s (select " \
                "(i32.xor (i32.shr_s %s (i32.const 31)) (i32.const 0x7fffffff)) %s (i32.ne %s (i32.shr_s %s " \
                "(i32.const 31)))) (i32.const %d)))" % (v, x, k, hi, lo, hi, lo, up)
            return [self.put(d, i, self.conv(x, "i32", t))]
        if which == "ways":                     # pairs read and written, in any order
            two = "(i32.shl %s (i32.const 1))" % f["i"]
            x, y = f["tmp"](t), f["tmp"](t)
            gx, gy = "(local.get $%s)" % x, "(local.get $%s)" % y
            v = [r.choice((ea(), eb(), self.lit(t), gx, gy)) for _ in range(2)]
            puts = [self.put(d, (two, c), v[c]) for c in (0, 1)]
            if self.p(.5):                      # on a condition, or each on its own
                u = self.vt(a)
                on = lambda s: "(if (%s %s %s) (then %s))" % (self.cmp(u), ea(i, u), self.lit(u), s)
                puts = [on(" ".join(puts))] if self.p(.6) else [on(p) for p in puts]
            s = ["(local.set $%s %s)" % (x, self.elem(d, (two, 0))), "(local.set $%s %s)" % (y, self.elem(d, (two, 1)))]
            if self.p(.6):                      # mostly read first
                r.shuffle(puts)
                s += puts
            else:
                s += puts
                r.shuffle(s)
            c = self.conv(gx if self.p(.5) else gy, t, self.vt(b))
            s.insert(r.randrange(len(s) + 1), self.put(b, i, c))
            return s
        if which == "search":
            u = self.vt(a)
            return ["(br_if $%s (%s %s %s))" % (f["exit"], self.cmp(u), ea(i, u),
                                               self.lit(u) if self.p(.5) else eb(i, u))]
        if which == "swap":                     # both ends towards the middle, or past it
            x = f["tmp"](t)
            back = ("(i32.sub (i32.sub (local.get $n) (i32.const 1)) %s)" % f["i"], 0)
            return ["(local.set $%s %s)" % (x, self.elem(d, i)), self.put(d, i, self.elem(d, back)),
                    self.put(d, back, "(local.get $%s)" % x)]
        if which == "stencil":
            return [self.put(d, (f["i"], 1), "(%s.add (%s.add %s %s) %s)" % (
                t, t, ea(), ea((f["i"], 1)), ea((f["i"], 2))))]
        if which == "histogram":
            x = ("(i32.and %s (i32.const 31))" % ea(i, "i32"), 0)
            return [self.put(d, x, "(%s.add %s %s)" % (t, self.elem(d, x), self.lit(t, 1)))]
        k = self.conv("(local.get $k)", "i32", t)
        return [self.put(d, i, "(%s.add %s (%s.mul %s %s))" % (t, self.elem(d, i), t, k, ea()))]

    def st_sixteen(self, f):
        """one of two constants of sixteen bytes, by a test that a branch has
        made too, or not"""
        r = self.r
        d, c, v = self.place(f, False), f["tmp"]("i32"), f["tmp"]("v128")
        half = (0, 1, 1, -1, 1 << 63, 0x0123456789abcdef)
        k = lambda: "(v128.const i64x2 %d %d)" % (r.choice(half), r.choice(half))
        s = ["(local.set $%s %s)" % (c, self.cond(f, 1))]
        if self.p(.7):
            s.append("(if (local.get $%s) (then %s))" % (c, " ".join(self.st_store(f))))
        w = "(select %s %s (local.get $%s))" % (k(), k() if self.p(.7) else "(local.get $%s)" % v, c)
        if self.p(.3):
            w = "(if (result v128) (local.get $%s) (then %s) (else %s))" % (c, k(), k())
        if self.p(.5):
            w = "(%s %s %s)" % (r.choice(("v128.xor", "i64x2.add", "i8x16.sub", "v128.or")),
                                "(v128.load %s)" % self.where(d, (f["i"], 0)) if self.p(.5) else
                                "(i32x4.splat %s)" % self.read(f, "i32"), w)
        return s + ["(local.set $%s %s)" % (v, w), "(v128.store %s (local.get $%s))" % (self.where(d, (f["i"], 0)), v)]

    def body(self, f):
        r = self.r
        if self.gc and self.p(.2):
            return self.moves(f)
        s = []
        while self.p(.15):
            s += self.st_limit(f)
        for _ in range(self.r.choice((1, 1, 1, 2, 2, 3, 4))):
            s += self.r.choices((self.st_keep, self.st_known, self.st_store, self.st_reduce, self.st_if, self.st_carry,
                                 self.st_exit, self.st_global, self.st_call, self.st_sixteen),
                                (4, 6, 5, 5, 2) + ((0,) * 5 if f["plain"] else (1.5, .8, .5, 2, self.kind == "int")))[0](f)
        while self.p(.1):                       # behind what the round has done already
            s[r.randrange(len(s) + 1):0] = self.st_limit(f)
        if self.p(.25 if f["handled"] else .04):
            s += self.st_call(f)
        return s

    def counted(self, f):
        """the loop's body, now and then with a counter of its own beside the
        loop's: the end of what is written, or where the other way begins"""
        r = self.r
        if self.p(.85):
            return self.body(f)
        v, by = f["tmp"]("i32"), r.choice((1, 1, 1, 2, 4, -1, -1, -2))
        f["beside"] = "(local.get $%s)" % v
        f["init"][v] = "(local.set $%s %s)" % (v, r.choice((
            "(i32.const %d)" % r.choice((0, 1, 3, 8, 80)), "(i32.and (local.get $k) (i32.const 15))",
            "(i32.sub (local.get $n) (i32.const 1))")))
        s, at = self.body(f), r.choice((0, 1))
        s.insert(at * len(s), "(local.set $%s (i32.add %s (i32.const %d)))" % (v, f["beside"], by))
        f["beside"] = None
        return s

    # ---- the loops

    def loop(self, f, name, body, n="(local.get $n)", by=None):
        """`body` for the values of the counter $name under n, in one of the
        forms a compiler or a person writes; by: (start, step)"""
        r = self.r
        t = "i64" if self.long else "i32"
        i, g = "$" + name, "(local.get $%s)" % name
        done, top = "$d_" + name, "$l_" + name
        step = r.choice((1, 1, 1, 1, 1, 1, 2, 3, 4)) if name == "i" and self.p(self.steps) else 1
        start = r.choice((0, 0, 0, 0, 1, 2, 5)) if name == "i" else 0
        start, step = by or (start, step)
        su = r.choice("su")
        if n == "(local.get $n)" and self.p(.1):                    # as often as it says here
            n = "(i32.const %d)" % r.choice((1, 3, 4, 7, 8, 12, 15, 16, 17, 23, 24, 31, 32, 33, 40, 64, 80))
        elif self.gc and n == "(local.get $n)" and self.p(.25):     # to the end of an array, or of a list
            n = "(struct.get $list $size %s)" % self.list(f) if self.p(.4) else \
                "(array.len %s)" % self.place(f, True)["v"]
            if n[1] == "a" and self.p(.6):      # what lies past it is read, too
                n = "(i32.sub %s (i32.const %d))" % (n, r.choice((4, 8, 40)))
        if su == "u" and n == "(local.get $n)":
            self.unsigned.add(self.idx)
        if self.long:
            n = "(i64.extend_i32_%s %s)" % (su, n)
        b = "\n      ".join(body)
        inc = "(local.set %s (%s.add %s (%s.const %d)))" % (i, t, g, t, step)
        form = r.choice(("top", "top", "bottom", "bottom", "bottom", "once", "ne") + (() if by else ("down",) * (2 if f["plain"] else 1)))
        init = "(local.set %s (%s.const %d))" % (i, t, start)
        if form == "top":
            return "%s (block %s (loop %s (br_if %s (%s.ge_%s %s %s))\n      %s\n      %s (br %s)))" % (
                init, done, top, done, t, su, g, n, b, inc, top)
        if form in ("bottom", "once"):
            back = "(br_if %s (%s.lt_%s %s %s))" % (top, t, su, g, n)
            if self.p(.4):
                back = "(br_if %s (%s.lt_%s (local.tee %s (%s.add %s (%s.const %d))) %s))" % (
                    top, t, su, i, t, g, t, step, n)
                inc = ""
            first = "(br_if %s (%s.ge_%s %s %s)) " % (done, t, su, g, n) if form == "bottom" else ""
            return "%s (block %s %s(loop %s\n      %s\n      %s %s))" % (init, done, first, top, b, inc, back)
        if form == "down":                      # while (n--)
            return "(local.set %s %s) (block %s (br_if %s (%s.le_s %s (%s.const 0))) (loop %s " \
                   "(local.set %s (%s.sub %s (%s.const 1)))\n      %s\n      (br_if %s %s)))" % (
                       i, n, done, done, t, g, t, top, i, t, g, t, b, top,
                       g if self.p(.5) and not self.long else "(%s.gt_s %s (%s.const 0))" % (t, g, t))
        return self.until(f, name, b, n, start, step)

    def until(self, f, name, b, n, start, step):
        """a loop that goes on until the end is met, up or down: that is the
        next value of the counter, or its last, tested behind the step
        (Kotlin's a..b) or ahead of it (OCaml's).  Now and then the end lies
        where no round comes, and another counter ends the loop"""
        r = self.r
        t = "i64" if self.long else "i32"
        i, g = "$" + name, "(local.get $%s)" % name
        done, top, e, o = "$d_" + name, "$l_" + name, "e_" + name, "o_" + name
        f["locals"][e] = f["locals"][o] = t
        num = lambda v: "(%s.const %d)" % (t, v)
        # the counter's values are start, start + step, ..., n of them, or those from the last on
        far = "(%s.add %s (%s.mul %s %s))" % (t, num(start), t, n, num(step))
        near = num(start)
        last, form = r.random() < .5, r.choice(("behind", "behind", "ahead"))
        if self.p(.3):
            near, far = "(%s.sub %s %s)" % (t, far, num(step)), num(start - step)
            step = -step
        if last or form == "ahead":
            far = "(%s.sub %s %s)" % (t, far, num(step))
        guard = "(br_if %s (%s.le_s %s %s))" % (done, t, n, num(0))
        fuel = ""
        if self.p(.15):                         # (from the end on, or from past it: round all the numbers but for this)
            w = f["tmp"]("i32")
            guard = "(local.set $%s (i32.const %d))" % (w, r.choice((3, 40, 150)))
            fuel = "(br_if %s (i32.eqz (local.tee $%s (i32.sub (local.get $%s) (i32.const 1)))))" % (done, w, w)
            if self.p(.5):
                far = "(%s.add %s %s)" % (t, near, num(r.choice((0, 1, -1, 2, -2, 5, -5, 24))))
        inc = "(local.set %s (%s.add %s %s))" % (i, t, g, num(step))
        ne = lambda x: "(%s.ne %s)" % (t, " ".join((x, "(local.get $%s)" % e) if self.p(.7) else ("(local.get $%s)" % e, x)))
        if form == "ahead":
            tail = "(br_if %s (i32.eqz %s)) %s (br %s)" % (done, ne(g), inc, top)
        elif last:
            tail = "(local.set $%s %s) %s (br_if %s %s)" % (o, g, inc, top, ne("(local.get $%s)" % o))
        else:
            tail = "%s (br_if %s %s)" % (inc, top, ne(g))
        return "(local.set %s %s) (block %s %s\n      (local.set $%s %s)\n      (loop %s\n      %s\n      %s %s))" % (
            i, near, done, guard, e, far, top, b, fuel, tail)

    def search(self, f):
        """a loop that does nothing but look for an element, up to sixteen
        bytes a round, and runs once wherever the bound lies"""
        r = self.r
        m = self.place(f, True)
        e = m["e"] = r.choice(("i8u", "i8u", "i8u", "i16u", "i32"))
        size = ELEMS[e][1]
        u = r.choice((1, 1, 2, 4, 4, 8, 16)) if size == 1 else 1
        su = r.choice("su")
        if su == "u":
            self.unsigned.add(self.idx)
        w = "i64" if self.mem64 else "i32"
        i = "(i64.extend_i32_u (local.get $i))" if self.mem64 else "(local.get $i)"
        if size > 1:
            i = "(%s.shl %s (%s.const %d))" % (w, i, w, size // 2)
        p, q = f["tmp"](w), f["tmp"](w)         # a base the compiler cannot tell, mostly
        base = "(i32.add (i32.const %d) (i32.and (local.get $k) (i32.const %d)))" % (
            m["base"], r.choice((0, 1, 4, 12, 63, 63)))
        f["init"][p] = "(local.set $%s %s)" % (p, "(i64.extend_i32_u %s)" % base if self.mem64 else base)
        test, key = r.choice(("eq", "eq", "ne")), self.lit("i32", r.choice((0, 1, 2, 3, 7, 128, 255)))
        s = ["(local.set $%s (%s.add (local.get $%s) %s))" % (q, w, p, i)]
        for k in range(u):
            at = "(%s.add (local.get $%s) (%s.const %d))" % (w, q, w, k) if k else "(local.get $%s)" % q
            if k:
                s.append("(local.set $i (i32.add (local.get $i) (i32.const 1)))")
            s.append("(br_if $d_i (i32.%s (%s %s%s) %s))" % (test, ELEMS[e][2], "$m1 " if m["mem"] else "", at, key))
        start = r.choice(("(i32.const 0)", "(i32.const %d)" % r.choice((1, 5, 16, -3, -40)),
                          "(i32.and (local.get $k) (i32.const 31))"))
        return "(local.set $i %s) (block $d_i (loop $l_i\n      %s\n      (br_if $l_i (i32.lt_%s (local.tee $i " \
               "(i32.add (local.get $i) (i32.const 1))) (local.get $n)))))" % (start, "\n      ".join(s), su)

    def function(self, idx):
        r = self.r
        f = {"types": [], "bases": [], "locals": {}, "init": {}, "src": [], "carry": [], "out": [],
             "i": "(local.get $i)", "exit": "d_i", "beside": None,
             "handled": self.p(.15),            # a handler around it all
             "sure": r.choice((0, 0, .9)),      # how many of its arrays it knows to be some
             # elements of one type, and nothing that keeps a loop scalar
             "plain": (self.kind == "int" and self.p(.5) and r.choice(INTS)) or
                      (self.gc and self.p(.7) and r.choice(ARRS))}
        f["home"] = {"f32": "f32", "f64": "f64"}.get(self.kind) or r.choice(("i32", "i32", "i64")) \
            if not self.gc else r.choice(("i32", "i32", "i64", "f32", "f64"))
        if f["plain"]:
            f["home"] = ELEMS[f["plain"]][0]
        self.steps = .2 if f["plain"] else 1
        def tmp(t):
            v = "t%d" % len(f["locals"])
            f["locals"][v] = t
            return v
        f["tmp"] = tmp
        f["locals"]["i"] = "i32"
        shape = r.random()
        if f["plain"] and shape < .27 and self.p(.6):
            shape = 1
        if shape < .12:                         # neighbours, one after the other
            text = self.block(f)
        elif shape < .27:                       # rows of c elements
            c = r.choice((3, 4, 5, 8, 10, 16) + (24, 32, 40, 64) * self.many)
            f["locals"]["j"] = "i32"
            f["i"] = "(i32.add (i32.mul (local.get $j) (i32.const %d)) (local.get $i))" % c
            inner = self.body(f)
            if self.p(.4):
                f["i"], f["exit"] = "(local.get $j)", "d_j"
                inner = [self.loop(f, "i", inner, "(i32.const %d)" % c)] + self.st_store(f)
            else:
                inner = [self.loop(f, "i", inner, "(i32.const %d)" % c)]
            text = self.loop(f, "j", inner, "(i32.and (local.get $n) (i32.const 7))")
        elif shape < .33 and self.kind == "int":
            text = self.search(f)
        else:
            if self.p(.6 if self.mem64 else .2):
                self.long, f["i"], f["locals"]["i"] = True, LONG, "i64"
                self.whole = self.mem64 and self.p(.9)      # one address that may wrap keeps a loop scalar
            text = self.loop(f, "i", self.counted(f))
            if self.p(.15):                     # a second loop behind it
                f["src"] = []
                text += "\n    " + self.loop(f, "i", self.body(f)).replace("$d_i", "$d2").replace("$l_i", "$l2")
        if self.kind == "int" and self.p(.25):  # behind the loops, where no pass takes a constant out
            f["i"], f["src"] = "(i32.and (local.get $k) (i32.const 15))", []
            text += "\n    " + "\n    ".join(self.st_sixteen(f))
        if f["handled"]:                        # for a call ahead of it or behind it, too
            i = LONG if self.long else "(local.get $i)"
            may = ["(call $may %s)" % r.choice(("(local.get $k)", i)) if self.p(q) else "" for q in (.4, .8)]
            text = """(local.set $caught (block $h (result i32)
    (try_table (catch $out $h)
      %s
    %s
      %s)
    (i32.const 1)))""" % (may[0], text, may[1])
            f["locals"]["caught"] = "i32"
            f["out"].append(("caught", "i32"))
            self.throws = True
        out = "(local.get $i)" if self.long else "(i64.extend_i32_u (local.get $i))"
        self.long = self.whole = False
        for v, t in f["out"]:
            v = "(local.get $%s)" % v
            v = {"i32": "(i64.extend_i32_u %s)", "i64": "%s", "f32": "(call $hf (f64.promote_f32 %s))",
                 "f64": "(call $hf %s)"}[t] % v
            out = "(i64.add (i64.mul %s (i64.const 1099511628211)) %s)" % (out, v)
        own = [a for a in f["init"] if a in self.arrs and "$n" not in f["init"][a] and "$k" not in f["init"][a]]
        for a in own:                           # a new array is there for `state` to see
            if "array.new" in f["init"][a] and self.p(.7):
                text += "\n    (global.set $%s (local.get $%s))" % (a, a)
        name, tail = '(export "e%d")' % idx, ""
        if own and self.p(.2):                  # the arrays are handed to it, now and then twice over
            name, args = "$f%d" % idx, [f["init"].pop(a).split(" ", 2)[2][:-1] for a in own]
            types = {a: f["locals"].pop(a) for a in own}
            call = "(call $f%d (local.get $n) (local.get $k) %%s)" % idx
            tail = '\n  (func (export "e%d") (param $n i32) (param $k i32) (result i64)\n    %s)' % (
                idx, call % " ".join(args) if self.p(.7) else
                "(i64.add %s %s)" % (call % " ".join(args), call % " ".join(args)))
        own = " ".join("(param $%s %s)" % (a, types[a]) for a in own) if tail else ""
        return "  (func %s (param $n i32) (param $k i32) %s (result i64)\n    %s\n    %s\n    %s\n    %s)%s" % (
            name, own, " ".join("(local $%s %s)" % x for x in f["locals"].items()), "\n    ".join(f["init"].values()),
            text, out, tail)

    def block(self, f):
        """two to eight stores to neighbours, alike but for a few, in a loop
        over such groups or alone"""
        r = self.r
        k = r.choice((2, 3, 4, 4, 4, 8, 8))
        d = self.place(f, False)
        t = self.vt(d)
        f["i"], by = "(i32.mul (local.get $i) (i32.const %d))" % k, None
        if self.p(.4):                          # the counter goes from group to group itself
            f["i"], by = "(local.get $i)", (r.choice((0, 1, 1, 2, 5)), k)
            if k != 3 and not self.mem64:
                self.turn = by
        for _ in range(2):
            f["src"].append(self.place(f, True))
        state = r.getstate()
        depth = r.randint(1, 2)
        lanes = []
        for j in range(k):
            after = r.getstate()
            r.setstate(state)                   # the same expression again
            save = self.index
            self.index = lambda g, wild=True, j=j: (g["i"], j)
            locs = dict(f["locals"])
            v = self.expr(f, t, depth)
            self.index = save
            if j and self.p(.08):               # but for one of them
                r.setstate(after)
                v = self.expr(f, t, 1)
            lanes.append(self.put(d, (f["i"], j), v))
        r.setstate(after)
        r.random()
        self.turn = None
        if self.p(.2):
            r.shuffle(lanes)
        body = "\n      ".join(lanes)
        if by:
            return self.loop(f, "i", [body], by=by)
        if self.p(.5):
            return "(local.set $i (i32.and (local.get $k) (i32.const 3)))\n      " + body
        return self.loop(f, "i", [body], "(i32.and (local.get $n) (i32.const 15))")

    # ---- the module

    def poke(self):
        """in some rounds a write that other loops see, or their arrays change places"""
        x = "(local.get $x)"
        if not self.gc:
            at = "(i32.and (i32.mul %s (i32.const 264)) (i32.const 0xfff8))" % x
            v = x if self.kind == "int" else "(%s.convert_i32_s %s)" % (self.kind, x)
            return "(%s.store %s %s)" % ("i32" if self.kind == "int" else self.kind,
                                         "(i64.extend_i32_u %s)" % at if self.mem64 else at, v)
        if not self.arrs:                       # loops over nothing but counters
            return "(nop)"
        a = self.r.choice(sorted(self.arrs))
        t, b = a[0], a[0] + "10"[int(a[1])]
        v = {"l": "(i64.extend_i32_s %s)", "f": "(f32.convert_i32_s %s)", "d": "(f64.convert_i32_s %s)",
             "r": "(struct.new $box %s)"}.get(t, "%s") % x
        s = "(if (i32.lt_u (i32.and %s (i32.const 31)) (array.len (global.get $%s)))\n      " \
            "(then (array.set $%s (global.get $%s) (i32.and %s (i32.const 31)) %s)))" % (x, a, t, a, x, v)
        if b in self.arrs:
            s += "\n    (if (i32.eq (i32.and %s (i32.const 15)) (i32.const %d)) (then (global.set $%s (global.get $%s))))" % (
                x, self.r.randrange(16), a, b)
        return s

    def module(self):
        fns = []
        for self.idx in range(self.r.randint(2, 4)):
            fns.append(self.function(self.idx))
        self.nfn = len(fns)
        out = ["(module"]
        if self.gc:
            out.append("""  (type $box (struct (field $v (mut i32))))
  (type $b (array (mut i8))) (type $h (array (mut i16))) (type $w (array (mut i32))) (type $l (array (mut i64)))
  (type $f (array (mut f32))) (type $d (array (mut f64))) (type $r (array (mut (ref null $box))))""")
            if self.lists:
                out.append("  (type $list (struct (field $size (mut i32))%s))" % "".join(
                    " (field $%s (mut (ref null $%s)))" % (a, a[0]) for a in sorted(self.arrs)))
                out.append("  (global $list (mut (ref null $list)) (ref.null $list))")
        elif self.mem64:
            out.append("  (memory i64 1 1)")
        else:
            out.append("  (memory 1 1)" + " (memory $m1 1 1)" * (self.mems > 1))
        if self.throws:
            out.append("""  (tag $out (param i32))
  (func $may (param $x i32)
    (if (i32.eq (i32.and (local.get $x) (i32.const 3)) (i32.const 1)) (then (throw $out (local.get $x)))))""")
        if self.pokes:
            out.append("  (func $poke (param $x i32)\n    %s)" % self.poke())
        out.append("  (global $g32 (mut i32) (i32.const 1)) (global $g64 (mut i64) (i64.const 2))")
        out.append("  (global $x (mut i32) (i32.const %d))" % self.r.randrange(1, 1 << 30))
        for a in sorted(self.arrs):
            out.append("  (global $%s (mut (ref null $%s)) (ref.null $%s))" % (a, a[0], a[0]))
        out.append("""  (func $rand (result i32)
    (global.set $x (i32.add (i32.mul (global.get $x) (i32.const 1664525)) (i32.const 1013904223)))
    (i32.xor (global.get $x) (i32.shr_u (global.get $x) (i32.const 15))))
  ;; whole numbers of every size: few bits, all of them, or the ends of a range
  (func $int (param $i i32) (result i32) (local $x i32)
    (local.set $x (call $rand))
    (if (i32.eqz (i32.and (local.get $i) (i32.const 3))) (then (return (i32.and (local.get $x) (i32.const 0x0f030f07)))))
    (if (i32.eq (i32.and (local.get $x) (i32.const 0xf0000)) (i32.const 0x10000)) (then (return (i32.const 0x807f80ff))))
    (if (i32.eq (i32.and (local.get $x) (i32.const 0xf0000)) (i32.const 0x20000)) (then (return (i32.const 0x7fffffff))))
    (if (i32.eq (i32.and (local.get $x) (i32.const 0xf0000)) (i32.const 0x30000)) (then (return (i32.const 0x80000000))))
    (local.get $x))
  ;; quarters from -64 to 64, and now and then a zero with a sign, an infinity or no number
  (func $float (result f64) (local $x i32)
    (local.set $x (call $rand))
    (if (i32.eqz (i32.and (local.get $x) (i32.const 0x3f000)))
      (then (return (select (f64.const -0) (select (f64.const nan) (f64.const -inf)
        (i32.and (local.get $x) (i32.const 0x100))) (i32.and (local.get $x) (i32.const 0x600))))))
    (f64.div (f64.convert_i32_s (i32.sub (i32.and (local.get $x) (i32.const 511)) (i32.const 256))) (f64.const 4)))
  ;; a number of a float, one for every NaN
  (func $hf (param $v f64) (result i64)
    (select (i64.reinterpret_f64 (local.get $v)) (i64.const 0x7ff8000000000000) (f64.eq (local.get $v) (local.get $v))))
  (func $mix (param $h i64) (param $v i64) (result i64)
    (i64.mul (i64.xor (i64.rotl (local.get $h) (i64.const 5)) (local.get $v)) (i64.const 0x9e3779b97f4a7c15)))""")
        if self.gc:
            out.append("""  (func $hr (param $b (ref null $box)) (result i64)
    (if (result i64) (ref.is_null (local.get $b)) (then (i64.const -1)) (else (i64.extend_i32_u (struct.get $box $v (local.get $b))))))""")
            if any(a[0] == "r" for a in self.arrs):
                out.append("""  ;; some boxes of an array replaced by new ones like them: garbage, and boxes that
  ;; nothing but the loops' moves has told a running collector about
  (func $renew (param $a (ref null $r)) (local $i i32) (local $b (ref null $box))
    (local.set $i (i32.and (call $rand) (i32.const 7)))
    (block $d (loop $l (br_if $d (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (if (i32.eqz (ref.is_null (local.tee $b (array.get $r (local.get $a) (local.get $i)))))
        (then (array.set $r (local.get $a) (local.get $i) (struct.new $box (struct.get $box $v (local.get $b))))))
      (local.set $i (i32.add (local.get $i) (i32.const 7))) (br $l))))""")
        init, hash_ = [], []
        if self.gc:
            for a in sorted(self.arrs):
                t, n = a[0], self.arrs[a]
                v = {"b": "(call $int (local.get $i))", "h": "(call $int (local.get $i))",
                     "w": "(call $int (local.get $i))",
                     "l": "(i64.mul (i64.extend_i32_s (call $int (local.get $i))) (i64.const 0x10001))",
                     "f": "(f32.demote_f64 (call $float))", "d": "(call $float)",
                     "r": "(struct.new $box (call $int (local.get $i)))"}[t]
                init.append("(global.set $%s (array.new_default $%s (i32.const %d))) (local.set $i (i32.const 0))\n"
                            "    (block $d (loop $l (br_if $d (i32.ge_u (local.get $i) (i32.const %d)))\n"
                            "      (array.set $%s (global.get $%s) (local.get $i) %s)\n"
                            "      (local.set $i (i32.add (local.get $i) (i32.const 1))) (br $l)))" % (a, t, n, n, t, a, v))
                g = "(array.get%s $%s (global.get $%s) (local.get $i))" % ("_u" if t in "bh" else "", t, a)
                g = {"l": "%s", "f": "(call $hf (f64.promote_f32 %s))", "d": "(call $hf %s)",
                     "r": "(call $hr %s)"}.get(t, "(i64.extend_i32_u %s)") % g
                hash_.append("(local.set $i (i32.const 0))\n"
                             "    (block $d (loop $l (br_if $d (i32.ge_u (local.get $i) (array.len (global.get $%s))))\n"
                             "      (local.set $h (call $mix (local.get $h) %s))\n"
                             "      (local.set $i (i32.add (local.get $i) (i32.const 1))) (br $l)))" % (a, g) +
                             "\n    (call $renew (global.get $%s))" % a * (t == "r"))
        else:
            at = "(i64.extend_i32_u (local.get $i))" if self.mem64 else "(local.get $i)"
            size = 8 if self.kind != "f32" else 4
            for m in range(self.mems):
                mm = "$m1 " if m else ""
                st = {"int": "(i32.store %s%s (call $int (i32.shr_u (local.get $i) (i32.const 10))))" % (mm, at),
                      "f32": "(f32.store %s (f32.demote_f64 (call $float)))" % at,
                      "f64": "(f64.store %s (call $float))" % at}[self.kind]
                init.append("(local.set $i (i32.const 0)) (loop $l\n      %s\n      (br_if $l (i32.lt_u (local.tee $i "
                            "(i32.add (local.get $i) (i32.const %d))) (i32.const %d))))" % (
                                st, 4 if self.kind == "int" else size, PAGE))
                ld = {"int": "(i64.load %s%s)" % (mm, at), "f32": "(call $hf (f64.promote_f32 (f32.load %s)))" % at,
                      "f64": "(call $hf (f64.load %s))" % at}[self.kind]
                hash_.append("(local.set $i (i32.const 0)) (loop $l\n      (local.set $h (call $mix (local.get $h) %s))"
                             "\n      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const %d))) "
                             "(i32.const %d))))" % (ld, size, PAGE))
        if self.lists:
            init.append("(global.set $list (struct.new $list (i32.const %d) %s))" % (
                self.r.choice((0, 1, 7, 16, 40, 60, 90)), " ".join("(global.get $%s)" % a for a in sorted(self.arrs))))
            hash_.append("(local.set $h (call $mix (local.get $h) (i64.extend_i32_u (struct.get $list $size (global.get $list)))))")
        out.append("  (func $init (local $i i32)\n    %s)\n  (start $init)" % "\n    ".join(init))
        out.append('  (func (export "state") (result i64) (local $i i32) (local $h i64)\n'
                   "    (local.set $h (i64.add (global.get $g64) (i64.extend_i32_u (global.get $g32))))\n"
                   "    %s\n    (local.get $h))" % "\n    ".join(hash_))
        return "\n".join(out + fns) + ")\n"


def make(seed, kind):
    """the module and the runs: each a list of calls (function, n, k)"""
    r = random.Random(seed)
    m = Module(r, kind)
    text = m.module()
    runs = []
    for _ in range(5):
        calls = []
        for _ in range(2):
            n = r.choice((0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 23, 31, 32, 33, 40, 63, 64, 65, 70, -1) +
                         (127, 128, 129, 200, 255, 257, 300) * (2 * m.many))
            k = r.choice((0, 1, 2, 3, 5, 8, 100, 200, 255, 1 << 20, -1, -7, 0x7fffffff))
            order = list(range(m.nfn))
            r.shuffle(order)
            calls += [(e, 255 if n < 0 and e in m.unsigned else n, k) for e in order]
        runs.append(calls)
    return text, runs


def levels(seed, gc):
    """what a module is compiled with beside the reference: the flags, whether
    a program over objects (gc) tests what the optimiser took for granted, and
    the collector's settings it runs with"""
    r = random.Random(seed ^ 0x5a5a)
    off = some_off(r, OFF)
    more = (r.choice((EXACT_O3, EXACT_O3 + " -fexact-trap", "-O1", "-O2 -fno-guard-pages",
                      "-O2 -fexact-trap -fno-guard-pages", "-O2 " + off, "-O2 -fexact-trap " + off)),
            {"WARMC_GC_STRESS": "1", "WARMC_GC_RELOCATE_ALL": "1"} if r.random() < .3 else {})
    return [("-O2", False, {}), ("-O2 -fexact-trap", gc and r.random() < .5, {}),
            (more[0], gc and r.random() < .5, more[1])]


REFERENCE = "-O0 -fexact-trap"


class Loops(fuzzrun.Runner):
    name, option, families = "loops", "kind", ("int", "f32", "f64", "gc")
    make = staticmethod(make)

    @classmethod
    def text(cls, seed, family):
        return cls.make(seed, family)[0]

    @staticmethod
    def argv(calls):
        return [x for e, n, k in calls for x in ("e%d" % e, str(n), str(k), "--", "state", "--")][:-1]

    def answers(self, exe, calls, gc={}):
        """what each call of a run answers, and `state` after it; a call that
        traps, the trap"""
        q = self.run([exe, "--catch"] + self.argv(calls), gc, stderr=subprocess.STDOUT)
        if not q:
            return ["no end"]
        out = [l for l in q.stdout.split("\n") if l]
        if len(out) != 2 * len(calls):
            out.append("exit code %d" % q.returncode)
        return out

    def against_wasmtime(self, text, runs, want, wast):
        w = [text.replace("(module", "(module definition $M", 1)]
        for i, (calls, ws) in enumerate(zip(runs, want)):
            w.append("(module instance $I%d $M)" % i)
            for j, (e, n, k) in enumerate(calls):
                inv = '(invoke $I%d "e%d" (i32.const %d) (i32.const %d))' % (i, e, n, k)
                got, state = ws[2 * j], ws[2 * j + 1]
                w.append('(assert_trap %s "%s")' % (inv, got[6:].removesuffix(" executed")) if got.startswith("trap: ") else
                         "(assert_return %s (i64.const %s))" % (inv, got[4:]))
                w.append('(assert_return (invoke $I%d "state") (i64.const %s))' % (i, state[4:]))
        with open(wast, "w") as fh:
            fh.write("\n".join(w) + "\n")
        q = self.wasmtime(["wast", "-W", "gc=y,function-references=y,exceptions=y,multi-memory=y,memory64=y", wast])
        if q and q.returncode:
            raise Wrong(REFERENCE + " is not wasmtime's", q.stderr.strip()[:600])

    def check(self, seed, text, wat, exe):
        runs = self.make(seed, self.a.family)[1]
        self.compile(wat, exe, REFERENCE)
        want = [self.answers(exe, c) for c in runs]
        # what moves references once more, for as long as some cycles take
        long = [c for run in runs for c in run] * 20 if "(call $renew " in text else []
        lasting = self.answers(exe, long) if long else []
        for c, ws in zip(runs, want):
            if len(ws) != 2 * len(c):
                raise Wrong(REFERENCE + " does not answer", "%s\n%s" % (c, "\n".join(ws[-3:])))
        if self.a.wasmtime:
            self.against_wasmtime(text, runs, want, wat + ".wast")
        for flags, check, gc in levels(seed, "(type $box " in text):
            self.compile(wat, exe, flags, check)
            if seed % 2:
                self.other(wat, exe, flags)
            for c, ws in zip(runs, want):
                got = self.answers(exe, c, gc)
                if "-fexact-trap" not in flags:     # up to the first trap
                    upto = next((i + 1 for i, x in enumerate(ws) if x.startswith("trap")), len(ws))
                    ws, got = ws[:upto], got[:upto]
                if got != ws:
                    i = next((i for i, (x, y) in enumerate(zip(got, ws)) if x != y), min(len(got), len(ws)))
                    e, n, k = c[min(i // 2, len(c) - 1)]
                    raise Wrong("wrong at " + " ".join([flags] + ["WARMC_CHECK_TYPES=1"] * check +
                                                       ["%s=%s" % kv for kv in gc.items()]),
                                "%s e%d(%d, %d), call %d of %s: %s, -O0 %s" % (
                                    "the state after" if i % 2 else "the answer of", e, n, k, i // 2,
                                    " ".join("e%d(%d,%d)" % x for x in c),
                                    got[i] if i < len(got) else "nothing", ws[i] if i < len(ws) else "nothing"))
            if long and "-fexact-trap" in flags:
                gc = fuzzrun.beside(seed)
                got = self.answers(exe, long, gc)
                if got != lasting:
                    i = next((i for i, (x, y) in enumerate(zip(got, lasting)) if x != y), min(len(got), len(lasting)))
                    raise Wrong("wrong at " + " ".join([flags] + ["WARMC_CHECK_TYPES=1"] * check + ["%s=%s" % kv for kv in gc.items()]),
                                "answer %d of the calls twenty times over: %s, -O0 %s" % (
                                    i, got[i] if i < len(got) else "nothing", lasting[i] if i < len(lasting) else "nothing"))
        if self.warmrun and seed % 3 == 0:
            self.through_jit(seed, wat, runs, want)
        return sum(len(c) for c in runs), sum(w.startswith("trap") for ws in want for w in ws)

    def through_jit(self, seed, wat, runs, want):
        """two of the runs in the JIT, whose code lies elsewhere, among the
        host's, and traps another way"""
        r = random.Random(seed ^ 0x3c3c)
        flags = r.choice(("-O2", "-O2", "-O2 -fexact-trap", "-O2 -fno-guard-pages", EXACT_O3, "-O1", "-O0",
                          "-O2 " + some_off(r, OFF)))
        env = {"WARMC_GC_STRESS": "1", "WARMC_GC_VERIFY": "1"} if r.random() < .3 else {}
        if r.random() < .3:
            env["WARMC_JIT_VENEERS"] = "1"
        for c, ws in r.sample(list(zip(runs, want)), 2):
            q = self.jit(wat, flags, self.argv(c), env)
            got = [l for l in q.stdout.split("\n") if l] if q else ["no end"]
            ws = ws[:next((i + 1 for i, x in enumerate(ws) if x.startswith("trap")), len(ws))]
            if got != ws:
                i = next((i for i, (x, y) in enumerate(zip(got, ws)) if x != y), min(len(got), len(ws)))
                raise Wrong("wrong in the JIT at " + " ".join([flags] + ["%s=%s" % kv for kv in env.items()]),
                            "answer %d of %s: %s, -O0 %s" % (i, " ".join("e%d(%d,%d)" % x for x in c),
                                got[i] if i < len(got) else "nothing", ws[i] if i < len(ws) else "nothing"))


if __name__ == "__main__":
    sys.exit(fuzzrun.main(Loops, __doc__))

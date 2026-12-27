#!/usr/bin/env python3
"""Writes test/cases_opt/unroll_rows.wat: small counted loops one after the other
that hand values round and on to the next, and what each function answers, worked
out here."""
import random, sys

M = (1 << 64) - 1
ARGS = [(5, 7), (0, 1), (-1, 1 << 40), (1 << 63, 3)]


class Fn:
    """a function of two i64s: statements in the order they run, a loop a pair
    of how often it runs and its statements.  ("v", a) is local v, a number a
    constant; a statement sets a local to one of these or to the sum of two"""

    def __init__(self, name, body, ret, note=None, args=ARGS):
        self.name, self.body, self.ret, self.note, self.args = name, body, ret, note, args
        self.vars, self.loops = [], 0

    def run(self, x, y):
        env = {"x": x & M, "y": y & M}
        get = lambda e: env.get(e, 0) if isinstance(e, str) else e & M

        def go(ss):
            for s in ss:
                if s[0] == "loop":
                    for _ in range(s[1]):
                        go(s[2])
                elif s[0] == "call":
                    pass
                else:
                    env[s[0]] = sum(map(get, s[1:])) & M
        go(self.body)
        out = 0
        for v in self.ret:
            out = (out * 31 + get(v)) & M
        return out - (1 << 64) if out >> 63 else out

    def text(self):
        def expr(e):
            if isinstance(e, str):
                if e not in self.vars and e not in "xy":
                    self.vars.append(e)
                return "(local.get $%s)" % e
            return "(i64.const %d)" % e

        def go(ss, ind):
            out = []
            for s in ss:
                if s[0] == "loop":
                    n = self.loops
                    self.loops += 1
                    out += ["(local.set $i%d (i32.const 0))" % n, "(loop $l%d" % n]
                    out += ["  " + l for l in go(s[2], ind)]
                    # (a number of rounds the module does not know)
                    top = "(i32.const %d)" % s[1] if len(s) < 4 else "(i32.add (i32.load (i32.const 0)) (i32.const %d))" % s[1]
                    out += ["  (br_if $l%d (i32.lt_u (local.tee $i%d (i32.add (local.get $i%d) (i32.const 1))) %s)))" % (n, n, n, top)]
                elif s[0] == "call":
                    out.append("(call $nothing)")
                else:
                    a = [expr(e) for e in s[1:]]
                    expr(s[0])
                    out.append("(local.set $%s %s)" % (s[0], a[0] if len(a) == 1 else "(i64.add %s %s)" % tuple(a)))
            return out
        body = go(self.body, 0)
        ret = "(i64.const 0)"
        for v in self.ret:
            ret = "(i64.add (i64.mul %s (i64.const 31)) %s)" % (ret, expr(v)) if ret != "(i64.const 0)" else expr(v)
        loc = ["(local $%s i64)" % v for v in self.vars] + ["(local $i%d i32)" % n for n in range(self.loops)]
        return "  (func (export \"%s\") (param $x i64) (param $y i64) (result i64)\n    %s\n    %s\n    %s)\n" % (
            self.name, " ".join(loc), "\n    ".join(body), ret)


def named():
    late = lambda n, a, b, z, *m: ("loop", n, [(a, b), (b, z)], *m)        # a is what b was a round before
    return [
        Fn("params", [("b", "x"), late(4, "a", "b", "y"), late(2, "p", "q", "a")], ["p"],
           "a value the first loop's params hand on, a round late, and the second again"),
        Fn("made", [("b", "x"), ("loop", 4, [("a", "b", 1), ("b", "a", "y")]), late(2, "p", "q", "a"), late(3, "s", "t", "b")],
           ["p", "s", "q"], "one the first loop makes"),
        Fn("three", [("b", "x"), late(4, "a", "b", "y"), late(3, "c", "d", "a"), late(2, "e", "f", "c")], ["e", "f"],
           "three loops, each a round late"),
        Fn("four", [("b", "x"), late(2, "a", "b", "y"), late(2, "c", "d", "a"), late(2, "e", "f", "c"), late(2, "g", "h", "e")],
           ["g", "e", "c"], "four"),
        Fn("one", [("a", "x"), ("b", "y"), ("loop", 2, [("t", "a"), ("a", "b"), ("b", "t", 1)])], ["a", "b", "t"],
           "two values of one loop that change places: what the copy before the last had"),
        Fn("ring", [("a", "x"), ("b", "y"), ("loop", 2, [("t", "a"), ("a", "b"), ("b", "c"), ("c", "t")]),
                    ("loop", 2, [("t", "b"), ("b", "a"), ("a", "c"), ("c", "t")])], ["a", "b", "c", "t"],
           "three that go round, in two loops"),
        Fn("between", [("b", "x"), late(4, "a", "b", "y"), ("loop", 3, [("call",), ("c", "d"), ("d", "a")]), late(2, "e", "f", "c")],
           ["e", "c"], "a loop between them that is not copied"),
        Fn("rounds", [("b", "x"), late(3, "a", "b", "y", "?"), late(2, "p", "q", "a"), late(6, "s", "t", "p", "?")], ["p", "s"],
           "rounds the module does not know, ahead of a loop and behind it"),
        Fn("outer", [("b", "x"), ("loop", 3, [late(4, "a", "b", "y"), late(2, "p", "q", "a"), ("b", "p", 1), ("q", "a", 3)])],
           ["p", "b", "a"], "both in a third loop, which takes them round"),
        Fn("long", [("b", "x"), late(8, "a", "b", "y"), late(16, "p", "q", "a"), late(8, "s", "t", "p")], ["s", "p", "a"],
           "more rounds than copies"),
    ]


def rand(r, k):
    """a row of loops over a few locals, each set to one of them, a param, a constant or a sum"""
    V = ["a", "b", "c", "d", "e"][:r.randint(3, 5)]
    val = lambda: r.choice(V + V + ["x", "y", r.randrange(100)])
    body = [(v, r.choice(("x", "y", r.randrange(9)))) for v in V if r.random() < .6]
    for _ in range(r.randint(2, 4)):
        ss = [(r.choice(V), val()) if r.random() < .75 else (r.choice(V), val(), val()) for _ in range(r.randint(2, 5))]
        body.append(("loop", r.choice((2, 2, 3, 4, 4, 5, 8)), ss, *(["?"] if r.random() < .12 else [])))
    return Fn("row%d" % k, body, r.sample(V, r.randint(1, len(V))), args=ARGS[:3])


def main(path):
    r = random.Random(20)
    fns = named() + [rand(r, k) for k in range(30)]
    with open(path, "w") as f:
        f.write(""";; Small loops of a known number of rounds, one after the other, that hand
;; values round and on (opt.c pass_unroll, unroll_reads).  What code behind an
;; unrolled loop reads is what the loop's last copy had.  That may be a value
;; of the loop before, unrolled too, and so what its last copy had.  Written
;; by test/gen_unroll_rows.py, which works out the answers.
;;
""")
        for fn in fns:
            if fn.note:
                f.write(";;   %-8s %s\n" % (fn.name, fn.note))
        f.write(";;   row0 .. row%d  loops and assignments at random\n;;\n;; stats -O2: unrolled=88 unr_guarded=21\n;;\n"
                % (len(fns) - len(named()) - 1))
        for fn in fns:
            for x, y in fn.args:
                x, y = (v - (1 << 64) if v >> 63 == 1 else v for v in (x, y))
                f.write(";; run: %s %d %d => i64:%d\n" % (fn.name, x, y, fn.run(x, y)))
        f.write("(module\n  (memory 1)\n  (func $nothing (i32.store (i32.const 8) (i32.const 1)))\n")
        for fn in fns:
            f.write(fn.text())
        f.write(")\n")


if __name__ == "__main__":
    main(sys.argv[1])

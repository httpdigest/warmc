"""test/cases_opt/global_nests.wat: a global read at the heads of loops and
written in the innermost of them.  The module's header says what each
function is; the answers are worked out here.

  python3 test/gen_global_nests.py test/cases_opt/global_nests.wat
"""
import sys

START, PUT = 5, 7

# name, loops, the loops (from 1, outermost) whose heads read $g, the way the
# innermost writes it (None: it does not)
NESTS = [("set8", 8, (1,), "set"), ("set9", 9, (1,), "set"), ("set12", 12, (1, 3), "set"),
         ("call9", 9, (1,), "call"), ("only12", 12, (1, 12), None), ("only3", 3, (1, 3), None)]
RUNS = [("set8", 0, 1, 2), ("set9", 0, 1, 2), ("set12", 0, 1, 2), ("call9", 0, 1, 2),
        ("only12", 0, 1), ("only3", 0, 3), ("late9", 0, 1, 2)]


def s32(v):
    return (v & 0xffffffff) - (1 << 32 if v & 1 << 31 else 0)


class Nest:
    """what a nest comes to: each loop's head reads, if it is one that does,
    then tests its counter"""
    def __init__(self, loops, reads, write, n):
        self.loops, self.reads, self.write, self.n = loops, reads, write, n
        self.g, self.a = START, 0
        self.loop(1)

    def loop(self, k):
        for i in range(self.n + 1):
            if k in self.reads:
                self.a = (self.a * 3 + self.g) & 0xffffffff
            if i == self.n:
                break
            if k < self.loops:
                self.loop(k + 1)
            elif self.write:
                self.g = PUT


def nest(loops, reads, write):
    out = []
    for k in range(1, loops + 1):
        out.append("    (local.set $i%d (i32.const 0)) (block $x%d (loop $l%d" % (k, k, k))
        if k in reads:
            out.append("      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))")
        out.append("      (br_if $x%d (i32.ge_u (local.get $i%d) (local.get $n)))"
                   " (local.set $i%d (i32.add (local.get $i%d) (i32.const 1)))" % (k, k, k, k))
    if write == "set":
        out.append("      (global.set $g (i32.const %d))" % PUT)
    elif write:
        out.append("      (call $put (local.get $n))")
    out.append("    " + " ".join("(br $l%d)))" % k for k in range(loops, 0, -1)))
    return "\n".join(out)


def function(name, loops, body):
    return ("  (func (export \"%s\") (param $n i32) (result i32) (local $a i32)%s\n"
            "    (global.set $g (i32.const %d))\n%s\n    (local.get $a))\n"
            % (name, "".join(" (local $i%d i32)" % k for k in range(1, loops + 1)), START, body))


def main():
    out = ["""\
;; A global read at a loop's head and written in a loop inside.  opt.c
;; pass_memopt takes it for what the ways in are known to hold, and news of a
;; write in the innermost of N loops that exit at their tops goes one loop
;; outwards a sweep: eight loops are as many as its sweeps settle.  setN and
;; callN read it in the outermost loop, set12 in the third as well, and write
;; it in the innermost or call what does.  Nothing in onlyN writes it: its
;; value is known in every loop, however deep.  late9 writes it again after
;; the nest, and what it reads then is what it wrote, settled or not.
;; test/gen_global_nests.py makes the module and works out the answers.
;;
;; stats -O2: loads_fwd=6
"""]
    fns = {}
    for name, loops, reads, write in NESTS:
        fns[name] = (lambda n, l=loops, r=reads, w=write: Nest(l, r, w, n).a)
    fns["late9"] = lambda n: Nest(9, (1,), "set", n).a * 3 + 2 * 11
    for name, *args in RUNS:
        for n in args:
            out.append(";; run: %s %d => i32:%d\n" % (name, n, s32(fns[name](n))))
    out.append("""(module
  (global $g (mut i32) (i32.const 0))
  (func $put (param $d i32)
    (if (i32.gt_s (local.get $d) (i32.const 100)) (then (call $put (i32.sub (local.get $d) (i32.const 1)))))
    (global.set $g (i32.const %d)))
""" % PUT)
    for name, loops, reads, write in NESTS:
        out.append(function(name, loops, nest(loops, reads, write)))
    out.append(function("late9", 9, nest(9, (1,), "set") + """
    (global.set $g (i32.const 11))
    (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (i32.add (global.get $g) (global.get $g))))"""))
    out.append(")\n")
    open(sys.argv[1], "w").write("".join(out))


main()

"""test/cases_opt/merge_walks.wat: what the walks over the ways into a block
find through many merges in a row, for all that bounds them: the loops
copied for a counter that steps up in some arms and stays in others (opt.c
bv_mono), and the greatest value five tables hand on (ir.c ir_value_max).  The
module's header says which function is for what; every answer is worked out
here.  What the walks take where the ways are many is test/run_walks.py's.

  python3 test/gen_merge_walks.py test/cases_opt/merge_walks.wat
"""
import sys

M32 = (1 << 32) - 1
LEN = 100


def noise(n, x=1):
    out = []
    for _ in range(n):
        x = (x * 1103515245 + 12345) & 0x7fffffff
        out.append(x >> 16 & 0xff)
    return bytes(out)


MEM = noise(32)


def s32(v):
    v &= M32
    return v - (1 << 32) if v >> 31 else v


BYTE = "(i32.load8_u (i32.and (i32.add (local.get $p) (i32.const %d)) (i32.const 31)))"


def step(name, merges, inner=False, down=-1, tables=0):
    """the sum of a[i] for i from its argument below n, i up by one or not:
    by merges ifs, each of which asks four bits of a byte (down: steps down
    by one there), twice over in a loop of their own (inner), or by tables of
    eight ways, two of which step"""
    o = ['  (func $%s (export "%s") (param $n i32) (param $p i32) (param $i i32) (result i32)\n' % (name, name),
         "    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))\n"
         "    (local.set $a (call $fill))\n"
         "    (block $out (loop $l\n"
         "      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))\n"
         "      (local.set $t (i32.add (local.get $t) (i32.const 1)))\n"
         "      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))\n"
         "      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))\n"
         "      (local.set $j (local.get $i))\n"]
    if inner:
        o.append("      (local.set $m (i32.const 2))\n      (loop $r\n")
    for k in range(merges):
        o.append("      (if (i32.eq (i32.and " + BYTE % k + " (i32.const 15)) (i32.const %d))\n" % (k * 7 & 15) +
                 "        (then (i32.store offset=64 (local.get $p) (local.get $s))\n"
                 "              (local.set $j (i32.add (local.get $i) (i32.const %d)))))\n" % (-1 if k == down else 1))
    for k in range(tables):
        o.append("      (block $o%d (block $s%d (br_table %s\n" % (k, k, " ".join("$%s%d" % ("os"[w % 4 == 1], k) for w in range(8))) +
                 "          (i32.and " + BYTE % k + " (i32.const 7))))\n"
                 "        (i32.store offset=64 (local.get $p) (local.get $s))\n"
                 "        (local.set $j (i32.add (local.get $i) (i32.const 1))))\n")
    next_p = "(local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))"
    if inner:
        o.append("      %s\n"
                 "      (br_if $r (local.tee $m (i32.sub (local.get $m) (i32.const 1)))))\n" % next_p)
    o.append("      %s\n"
             "      (local.set $i (local.get $j))\n"
             "      (br $l)))\n"
             "    (local.get $s))\n" % next_p)

    def model(n, p, i):
        t = s = 0
        while t < 300:
            t += 1
            if i >= n:
                break
            if not 0 <= i < LEN:
                return "trap: out of bounds array access"
            s += i * i
            j = i
            for _ in range(2 if inner else 1):
                for k in range(merges):
                    if MEM[(p + k) & 31] & 15 == k * 7 & 15:
                        j = i + (-1 if k == down else 1)
                for k in range(tables):
                    if MEM[(p + k) & 31] & 3 == 1:
                        j = i + 1
                p = (p + 1) & 31
            if inner:
                p = (p + 1) & 31
            i = j
        return "i32:%d" % s32(s)
    args = [(60, 0, 0), (99, 5, 40), (100, 17, 88), (7, 3, 7), (120, 9, 80), (50, 11, -1)]
    return "".join(o), [(name,) + a + (model(*a),) for a in args]


def most():
    """two bytes that five tables of four ways swap or not, by two bits each
    of an argument, both indexes of an array of 256"""
    name = "most5"
    swap = ("    (block $o%d (block $s%d\n"
            "        (br_table $o%d $s%d $o%d $s%d (i32.and (i32.shr_u (local.get $q) (i32.const %d)) (i32.const 3))))\n"
            "      (local.get $x) (local.set $x (local.get $y)) (local.set $y))\n")
    o = ('  (func $%s (export "%s") (param $p i32) (param $q i32) (result i32)\n' % (name, name) +
         "    (local $x i32) (local $y i32) (local $a (ref $A))\n"
         "    (local.set $a (array.new_default $A (i32.const 256)))\n"
         "    (local.set $x (i32.load8_u (local.get $p)))\n"
         "    (local.set $y (i32.load8_u offset=1 (local.get $p)))\n" +
         "".join(swap % (k, k, k, k, k, k, 2 * k) for k in range(5)) +
         "    (array.set $A (local.get $a) (local.get $x) (i32.const 9))\n"
         "    (array.set $A (local.get $a) (local.get $y) (i32.const 7))\n"
         "    (i32.add (i32.shl (local.get $x) (i32.const 8)) (array.get $A (local.get $a) (local.get $x))))\n")

    def model(p, q):
        x, y = MEM[p], MEM[p + 1]
        for k in range(5):
            if q >> 2 * k & 1:
                x, y = y, x
        return "i32:%d" % ((x << 8) + (7 if x == y else 9))
    return o, [(name,) + a + (model(*a),) for a in ((0, 0), (3, 0x01), (3, 0x4e), (9, 0x155), (12, 0x1db), (20, 0x2aa))]


HEAD = """\
;; What the walks over the ways into a block find through many merges in a
;; row, from test/gen_merge_walks.py, which works out every answer.
;;
;; A loop whose counter steps up by one in some arms and stays in others is
;; copied behind a test of its bound (opt.c bv_mono), the copy's read left
;; without a check, for as many merges as the prover follows, 15:
;;   step4 step5 step15   so many ifs in a row
;;   step17               two more: neither copied nor proved
;;   round4 round15       in a loop of their own, which hands the counter on
;;                        to itself
;;   tables               three tables of eight ways
;;   down5                one of the five steps down: not copied
;; (the shapes count the one check left and the test of $fill's loop).
;; most5: five tables swap two bytes or not, and neither needs a check as an
;; index of an array of 256 (ir.c ir_value_max).
"""


def main(path):
    fns = [step("step4", 4), step("step5", 5), step("step15", 15), step("step17", 17),
           step("round4", 4, inner=True), step("round15", 15, inner=True), step("tables", 0, tables=3),
           step("down5", 5, down=2), most()]
    with open(path, "w", newline="\n") as f:
        f.write(HEAD)
        f.write(";; stats -O2: bce_versioned=6\n")
        for fn, n in (("most5", 0), ("step5", 2), ("step15", 2), ("step17", 2), ("round15", 2), ("down5", 2)):
            f.write(";; shape: %s b\\.hs=%d\n" % (fn, n))
        for _, runs in fns:
            for r in runs:
                f.write(";; run: %s => %s\n" % (" ".join(map(str, r[:-1])), r[-1]))
        f.write('(module\n  (memory 1)\n  (data (i32.const 0) "%s")\n  (type $A (array (mut i32)))\n'
                "  (global $len (mut i32) (i32.const %d))\n" % ("".join("\\%02x" % b for b in MEM), LEN))
        f.write("  ;; $len long, element q q * q\n"
                "  (func $fill (result (ref $A)) (local $a (ref $A)) (local $q i32)\n"
                "    (local.set $a (array.new_default $A (global.get $len)))\n"
                "    (block $d (loop $l\n"
                "      (br_if $d (i32.ge_u (local.get $q) (array.len (local.get $a))))\n"
                "      (array.set $A (local.get $a) (local.get $q) (i32.mul (local.get $q) (local.get $q)))\n"
                "      (local.set $q (i32.add (local.get $q) (i32.const 1)))\n"
                "      (br $l)))\n"
                "    (local.get $a))\n")
        for text, _ in fns:
            f.write(text)
        f.write(")\n")
    print("wrote %s: %d functions, %d runs" % (path, len(fns), sum(len(r) for _, r in fns)))


if __name__ == "__main__":
    main(sys.argv[1])

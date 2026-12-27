"""test/cases_opt/far_branches.wat: conditional branches that go to a place
their block's other way comes to as well, through a block no code is made for,
in functions whose branches are far.  The module's header says what each
function is; every answer is worked out here.

  python3 test/gen_far_branches.py test/cases_opt/far_branches.wat
"""
import sys

M32 = (1 << 32) - 1

# a condition on p, q and w, p widened: as wasm and here
CONDS = {
    "eq": ("(i32.eq (local.get $p) (local.get $q))", lambda p, q: p == q),
    "lt_u": ("(i32.lt_u (local.get $p) (local.get $q))", lambda p, q: p < q),
    "f64_lt": ("(f64.lt (f64.convert_i32_u (local.get $p)) (f64.convert_i32_u (local.get $q)))", lambda p, q: p < q),
    "any": ("(local.get $p)", lambda p, q: p != 0),
    "none": ("(i32.eqz (local.get $p))", lambda p, q: p == 0),
    "any64": ("(i64.ne (local.get $w) (i64.const 0))", lambda p, q: p != 0),
    "none64": ("(i64.eqz (local.get $w))", lambda p, q: p == 0),
    "bit": ("(i32.and (local.get $p) (i32.const 4))", lambda p, q: p & 4 != 0),
    "no_bit": ("(i32.eqz (i32.and (local.get $p) (i32.const 4)))", lambda p, q: p & 4 == 0),
}

# the first way's three exits -- q is not what it loads, the condition holds,
# it does not -- for every condition, and the second way's two
CALLS = [(4, 5, 6), (4, 5, 5), (4, 0, 5), (4, 9, 5), (4, 3, 5), (0, 8, 5), (0, 42, 5)]
TABLE = [(0, 3), (1, 3), (2, 3), (3, 3), (4, 3), (-1, 3)]

HEAD = """\
;; A conditional branch and the way past it may come to one place, where the
;; way past leads through a block no code is made for: tests that are ors of
;; each other, or the entries of a small br_table.  With far branches, which a
;; function gets whose code a short one does not reach across, the branch is
;; two instructions, one that goes over a jump.  That jump is to the next
;; instruction then, but not one to leave out (isel.c produce_body): what goes
;; over it would go over the first instruction of the place as well.
;;
;; Each function multiplies by 77 there.  $table's tests are of a br_table;
;; the others' last one is of the kind of the name, a compare, a value or a
;; bit of one.  $own's way round its loop ends in a jump of its own to the
;; block after it, which is left out, with far branches as without.
;;
;; From test/gen_far_branches.py, which works out every answer.
;;
;; flags: WARMC_FAR_BRANCH=1 -O0
;; flags: WARMC_FAR_BRANCH=1 -O1
;; flags: WARMC_FAR_BRANCH=1 -O2
;; flags: WARMC_FAR_BRANCH=1 -O3
;; stats -O2 a64: next_jumps=1
;; stats WARMC_FAR_BRANCH=1 -O2 a64: next_jumps=1
;;"""


def word(at):
    return at // 4                      # the memory holds each word's number


def answer(cond, a, p, q):
    v = word(16 + (a & 60)) if a else word(128 + (p & 60))
    return v * 77 + q & M32


def s32(v):
    return v - (1 << 32) if v >> 31 else v


def wat(name, cond):
    return """\
  (func (export "%s") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) %s))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))""" % (name, cond)


TABLE_WAT = """\
  (func (export "table") (param $i i32) (param $x i32) (result i32)
    (local $t i32)
    (local.set $t (local.get $i))
    (block $out (block $one (block $two (block $zero
      (br_table $zero $two $out $one $one (local.get $i)))
      (if (local.get $i) (then) (else (local.set $t (i32.const 0)))))
      (br $out)))
    (i32.add (i32.mul (local.get $x) (i32.const 77)) (local.get $t)))"""


OWN_WAT = """\
  (func (export "own") (param $n i32) (result i32)
    (local $a i32) (local $b i32) (local $t i32)
    (local.set $b (i32.const 1))
    (block $done
      (loop $l
        (br_if $done (i32.le_s (local.get $n) (i32.const 0)))
        (local.set $t (i32.add (local.get $a) (local.get $b)))
        (local.set $a (local.get $b))
        (local.set $b (local.get $t))
        (local.set $n (i32.sub (local.get $n) (i32.const 1)))
        (br $l)))
    (i32.add (i32.mul (local.get $a) (i32.const 77)) (local.get $b)))"""


def own(n):
    a, b = 0, 1
    for _ in range(n):
        a, b = b, a + b
    return a * 77 + b


def main():
    runs = [";; run: %s %d %d %d => i32:%d" % (n, a, p, q, s32(answer(c, a, p, q)))
            for n, c in CONDS.items() for a, p, q in CALLS]
    runs += [";; run: table %d %d => i32:%d" % (i, x, s32(x * 77 + i & M32)) for i, x in TABLE]
    runs += [";; run: own %d => i32:%d" % (n, own(n)) for n in (0, 1, 2, 10)]
    data = "".join("\\%02x\\00\\00\\00" % i for i in range(64))
    body = ["(module", "  (memory 1)", "  (data (i32.const 0) \"%s\")" % data]
    body += [wat(n, c[0]) for n, c in CONDS.items()] + [TABLE_WAT, OWN_WAT]
    with open(sys.argv[1], "w") as fh:
        fh.write("\n".join([HEAD] + runs + body) + ")\n")


if __name__ == "__main__":
    main()

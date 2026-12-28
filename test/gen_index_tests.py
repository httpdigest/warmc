"""test/cases_opt/index_tests.wat: loops over arrays that go on while a counter is
not its bound, and that test each index themselves (opt.c bv_loop's BvTst).
The module's header says what each function is; wateval.py works out every
answer.

  python3 test/gen_index_tests.py test/cases_opt/index_tests.wat
"""
import sys

from gen_ne_loops import MAX, NE_C, NE_I, Fns, write

# as Kotlin's arrays do it: another answer below 0, and from the length on
LOW = "(if (i32.lt_s %s (i32.const 0)) (then (return (i64.const -9))))"
HIGH = "(if (i32.ge_s %s (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s))))))"
GET = "(local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) %s)))"
LOCALS, AHEAD = " (local $o (ref $i32)) (local $p (ref $i32))", "(local.set $o (ref.as_non_null (local.get $a)))"
C = "(local.get $c)"
OFF = lambda k: "(i32.add %s (i32.const %d))" % (C, k)
# to the end, past it, from the bound on, from past it, from below 0, and none
UP_C = [(9, 0, 8), (9, 0, 9), (9, 3, 3), (9, 4, 3), (9, -1, 5), (-1, 0, 3)]
UP_I = [(9, 0, 9), (9, 0, 10), (9, 3, 3), (9, 4, 3), (9, -1, 5)]
DOWN_C = [(9, 8, 0), (9, 9, 0), (9, 3, 3), (9, 3, 4), (9, 5, -1), (9, MAX, 0)]


def cases():
    F = Fns()

    def own(name, shape, test, runs, tests=(LOW, HIGH), get=GET, at=("{x}",), ahead="", first=AHEAD, **more):
        F.loop(name, shape, test, runs, ahead=first + ahead, locals=LOCALS,
               body=" ".join(t % x for x in at for t in (*tests, get)), **more)

    own("up", "first", NE_C, UP_C)
    own("until", "last", NE_I, UP_I)
    own("down", "first", NE_C, DOWN_C, down=True)
    own("once", "first", NE_C, UP_C[:5], tests=("(if (i32.ge_u %s (array.len (local.get $o))) (then (return (i64.const -7))))",))
    own("near", "first", NE_C, [(9, 1, 7), (9, 1, 8), (9, 0, 5), (9, 3, 2)], at=(OFF(-1), "{x}", OFF(1)), grid=False, vec=False)
    own("near_down", "first", NE_C, [(9, 7, 1), (9, 8, 1), (9, 5, 0), (9, 2, 3)], at=(OFF(1), "{x}", OFF(-1)), grid=False, vec=False, down=True)
    own("ahead", "first", NE_C, [(9, 0, 7), (9, 0, 8), (9, -1, 4), (9, -2, 4)], at=(OFF(1),), grid=False)
    # b, of five
    own("two", "first", NE_C, [(9, 0, 4), (9, 0, 5), (9, 2, 4), (4, 0, 4), (4, 0, 3)], grid=False,
        ahead=" (local.set $p (ref.as_non_null (call $ints (i32.const 5) (i32.const 9))))",
        more=" ".join(x.replace("$o", "$p") for x in (LOW % C, HIGH % C, GET % C)))
    own("maybe", "first", NE_C, [(9, 0, 8), (9, 0, 9), (9, 0, 5), (-1, 0, 3), (-1, 0, 4)], first="", grid=False, vec=False,
        tests=("(if (i32.eq (i32.xor %s (local.get $m)) (i32.const 3)) (then (return (i64.const -3))))", LOW.replace("$o", "$a"), HIGH.replace("$o", "$a")), get=GET.replace("$o", "$a"))
    # and what is not answered, or no reason for a copy
    own("wraps", "first", NE_C, [(9, 0, 0), (9, 0, 5), (9, 3, 5)], tests=(LOW % ("(i32.add %%s (i32.const %d))" % MAX), LOW, HIGH), grid=False, vec=False)
    own("floor", "first", NE_C, [(9, 3, 8), (9, 3, 9), (9, 2, 8), (9, 0, 8)], tests=("(if (i32.lt_s %s (i32.const 3)) (then (return (i64.const -4))))", HIGH), grid=False)
    own("limit", "first", NE_C, [(9, 0, 5), (9, 0, 8), (9, 4, 3)], copied=False, grid=False,
        tests=("(if (i32.ge_s %s (i32.sub (array.len (local.get $b)) (i32.const 2))) (then (return (i64.const -5))))",),
        get="(local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) %s))")
    own("leave", "leave", NE_C, UP_C[:4], copied=False)
    own("swaps", "first", NE_C, [(9, 0, 4), (9, 0, 5), (9, 2, 4), (4, 0, 4)], copied=False, grid=False,
        ahead=" (local.set $p (ref.as_non_null (call $ints (i32.const 5) (i32.const 9))))",
        more="(local.set $a (local.get $o)) (local.set $o (local.get $p)) (local.set $p (ref.as_non_null (local.get $a)))")
    # a[i + 1], for the shapes
    F.text.append('''  (func $pinned (export "pinned") (param $n i32) (param $i i32) (param $m i32) (result i64)
    (local $o (ref $i32)) (local $c i32) (local $s i32)
    (local.set $o (ref.as_non_null (call $ints (local.get $n) (i32.const 77))))
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      %s
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.extend_i32_u (local.get $s)))''' % " ".join(t % OFF(1) for t in (LOW, HIGH, GET)))
    F.runs += [("pinned", 9, 0, 7), ("pinned", 9, 0, 8), ("pinned", 9, -2, 7)]
    F.copied += 1
    F.vecs += 1
    return F


HEAD = """\
;; Loops over arrays that go on while a counter is not its bound, as those of
;; ne_loops.wat, in a program that tests each index itself and has its own way
;; out for a wrong one, as Kotlin's arrays do (opt.c bv_loop's BvTst), from
;; test/gen_index_tests.py; test/wateval.py works out every answer.  The tests
;; the copy is entered by answer those too: it has none, and is vectorised.
;;
;; NAME n i m is one loop over an array of n (-1: none) from i to m; NAME_all
;; is many of 1 to 40 rounds.  An index below 0 answers -9, one from the length
;; on -100 less the sum.
;;   up until down   goes on while i++ != m, while ++i != m, while i-- != m
;;   once            one test for both, unsigned: -7
;;   near near_down  a[i - 1] + a[i] + a[i + 1]
;;   ahead           a[i + 1] alone
;;   two             a[i] + b[i], b of five
;;   maybe           leaves where i xor m is 3, -3, ahead of a trap for no array
;;   wraps floor     have a test that stays: that i + 2^31 - 1 is not below 0, and
;;                   that i is not below 3
;; and loops with no such copy:
;;   limit           tests i against b's length less two, which is none
;;   leave           leaves by i == m ahead of its step, its first test of i at
;;                   the end by then (rotate_one)
;;   swaps           reads another array in every round
;; pinned: the sign is looked at in the loop of the original alone, the length
;; there and by the tests ahead of the copy.
;; shape: pinned \\stbn?z\\s+w\\d+, #0x1f=1
;; shape: pinned \\sldr\\s+w\\d+, \\[x\\d+, #0x4\\]$=2
"""

if __name__ == "__main__":
    write(sys.argv[1], HEAD, cases())

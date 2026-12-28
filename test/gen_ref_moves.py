"""test/cases_opt/ref_moves.wat: loops that only move references, made one
array.copy or array.fill (opt.c vectorize_one).  The module's header says what
each function is; wateval.py works out every answer.

  python3 test/gen_ref_moves.py test/cases_opt/ref_moves.wat MOVED
"""
import sys

import wateval

PRE = """  (type $box (array (mut i32)))
  (type $refs (array (mut (ref null $box))))
  (type $some (array (mut (ref $box))))
  (type $i31s (array (mut i31ref)))
  ;; $box and $refs by second names, which nothing here is made by
  (type $box2 (array (mut i32)))
  (type $refs2 (array (mut (ref null $box2))))
  (tag $out (param i32))
  (func $mix (param $h i64) (param $v i64) (result i64)
    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const 1099511628211)))
    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
  ;; n boxes, or none at each seventh place; -1 is no array
  (func $new (param $n i32) (param $k i32) (result (ref null $refs)) (local $a (ref null $refs)) (local $i i32)
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $refs))))
    (local.set $a (array.new_default $refs (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (if (i32.rem_u (i32.add (local.get $i) (local.get $k)) (i32.const 7))
        (then (array.set $refs (local.get $a) (local.get $i) (array.new $box (i32.add (i32.mul (local.get $i) (i32.const 1000)) (local.get $k)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $of (param $b (ref null $box)) (result i64)
    (if (result i64) (ref.is_null (local.get $b)) (then (i64.const 5)) (else (i64.extend_i32_u (array.get $box (local.get $b) (i32.const 0))))))
  (func $held (param $a (ref null $refs)) (param $h i64) (result i64) (local $i i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (call $of (array.get $refs (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
"""
I = "(local.get $i)"


def plus(e, k):
    return e if not k else "(i32.%s %s (i32.const %d))" % ("add" if k > 0 else "sub", e, abs(k))


def get(a, i):
    return "(array.get $refs (local.get $%s) %s)" % (a, i)


def put(a, i, v):
    return "(array.set $refs (local.get $%s) %s %s)" % (a, i, v)


class Fns:
    def __init__(self):
        self.text, self.runs = [], []

    def fn(self, name, body, runs, down=False, test="top", past="(i32.const 0)", checks=(), extra=""):
        """rounds i = i0, i0 +- 1 .. of a loop over arrays a and b, b the same as a
        where lb is -2, with a third number p; test as in gen_vec_exits.py.
        runs: (i0, n, la, lb, p)"""
        step = "(local.set $i (i32.%s %s (i32.const 1)))" % ("sub" if down else "add", I)
        end = "(i32.%s %s (local.get $e))" % ({"top": "gt_s" if down else "lt_s", "ne": "ne"}[test], I)
        inner = ["(if %s (then (throw $out %s)))" % (c, I) for c in checks] + body
        if test == "top":
            loop = ["(block $x (loop $l", "  (br_if $x (i32.eqz %s))" % end] + ["  " + b for b in inner] + ["  " + step, "  (br $l)))"]
        else:
            loop = ["(loop $l"] + ["  " + b for b in inner] + ["  " + step, "  (br_if $l %s))" % end]
        self.text.append("\n".join(
            ["  (func $%s (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) %s"
             % (name, extra)] + ["    " + x for x in loop] + ["    %s)" % past,
             "  (func (export \"%s\") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)" % name,
             "    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)",
             "    (local.set $a (call $new (local.get $la) (i32.const 1)))",
             "    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))",
             "    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)",
             "      (call $%s (local.get $a) (local.get $b) (local.get $i) (i32.%s (local.get $i) (local.get $n)) (local.get $p))))))"
             % (name, "sub" if down else "add"),
             "    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))"]))
        self.runs += [(name, *r, *([0] * (5 - len(r)))) for r in runs]


def functions():
    F = Fns()
    fn = F.fn
    some = (0, 1, 22, 23, 24, 25, 26, 31, 32, 33, 70, 90)
    # an array into another, or itself, all of it and past its end
    fn("copy", [put("b", I, get("a", I))], [(0, n, 90, 90) for n in some] + [(0, 60, 90, -2), (0, 91, 90, 200), (0, 91, 200, 90), (7, 60, 70, 70), (0, 40, -1, 90),
                                                                           (0, 40, 90, -1), (0, 0, -1, -1), (-1, 40, 90, 90)])
    fn("copy_dn", [put("b", I, get("a", I))], [(n - 1, n, 90, 90) for n in some if n] + [(89, 90, 90, -2), (90, 40, 90, 200), (30, 32, 90, 90)], down=True)
    fn("copy_ne", [put("b", I, get("a", I))], [(0, n, 90, 90) for n in some if n], test="ne")
    # the element ahead, and the one behind, up and down: only what is read
    # before it is written over is a copy
    for d in (1, 2, 30, 50):
        for down in (False, True):
            i0 = (lambda n: n - 1) if down else (lambda n: 0)
            sfx = "_dn" if down else ""
            fn("ahead%d%s" % (d, sfx), [put("a", I, get("a", plus(I, d)))], [(i0(n), n, 90, 0) for n in (23, 24, 40, 90 - d)] + [(i0(90), 90, 90, 0)], down=down)
            fn("behind%d%s" % (d, sfx), [put("a", plus(I, d), get("a", I))], [(i0(n), n, 90, 0) for n in (23, 24, 40, 90 - d)] + [(i0(90), 90, 90, 0)], down=down)
    # as far apart as p says, of one array or of two
    for down in (False, True):
        fn("apart" + ("_dn" if down else ""), [put("b", I, get("a", "(i32.add %s (local.get $p))" % I))],
           [(70 if down else 20, 50, 100, lb, p) for lb in (-2, 100) for p in (-20, -3, -1, 0, 1, 2, 29)], down=down)
    # and in a loop that sees to its bounds itself, up and down, the number on
    # either side
    for down in (False, True):
        for nm, to, at in (("seen", I, "(i32.add %s (local.get $p))" % I), ("seen_to", "(i32.add %s (local.get $p))" % I, I)):
            fn(nm + ("_dn" if down else ""), [put("b", to, get("a", at))],
               [(70 if down else 20, 50, 100, lb, p) for lb in (-2, 100) for p in (-20, -3, -1, 0, 1, 2, 29)], down=down,
               checks=["(i32.ge_u %s (array.len (local.get $a)))" % at, "(i32.ge_u %s (array.len (local.get $b)))" % to])
    # values from outside the loop
    fn("clear", [put("a", I, "(ref.null $box)")], [(0, n, 90, 0) for n in some] + [(5, 86, 90, 0), (0, 30, -1, 0), (-2, 30, 90, 0)])
    fn("clear_dn", [put("a", I, "(ref.null $box)")], [(n - 1, n, 90, 0) for n in some if n] + [(60, 62, 90, 0)], down=True)
    fn("fill", [put("a", plus(I, 3), "(local.get $v)")], [(0, n, 90, 0) for n in some[:-1]] + [(0, 88, 90, 0)], extra="(local $v (ref null $box))")
    F.text[-1] = F.text[-1].replace("    (block $x (loop $l", "    (local.set $v (array.new $box (i32.const 4711) (i32.const 1)))\n    (block $x (loop $l", 1)
    # what one array holds read and written as of two types, which are one: a
    # copy of another array, and in one array what a round reads of the last
    # one's
    as2 = "(ref.cast (ref null $box2) %s)"
    fn("renamed", [put("b", plus(I, 1), as2 % get("a", I))], [(0, n, 90, lb) for n in (23, 24, 60, 89) for lb in (90, -2)] + [(0, 90, 90, 90)])
    fn("renamed_dn", [put("b", I, as2 % get("a", plus(I, 1)))], [(n - 1, n, 90, lb) for n in (23, 24, 60, 89) for lb in (90, -2)], down=True)
    fn("renamed_ahead", [put("a", I, as2 % get("a", plus(I, 1)))], [(0, n, 90, 0) for n in (23, 24, 60, 89)])
    fn("renamed_behind", [put("a", plus(I, 1), as2 % get("a", I))], [(0, n, 90, 0) for n in (23, 24, 60, 89)])
    # arrays by a name the runtime is not told of: no move
    fn("unnamed", ["(array.set $refs2 (local.get $b) %s (array.get $refs2 (local.get $a) %s))" % (I, I)], [(0, n, 90, lb) for n in (23, 24, 60) for lb in (90, -2)])
    fn("unnamed_clear", ["(array.set $refs2 (local.get $a) %s (ref.null $box))" % I], [(0, n, 90, 0) for n in (23, 24, 60)])
    # what is read past the loop, and tests that leave it
    fn("past", [put("b", I, get("a", I))], [(0, n, 90, 90) for n in (0, 23, 24, 40)], past="(i32.mul %s (i32.const 77))" % I)
    full = "(i32.ge_u %s (array.len (local.get $%s)))"
    fn("tests", [put("b", I, get("a", I))], [(0, 90, la, lb) for la, lb in ((90, 90), (90, 60), (60, 90), (24, 25), (23, 90), (90, 0), (90, -1), (-1, 90), (0, -1), (90, -2))],
       checks=[full % (I, "a"), full % (I, "b")])
    fn("tests_p", [put("a", I, get("a", plus(I, 1)))], [(0, 89, 90, 0, p) for p in (0, 1, 23, 24, 25, 60, 89, 90)] + [(0, 90, 90, 0, 99)],
       checks=["(i32.ge_s %s (local.get $p))" % I])
    # with a cast on the way, which always holds, and with a test, which does not
    fn("cast", [put("a", I, "(ref.cast (ref null $box) %s)" % get("a", plus(I, 1)))], [(0, n, 90, 0) for n in (23, 24, 40, 89)] + [(0, 90, 90, 0)])
    fn("nonnull", [put("b", I, "(ref.as_non_null %s)" % get("a", I))], [(0, 60, 90, 90), (0, 5, 90, 90)])
    # that do more than move: scalar, or a move and the rest
    fn("sums", [put("b", I, get("a", I)), "(local.set $s (i32.add (local.get $s) %s))" % I], [(0, 60, 90, 90), (0, 60, 90, -2)], past="(local.get $s)")
    # (no formula gives the last value of these from the number of rounds)
    fn("xors", [put("b", I, get("a", I)), "(local.set $s (i32.xor (local.get $s) (i32.mul %s (i32.const 0x9E3779B1))))" % I],
       [(0, n, 90, lb) for n in (1, 23, 24, 25, 60) for lb in (90, -2)], past="(local.get $s)")
    fn("xors64", [put("b", I, get("a", I)), "(local.set $w (i64.xor (local.get $w) (i64.mul (i64.extend_i32_u %s) (i64.const 0x9E3779B97F4A7C15))))" % I],
       [(0, n, 90, lb) for n in (1, 23, 24, 25, 60) for lb in (90, -2)], past="(i32.wrap_i64 (i64.shr_u (local.get $w) (i64.const 20)))", extra="(local $w i64)")
    fn("latest", [put("b", I, get("a", I)), "(local.set $s (i32.and %s (local.get $p)))" % I],
       [(0, n, 90, lb, 77) for n in (1, 23, 24, 25, 60) for lb in (90, -2)], past="(local.get $s)")
    fn("on_condition", ["(if (i32.and %s (i32.const 3)) (then %s))" % (I, put("b", I, get("a", I)))], [(0, 60, 90, 90)])
    fn("one_of_two", [put("a", I, "(select (result (ref null $box)) (local.get $v) (ref.null $box) (i32.lt_s %s (local.get $p)))" % I)],
       [(0, 60, 90, 0, p) for p in (0, 1, 30, 60)], extra="(local $v (ref null $box))")
    F.text[-1] = F.text[-1].replace("    (block $x (loop $l", "    (local.set $v (array.new $box (i32.const 4711) (i32.const 1)))\n    (block $x (loop $l", 1)
    fn("two", [put("b", I, get("a", I)), put("a", I, "(ref.null $box)")], [(0, 60, 90, 90), (0, 60, 90, -2)])
    fn("swap", ["(local.set $t %s)" % get("a", I), put("a", I, get("b", I)), put("b", I, "(local.get $t)")], [(0, 60, 90, 90)], extra="(local $t (ref null $box))")
    fn("every2nd", [put("b", I, get("a", "(i32.shl %s (i32.const 1))" % I))], [(0, 40, 90, 90), (0, 40, 90, -2)])
    fn("reversed", [put("b", I, get("a", "(i32.sub (i32.const 89) %s)" % I))], [(0, 90, 90, 90), (0, 90, 90, -2)])
    return F


# Functions of a shape of their own.
OWN = """  ;; ArrayList.remove(0) and add, over and over: what is moved are new objects,
  ;; and ones the collector is moving too
  (func (export "queue") (param $n i32) (param $rounds i32) (result i64) (local $a (ref null $refs)) (local $i i32) (local $r i32) (local $h i64) (local $b (ref null $box))
    (local.set $a (call $new (local.get $n) (i32.const 1)))
    (loop $o
      (local.set $b (array.get $refs (local.get $a) (i32.const 0)))
      (local.set $h (call $mix (local.get $h) (call $of (local.get $b))))
      (local.set $i (i32.const 0))
      (block $x (loop $l
        (br_if $x (i32.ge_s (local.get $i) (i32.sub (local.get $n) (i32.const 1))))
        (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
      (array.set $refs (local.get $a) (local.get $i) (array.new $box (i32.mul (local.get $r) (i32.const 0x9E3779B1)) (i32.const 1)))
      (br_if $o (i32.lt_s (local.tee $r (i32.add (local.get $r) (i32.const 1))) (local.get $rounds))))
    (call $held (local.get $a) (local.get $h)))
  ;; a new array a round, and the one before it left to the collector
  (func (export "grow") (param $n i32) (param $rounds i32) (result i64) (local $a (ref null $refs)) (local $b (ref null $refs)) (local $i i32) (local $r i32)
    (local.set $a (call $new (local.get $n) (i32.const 1)))
    (loop $o
      (local.set $b (array.new_default $refs (i32.add (local.get $n) (i32.const 1))))
      (local.set $i (i32.const 0))
      (block $x (loop $l
        (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
        (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
      (array.set $refs (local.get $b) (i32.rem_u (local.get $r) (local.get $n)) (array.new $box (local.get $r) (i32.const 1)))
      (local.set $a (local.get $b))
      (br_if $o (i32.lt_s (local.tee $r (i32.add (local.get $r) (i32.const 1))) (local.get $rounds))))
    (call $held (local.get $a) (i64.const 0)))
  ;; other kinds of references: no nulls among them, and small numbers, which
  ;; are no objects
  (func (export "some") (param $n i32) (result i64) (local $a (ref $some)) (local $b (ref $some)) (local $i i32) (local $h i64)
    (local.set $a (array.new $some (array.new $box (i32.const 1) (i32.const 1)) (local.get $n)))
    (local.set $b (array.new $some (array.new $box (i32.const 2) (i32.const 1)) (local.get $n)))
    (loop $l
      (array.set $some (local.get $a) (local.get $i) (array.new $box (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (array.set $some (local.get $b) (local.get $i) (array.get $some (local.get $a) (local.get $i)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (call $mix (local.get $h) (call $of (array.get $some (local.get $b) (local.get $i)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func $i31s (param $n i32) (result (ref $i31s)) (local $a (ref $i31s)) (local $i i32)
    (local.set $a (array.new_default $i31s (local.get $n)))
    (loop $l
      (array.set $i31s (local.get $a) (local.get $i) (ref.i31 (i32.mul (local.get $i) (i32.const 0x01000193))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $a))
  (func (export "i31s") (param $n i32) (result i64) (local $a (ref null $i31s)) (local $i i32) (local $h i64)
    (local.set $a (call $i31s (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (i32.sub (local.get $n) (i32.const 1))))
      (array.set $i31s (local.get $a) (local.get $i) (array.get $i31s (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (i31.get_u (array.get $i31s (local.get $a) (local.get $i))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  ;; an array's length is where these end, so that nothing but the stride of
  ;; what they clear keeps them from being an array.fill
  (func (export "clear_2nd") (param $n i32) (result i64) (local $a (ref null $refs)) (local $i i32)
    (local.set $a (call $new (local.get $n) (i32.const 1)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.add (local.get $i) (i32.const 2)))
      (br $l)))
    (call $held (local.get $a) (i64.const 0)))
  (func (export "clear_4th") (param $n i32) (result i64) (local $a (ref null $refs)) (local $i i32)
    (local.set $a (call $new (local.get $n) (i32.const 1)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br $l)))
    (call $held (local.get $a) (i64.const 0)))
  ;; what array.copy of references does by itself: all of up to 21, to at most
  ;; ten places ahead or behind
  (func (export "moved") (result i64) (local $a (ref null $i31s)) (local $d i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $d
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (call $i31s (i32.const 42)))
        (array.copy $i31s $i31s (local.get $a) (local.get $d) (local.get $a) (i32.const 10) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (i31.get_u (array.get $i31s (local.get $a) (local.get $i))))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 42))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 22))))
      (br_if $d (i32.ne (local.tee $d (i32.add (local.get $d) (i32.const 1))) (i32.const 21))))
    (local.get $h))
"""
# storage type: the value an array holds, the one it is filled with, and an
# element as a number
FILLS = {"i8": ("(i32.const 0x01020304)", "(i32.const 0x9A8BFCED)", "(i64.extend_i32_u (array.get_u $x_i8 %s))"),
         "i16": ("(i32.const 0x01020304)", "(i32.const 0x9A8BFCED)", "(i64.extend_i32_u (array.get_u $x_i16 %s))"),
         "i32": ("(i32.const 0x01020304)", "(i32.const 0x9A8BFCED)", "(i64.extend_i32_u (array.get $x_i32 %s))"),
         "i64": ("(i64.const 0x0102030405060708)", "(i64.const 0x9A8BFCED1C2D3E4F)", "(array.get $x_i64 %s)"),
         "f32": ("(f32.const 1.5)", "(f32.const -3.0625)", "(i64.extend_i32_u (i32.reinterpret_f32 (array.get $x_f32 %s)))"),
         "f64": ("(f64.const 1.5)", "(f64.const -3.1)", "(i64.reinterpret_f64 (array.get $x_f64 %s))"),
         "v128": ("(v128.const i64x2 1 2)", "(v128.const i64x2 0x9A8BFCED1C2D3E4F 0x8172635445362718)",
                  "(i64.xor (i64x2.extract_lane 0 (array.get $x_v128 %s)) (i64.mul (i64x2.extract_lane 1 (array.get $x_v128 %s)) (i64.const 31)))")}
for st, (was, now, got) in FILLS.items():
    OWN += """  ;; array.new and array.fill of up to 35 from each of 17 places
  (type $x_%s (array (mut %s)))
  (func (export "filled_%s") (result i64) (local $a (ref null $x_%s)) (local $f i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $f
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (array.new $x_%s %s (i32.add (local.get $f) (i32.add (local.get $n) (i32.const 3)))))
        (array.fill $x_%s (local.get $a) (local.get $f) %s (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) %s))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 36))))
      (br_if $f (i32.ne (local.tee $f (i32.add (local.get $f) (i32.const 1))) (i32.const 17))))
    (local.get $h))
""" % (st, st, st, st, st, was, st, now, got.replace("%s", "(local.get $a) (local.get $i)"))
OWN_RUNS = ([("queue", 40, 300), ("queue", 20, 50), ("queue", 500, 9000), ("grow", 60, 5000), ("grow", 3000, 900)]
            + [("some", n) for n in (1, 24, 70)] + [("i31s", n) for n in (2, 25, 70)]
            + [(f, n) for f in ("clear_2nd", "clear_4th") for n in (0, 1, 24, 90, 91)]
            + [("moved",)] + [("filled_" + st,) for st in FILLS])

HEAD = """;; Loops that only move references, made one array.copy or array.fill (opt.c
;; vectorize_one, rt.c ref_move and arr_fill).  Most functions run n rounds from
;; i over an array of la boxes and one of lb, where -1 is no array and -2 the
;; first one again, and hash which box is where in the end.  From
;; test/gen_ref_moves.py; wateval.py, an interpreter, works out the answers.
;;
;;   copy*       all of one array into another, up and down, and past an end
;;   ahead* behind*
;;               within one array, from d places ahead or behind, up and down:
;;               where a round reads what an earlier one wrote it is no copy
;;   apart*      from p places away, of one array or two, known when it runs
;;   clear* fill a value from outside the loop, null or a box
;;   renamed*    cast to the type it has by another name: values of two types
;;               are in one array
;;   unnamed*    an array's type by a name that nothing makes one by, which
;;               the runtime has no description of: no move
;;   past        what the counter is behind the loop
;;   tests*      that leave the loop, for a throw
;;   cast        to the type it has; nonnull traps at a null, and is no move
;;   sums xors* latest on_condition one_of_two two swap every2nd reversed
;;               loops that do more, or no copy in order
;;   clear_2nd clear_4th
;;               every second or fourth only, of which the others stay
;;   queue grow  thousands of moves while the collector marks and moves
;;   some i31s   references that are never null, and that are no objects
;;   moved filled_*
;;               array.copy, array.new and array.fill themselves, by the
;;               runtime: every length, from every place
;;
;; stats -O2: ref_moves=%s
;; flags: -O2 -fexact-trap
;; flags: WARMC_GC_FIRST_KB=64 WARMC_GC_MIN_KB=64 -O2
;; flags: WARMC_GC_STRESS=1 WARMC_GC_VERIFY=1 -O2
;;
"""


def main(path):
    F = functions()
    text = "(module\n" + PRE + "\n".join(F.text) + "\n" + OWN + ")\n"
    m = wateval.Module(text)
    lines = [";; run: %s => %s" % (" ".join(map(str, r)), m.answer(*r)) for r in F.runs + OWN_RUNS]
    with open(path, "w") as fh:
        fh.write(HEAD % (sys.argv[2] if len(sys.argv) > 2 else "0") + "\n".join(lines) + "\n" + text)


if __name__ == "__main__":
    main(sys.argv[1])

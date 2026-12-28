"""test/cases_opt/segment_arrays.wat: arrays made and filled from segments,
in and out of what the segment has.  The module's header says more.

  python3 test/gen_segment_arrays.py test/cases_opt/segment_arrays.wat
"""
import sys

HEAD = """
Arrays made and filled from segments (rt/rt.c data_slice, elem_slice): a
slice the segment has not is out of the segment's bounds however long it is
-- also one that no heap has room for, or whose bytes are no number of 32
bits -- and an array that ends too soon says so before the segment does.  A
dropped segment has nothing, which is as much as an empty slice wants.
Answers are the sums of the slices, each element times its place counted from
1, by test/gen_segment_arrays.py, which writes this file: a change goes there.
"""

DATA = bytes(range(1, 18))
ELEMS = [5, None, 7, 11, None]
# (the segments behind those of the same kind)
LAST_DATA = b"\x33\x07\xf0\x29\x51"
LAST_ELEMS = [23, 31, None, 41]
MEM, TAB, ARR = ("trap: out of bounds memory access", "trap: out of bounds table access",
                 "trap: out of bounds array access")

SUM = """
  (func $sum_%(t)s (param $a (ref $%(t)s)) (result i32) (local $i i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (i32.mul (i32.add (local.get $i) (i32.const 1)) %(get)s)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))"""
AT = "(local.get $a) (local.get $i)"
GET = {
    "b": "(array.get_u $b %s)" % AT,
    "w": "(array.get $w %s)" % AT,
    "v": "(i32x4.extract_lane 0 (array.get $v %s))" % AT,
    "r": "(call $val (array.get $r %s))" % AT,
}
WIDTH = {"b": 1, "w": 4, "v": 16}


def i32(x):
    x &= 0xffffffff
    return "i32:%d" % (x - (1 << 32) if x >> 31 else x)


def total(xs):
    return i32(sum((i + 1) * x for i, x in enumerate(xs)))


def data(t, so, n, seg=DATA):
    """n elements of type t from byte so of seg on, or none"""
    w = WIDTH[t]
    if so + n * w > len(seg):
        return None
    return [int.from_bytes(seg[so + i * w:so + i * w + min(w, 4)], "little") for i in range(n)]


def elems(so, n, seg=ELEMS):
    return [100 if x is None else x for x in seg[so:so + n]] if so + n <= len(seg) else None


def main(out):
    runs = []
    huge = (0x80000000, 0x7fffffff, 0xffffffff)
    for t, slices in (
            ("b", [(0, 17), (3, 9), (17, 0), (18, 0), (16, 2), (0, 18), (0xffffffff, 1), (0xffffffff, 2)]),
            ("w", [(0, 4), (1, 4), (2, 4), (17, 0), (0, 0x40000001), (0xfffffffc, 1), (0xfffffffc, 2)]),
            ("v", [(0, 1), (1, 1), (2, 1), (0, 2), (0, 0x10000001), (0xfffffff0, 2)])):
        for so, n in slices + [(so, n) for n in huge for so in (0, 0x80000000)]:
            xs = data(t, so, n)
            runs.append(("new_" + t, (so, n), MEM if xs is None else total(xs)))
    for so, n in [(0, 5), (1, 3), (5, 0), (6, 0), (4, 2), (0, 6), (0xffffffff, 1), (0xffffffff, 2)] + \
                 [(so, n) for n in huge for so in (0, 0x80000000)]:
        xs = elems(so, n)
        runs.append(("new_r", (so, n), TAB if xs is None else total(xs)))
    for so, n in ((0, 5), (2, 3), (4, 1), (1, 5)):
        xs = data("b", so, n, LAST_DATA)
        runs.append(("last_b", (so, n), MEM if xs is None else total(xs)))
    for so, n in ((0, 4), (1, 3), (3, 1), (2, 3)):
        xs = elems(so, n, LAST_ELEMS)
        runs.append(("last_r", (so, n), TAB if xs is None else total(xs)))
    for name, x in (("dropped_b", MEM), ("dropped_r", TAB)):
        for so, n in ((0, 0), (0, 1), (1, 0), (0, 0x80000000)):
            runs.append((name, (so, n), total([]) if so + n == 0 else x))
    # into an array of six of 9 (200 for a reference): the place, the slice
    for t, was, fetch, oob in (("w", 9, lambda so, n: data("w", so, n), MEM), ("r", 200, elems, TAB)):
        for di, so, n in ((0, 0, 4), (2, 1, 3), (6, 0, 0), (7, 0, 0), (5, 0, 2), (6, 18, 0), (7, 18, 0),
                          (3, 6, 3), (0, 0, 5), (0, 0, 0x80000000), (0xffffffff, 0, 2), (0, 0xfffffffc, 2)):
            xs, a = fetch(so, n), [was] * 6
            if di + n > len(a):
                ans = ARR
            elif xs is None:
                ans = oob
            else:
                a[di:di + n] = xs
                ans = total(a)
            runs.append(("init_" + t, (di, so, n), ans))
    funcs = [SUM % {"t": t, "get": GET[t]} for t in "bwvr"]
    for f, t, op, seg in (("new", "b", "data", "$d"), ("new", "w", "data", "$d"), ("new", "v", "data", "$d"),
                          ("new", "r", "elem", "$e"), ("last", "b", "data", "$d3"), ("last", "r", "elem", "$e3")):
        funcs.append("""
  (func (export "%s_%s") (param i32 i32) (result i32)
    (call $sum_%s (array.new_%s $%s %s (local.get 0) (local.get 1))))""" % (f, t, t, op, t, seg))
    for t, op, seg in (("b", "data", "$d2"), ("r", "elem", "$e2")):
        funcs.append("""
  (func (export "dropped_%s") (param i32 i32) (result i32)
    (%s.drop %s)
    (call $sum_%s (array.new_%s $%s %s (local.get 0) (local.get 1))))""" % (t, op, seg, t, op, t, seg))
    for t, op, seg, was in (("w", "data", "$d", "(i32.const 9)"), ("r", "elem", "$e", "(struct.new $box (i32.const 200))")):
        funcs.append("""
  (func (export "init_%s") (param i32 i32 i32) (result i32) (local $a (ref $%s))
    (local.set $a (array.new $%s %s (i32.const 6)))
    (array.init_%s $%s %s (local.get $a) (local.get 0) (local.get 1) (local.get 2))
    (call $sum_%s (local.get $a)))""" % (t, t, t, was, op, t, seg, t))

    def items(xs):
        return " ".join("(item (ref.null $box))" if x is None else "(item (struct.new $box (i32.const %d)))" % x
                        for x in xs)

    def text(xs):
        return "".join("\\%02x" % x for x in xs)
    head = [";; " + l for l in HEAD.strip().split("\n")] + [";;"]
    head += [";; run: %s %s => %s" % (f, " ".join(str(a) if a < 1000 else "0x%x" % a for a in args), ans)
             for f, args, ans in runs]
    with open(out, "w") as f:
        f.write("\n".join(head) + """
(module
  (type $b (array (mut i8)))
  (type $w (array (mut i32)))
  (type $v (array (mut v128)))
  (type $box (struct (field i32)))
  (type $r (array (mut (ref null $box))))
  (data $d "%s")
  (data $d2 "%s")
  (elem $e (ref null $box) %s)
  (elem $e2 (ref null $box) %s)
  (data $d3 "%s")
  (elem $e3 (ref null $box) %s)
  (func $val (param (ref null $box)) (result i32)
    (if (result i32) (ref.is_null (local.get 0))
      (then (i32.const 100)) (else (struct.get $box 0 (local.get 0)))))%s)
""" % (text(DATA), text(DATA), items(ELEMS), items(ELEMS), text(LAST_DATA), items(LAST_ELEMS), "".join(funcs)))


main(sys.argv[1])

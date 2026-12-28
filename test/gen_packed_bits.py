#!/usr/bin/env python3
"""Generates test/cases_opt/packed_bits.wat: an i8 or i16 read of a struct or
an array, and an array's length, masked, extended, compared and indexed by
with what they have no other bits than, and with one bit less.  The answers
are Python's."""
import sys

HEAD = """\
;; An i8 or i16 field or element has no more bits than its width once read
;; unsigned, and is its own sign's extension once read signed, as a narrow load
;; is; an array's length has 31 (ir.c kb_compute, ir_value_max, sign_ge).  So
;; the mask, the extension and the bounds check that say no more go:
;;
;;   mask         x.b & 0xff, read unsigned      sign       read signed, extended
;;   mask_half    & 0x7f: stays                  sign_of_u  read unsigned: stays
;;   mask_signed  read signed, a bit more than its width: stays
;;   shorter      extended from 8 bits, of 16: stays
;;   in           t[x.b], t of 256 elements      past       of 255: stays
;;   in_signed    t[x.b] read signed: stays
;;
;; $all writes a number to a field and an element of either width, and calls
;; every function that never traps through a table that others may write to, so
;; that each reads what it knows nothing of; its answer is a hash of theirs.
;; $one does so for one of those that may trap.
;;
"""
F, SHAPES = [], []                      # (name, result, body, its answer or None for a trap), and the shape lines
VALUES = (0, 1, 0x7f, 0x80, 0xff, 0x1234, 0x7fff, 0x8000, 0x80f0, 0xffff)
LEN = 5


def sext(x, b):
    x &= (1 << b) - 1
    return x - (1 << b) if x >> (b - 1) else x


def add(name, res, body, fn, shape=None):
    F.append((name, res, body, fn))
    if shape:
        SHAPES.append(";; shape: %s %s" % (name, shape))


def at(n, i):
    """The number i of n numbers, all of them $v, in an array others see."""
    return ("(global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const %d))))\n"
            "    (array.get_u $h (local.get $t) %s)" % (n, i))


def functions():
    # (a function's own cmp is its stack's, and an element has a check of its own)
    for where, get, cmps in (("field", "(struct.get_%s $s $%s (global.get $o))", 1),
                             ("elem", "(array.get_%s $%s (global.get $a%s) (global.get $i))", 2)):
        for t, b in (("b", 8), ("h", 16)):
            u, s = (get % ((sg, t) if where == "field" else (sg, t, t)) for sg in "us")
            n, w = "%s_%s_" % (where, t), (1 << b) - 1
            add(n + "mask", "i32", "(i32.and %s (i32.const %d))" % (u, w), lambda v, w=w: v & w, r"\sand\s=0")
            add(n + "mask_half", "i32", "(i32.and %s (i32.const %d))" % (u, w >> 1), lambda v, w=w: v & w >> 1, r"\sand\s=1")
            add(n + "mask_signed", "i32", "(i32.and %s (i32.const %d))" % (s, 2 * w + 1), lambda v, b=b, w=w: sext(v, b) & 2 * w + 1)
            add(n + "sign", "i32", "(i32.extend%d_s %s)" % (b, s), lambda v, b=b: sext(v, b), r"\ssxt[bh]\s=0")
            add(n + "sign_of_u", "i32", "(i32.extend%d_s %s)" % (b, u), lambda v, b=b: sext(v, b))
            add(n + "long", "i64", "(i64.extend_i32_s %s)" % u, lambda v, w=w: v & w)
            add(n + "long_signed", "i64", "(i64.extend_i32_u %s)" % s, lambda v, b=b: sext(v, b) & 0xffffffff)
            add(n + "below", "i32", "(i32.lt_u %s (i32.const %d))" % (u, w + 1), lambda v: 1)
            add(n + "below_most", "i32", "(i32.lt_u %s (i32.const %d))" % (u, w), lambda v, w=w: int(v & w < w))
            add(n + "in", "i32", at(w + 1, u), lambda v: v & 0xffff, r"\scmp\s=%d" % cmps)
            add(n + "past", "i32", at(w, u), None, r"\scmp\s=%d" % (cmps + 1))
            add(n + "in_signed", "i32", at(w + 1, s), None, r"\scmp\s=%d" % (cmps + 1))
    add("field_shorter", "i32", "(i32.extend8_s (struct.get_s $s $h (global.get $o)))", lambda v: sext(v, 8), r"\ssxtb\s=1")
    add("elem_shorter", "i32", "(i32.extend8_s (array.get_s $h (global.get $ah) (global.get $i)))", lambda v: sext(v, 8), r"\ssxtb\s=1")
    length = "(array.len (global.get $ah))"
    add("len_mask", "i32", "(i32.and %s (i32.const 0x7fffffff))" % length, lambda v: LEN, r"\sand\s=0")
    add("len_mask_less", "i32", "(i32.and %s (i32.const 0x7ffffffe))" % length, lambda v: LEN & ~1, r"\sand\s=1")
    add("len_long", "i64", "(i64.extend_i32_s %s)" % length, lambda v: LEN)
    add("len_below", "i32", "(i32.lt_s %s (i32.const 0))" % length, lambda v: 0)
    add("len_below_most", "i32", "(i32.ge_u %s (i32.const 0x7fffffff))" % length, lambda v: 0)
    add("len_in", "i32", at(128, "(i32.shr_u %s (i32.const 24))" % length), lambda v: v & 0xffff, r"\scmp\s=1")
    add("len_past", "i32", at(127, "(i32.shr_u %s (i32.const 24))" % length), lambda v: v & 0xffff, r"\scmp\s=2")


def main():
    functions()
    F.sort(key=lambda x: (x[1], x[3] is None))
    called = [x for x in F if x[3]]
    narrow, traps = sum(x[1] == "i32" for x in called), len(F) - len(called)
    runs = []
    for v in VALUES:
        h = 0
        for _, res, _, fn in called:
            h = (h * 0x100000001b3 + (fn(v) & (0xffffffff if res == "i32" else (1 << 64) - 1))) & (1 << 64) - 1
        runs.append(";; run: all %d => i64:%d" % (v, sext(h, 64)))
        for k, (name, _, _, fn) in enumerate(F):
            if fn is None:
                b = 8 if "_b_" in name else 16
                x = sext(v, b) if name.endswith("_signed") else v & (1 << b) - 1
                ok = 0 <= x < (1 << b) - (not name.endswith("_signed"))
                runs.append(";; run: one %d %d => %s" % (k, v, "i32:%d" % (v & 0xffff) if ok else "trap: out of bounds array access"))
    calls = "\n".join("""    (local.set $k (i32.const %d))
    (loop $l
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 0x100000001b3)) %s))
      (br_if $l (i32.lt_u (local.tee $k (i32.add (local.get $k) (i32.const 1))) (i32.const %d))))"""
                      % (a, c % "(call_indirect (type $%s) (local.get $k))" % t, z)
                      for a, z, t, c in ((0, narrow, "short", "(i64.extend_i32_u %s)"), (narrow + traps, len(F), "long", "%s")))
    funcs = "\n".join('  (func $%s (export "%s") (type $%s)%s %s)'
                      % (n, n, "short" if r == "i32" else "long", " (local $t (ref null $h))" if "$t " in e else "", e)
                      for n, r, e, _ in F)
    open(sys.argv[1], "w").write(HEAD + "\n".join(SHAPES + [";;"] + runs) + """
(module
  (type $s (struct (field $b (mut i8)) (field $h (mut i16))))
  (type $b (array (mut i8))) (type $h (array (mut i16)))
  (type $short (func (result i32))) (type $long (func (result i64)))
  (table (export "calls") funcref (elem %s))
  (global $o (mut (ref null $s)) (ref.null $s))
  (global $ab (mut (ref null $b)) (ref.null $b)) (global $ah (mut (ref null $h)) (ref.null $h))
  (global $t (mut (ref null $h)) (ref.null $h))
  (global $i (export "i") (mut i32) (i32.const 3)) (global $v (mut i32) (i32.const 0))
%s
  (func $set (param $v i32)
    (global.set $v (local.get $v))
    (global.set $o (struct.new $s (local.get $v) (local.get $v)))
    (global.set $ab (array.new $b (local.get $v) (i32.const %d)))
    (global.set $ah (array.new $h (local.get $v) (i32.const %d))))
  (func (export "one") (param $k i32) (param $v i32) (result i32)
    (call $set (local.get $v))
    (call_indirect (type $short) (local.get $k)))
  (func (export "all") (param $v i32) (result i64) (local $k i32) (local $h i64)
    (call $set (local.get $v))
%s
    (local.get $h)))
""" % (" ".join("$" + x[0] for x in F), funcs, LEN, LEN, calls))


main()

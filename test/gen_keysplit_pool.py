"""test/cases_opt/key_split_pool.wat: copies opt.c pass_key_split makes in
which the first instruction that reads the value they are made for has one
argument, and the one ahead of it five, in functions whose argument pool is
full or nearly so.  The answers are worked out here, from the same numbers
the code is made of.

  python3 test/gen_keysplit_pool.py test/cases_opt/key_split_pool.wat
"""
import sys

FUNCS = 28
M = 0xffffffff
KEYS = (3, 4)          # the switch's two cases that go on to the tests
WAYS = ((3, 100), (4, 1000), (3, 7))   # each test: the case, and what it leaves

HEAD = """\
;; opt.c pass_key_split: the copy made for a value reads it as a constant,
;; made at the head of the copy when the first instruction that reads it is
;; come to.  That moves the instruction on by one place, and what is left to
;; look at are its own arguments, not as many as the instruction now in its
;; place has: here clz's one, and not the five of the array.copy ahead of it.
;; Behind clz's lie the next instruction's, or, where the array that holds
;; them all is full, what was made right after it: the list of the
;; function's own parameters, the first of them x, the value split on.
;;
;; The array starts out with an entry for each byte of the function, and f0
;; to f%d are the same but for as many nops: when the copy is made, in some
;; of them it is full to within three entries, and in the others there is
;; room left, or it has been made anew, twice as long.  Two copies each, for
;; 3 and for 4.
;;
;; stats -O2: key_splits=%d
;;
;; Made by test/gen_keysplit_pool.py, answers included."""


def ctz(x):
    return 32 if not x else (x & -x).bit_length() - 1


def clz(x):
    return 32 - x.bit_length()


def rotl(x, n):
    n &= 31
    return ((x << n) | (x >> (32 - n))) & M if n else x


def mix(x):
    y = x
    for i in range(STEPS):
        y = rotl(y ^ (77 + i), x)
    return y


def count(x):
    for i in range(COUNTS):
        x = bin(x).count("1") if i % 2 else ctz(x)
    return x


STEPS, COUNTS = 12, 22


def answer(k, x):
    if k not in KEYS:
        return -1
    x = count(mix(mix(x)))
    u = 4 if k == 4 else 0
    for case, left in WAYS:
        if k == case:
            u = left
    return x + clz(k) + u


def func(n):
    tests = "\n".join(
        "    (block $m%d (block $y%d (br_table %s (local.get $x))) (local.set $u (i32.const %d)))"
        % (j, j, " ".join("$y%d" % j if q == case else "$m%d" % j for q in range(6)), left)
        for j, (case, left) in enumerate(WAYS))
    nops = "\n   " + " (nop)" * n if n else ""
    return """\
  (func (export "f%d") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))%s
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
%s
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))""" % (n, nops, tests)


def main():
    out = [HEAD % (FUNCS - 1, 2 * FUNCS), ";;"]
    for n in range(FUNCS):
        for k, x in ((3, 5 + n), (4, 1000 * n + 9)) + (((0, 1), (5, 1)) if n == 0 else ()):
            out.append(";; run: f%d %d %d => i32:%d" % (n, k, x, answer(k, x)))
    mix_ = "(local.get 0)"
    for i in range(STEPS):
        mix_ = "(i32.rotl (i32.xor %s (i32.const %d)) (local.get 0))" % (mix_, 77 + i)
    cnt = "(local.get 0)"
    for i in range(COUNTS):
        cnt = "(%s %s)" % ("i32.popcnt" if i % 2 else "i32.ctz", cnt)
    out += ["(module",
            "  (type $a (array (mut i32)))",
            "  (global $arr (mut (ref $a)) (array.new $a (i32.const 7) (i32.const 64)))",
            "  (func $mix (param i32) (result i32)", "    %s)" % mix_,
            "  (func $count (param i32) (result i32)", "    %s)" % cnt]
    out += [func(n) for n in range(FUNCS)]
    out.append(")")
    with open(sys.argv[1], "w") as f:
        f.write("\n".join(out) + "\n")


main()

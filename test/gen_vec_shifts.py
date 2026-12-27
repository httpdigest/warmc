"""test/cases_opt/vec_shifts.wat: loops that shift or rotate each word of an
array by one number, at and past the word's width too, made vector loops
(opt.c v_build).  A lane is shifted by less than its bits, or not at all, and
AArch64 has no vector rotate: it is two shifts, neither of them by nothing.
The module's header says what each function is; every answer is worked out
here.

  python3 test/gen_vec_shifts.py test/cases_opt/vec_shifts.wat
"""
import sys

M64 = (1 << 64) - 1
FNV = 1099511628211
IN, OUT, WORDS = 1024, 2048, 32

# the ends of both widths, and words like any other
DATA = [1, 1 << 63, M64, 1 << 31, 0x8000000000000001, 0x7fffffff80000000, 0x0123456789abcdef]
DATA += [(k * 0x9E3779B97F4A7C15 ^ 0x5bd1e995) & M64 for k in range(len(DATA), WORDS)]


def ones(bits):
    return (1 << bits) - 1


def left(x, k, bits):
    return x << k & ones(bits)


def right(x, k, bits):
    return x >> k


def right_s(x, k, bits):
    return (x - (x >> bits - 1 << bits)) >> k & ones(bits)


OPS = {"shl": left, "shr_u": right, "shr_s": right_s,
       "rotl": lambda x, k, bits: left(x, k, bits) | right(x, bits - k, bits),
       "rotr": lambda x, k, bits: right(x, k, bits) | left(x, bits - k, bits)}


def functions():
    for bits in (32, 64):
        for op in OPS:
            for by in (0, 1, bits - 1, bits, bits + 1, 2 * bits):
                yield "%s%d_%d" % (op, bits, by), bits, op, by


def answer(bits, op, by, n):
    raw = b"".join(w.to_bytes(8, "little") for w in DATA)
    size, h = bits // 8, 0
    for i in range(n):
        x = int.from_bytes(raw[i * size:(i + 1) * size], "little")
        h = (h ^ OPS[op](x, by % bits, bits)) * FNV & M64
    return h - (1 << 64) if h >> 63 else h


def wat(name, bits, op, by):
    t, sh = "i%d" % bits, {32: 2, 64: 3}[bits]
    v = "(%s.load (i32.add (i32.const %%d) (i32.shl (local.get $i) (i32.const %d))))" % (t, sh)
    out = v % OUT if bits == 64 else "(i64.extend_i32_u %s)" % (v % OUT)
    return """  (func (export "%s") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (%s.store (i32.add (i32.const %d) (i32.shl (local.get $i) (i32.const %d)))
        (%s.%s %s (%s.const %d)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) %s) (i64.const %d)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))""" % (name, t, OUT, sh, t, op, v % IN, t, by, out, FNV)


HEAD = """;; Loops that shift or rotate every word of an array by one number, made
;; vector loops (opt.c v_build): OPwidth_amount, by nothing, by one, by one
;; less than the word's width, by the width, one past it and twice the
;; width.  A rotate is two shifts of the lanes, and by nothing it is the word
;; as it is: a rotate right by 0 is no shift left by all of a lane's bits.
;; Folding takes a shift or rotate by nothing away, so they are compiled
;; without it too.  From test/gen_vec_shifts.py, which works out the answers.
;;
;; stats -O2 -fno-fold a64: vectorised=60
;; flags: -O2 -fno-fold
;;
"""


def main(path):
    fns = list(functions())
    with open(path, "w") as f:
        f.write(HEAD)
        for name, bits, op, by in fns:
            f.write(";; run: %s 21 => i64:%d\n" % (name, answer(bits, op, by, 21)))
        f.write("(module\n  (memory 1)\n  (data (i32.const %d) \"%s\")\n" % (
            IN, "".join("\\%02x" % b for w in DATA for b in w.to_bytes(8, "little"))))
        f.write("\n".join(wat(*fn) for fn in fns) + ")\n")
    print("%s: %d functions" % (path, len(fns)))


if __name__ == "__main__":
    main(sys.argv[1])

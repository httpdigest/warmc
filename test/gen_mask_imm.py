"""test/cases_opt/mask_imm.wat: a select of a mask that is part of the and, or
or xor reading it, beside a constant other instructions read as an immediate,
in functions that are emitted twice.  The module's header says what each
function is; every answer is worked out here.

  python3 test/gen_mask_imm.py test/cases_opt/mask_imm.wat
"""
import sys

C = 8           # an immediate of an and, an or and a xor, and of an add
K = 12          # the same, and in a register where something is taken from it
CALLS = [(5, 9, 3), (13, 2, 4), (-7, 100, 1), (1000, -4, 2)]

OPS = {"and": lambda a, b: a & b, "or": lambda a, b: a | b, "xor": lambda a, b: a ^ b}

# what else reads the constant: the statements that make t, u and v, and the
# same worked out from x and c
APART = [("u", "(T.mul (local.get $c) (local.get $c))"), ("v", "(T.mul (local.get $u) (local.get $c))")]
READERS = {
    "tested": ([("t", "(select (local.get $x) (local.get $c) (T.eqz (T.and (local.get $x) (T.const 8))))")],
               lambda x, c, bits: c if x & C else x),
    "shifted": ([("t", "(T.shl (local.get $x) (T.const 3))")] + APART
                + [("t", "(T.add (local.get $t) (T.const 8))")],
                lambda x, c, bits: (x << 3) + C),
    "scaled": ([("t", "(T.mul (local.get $x) (local.get $x))")] + APART
               + [("t", "(T.add (local.get $t) (T.const 8))")],
               lambda x, c, bits: x * x + C),
    "widened": ([("t", "(i64.extend_i32_u (i32.wrap_i64 (local.get $x)))")] + APART
                + [("t", "(T.add (local.get $t) (T.const 8))")],
                lambda x, c, bits: (x & 0xffffffff) + C),
    "inverted": ([("t", "(T.xor (local.get $x) (T.const -1))")] + APART
                 + [("t", "(T.and (local.get $t) (T.const 8))")],
                 lambda x, c, bits: ~x & C),
    # read by nothing else: the mask's other operand is y, a value
    "reg": ([("t", "(T.add (local.get $x) (T.const 5))")], lambda x, c, bits: x + 5),
    # and one that is in a register whatever the mask does
    "held": ([("t", "(T.sub (T.const 12) (local.get $x))")], lambda x, c, bits: K - x),
}


class Fn:
    def __init__(self, kind, op, bits):
        self.kind, self.op, self.bits = kind, op, bits
        self.name = "%s_%s%s" % (kind, op, "64" if bits == 64 else "")

    def wat(self):
        made, _ = READERS[self.kind]
        other = {"reg": "(T.mul (local.get $c) (T.const 7))", "held": "(T.const 12)"}.get(self.kind, "(T.const 8)")
        body = ["(local.set $m (T.%s (select (T.const -1) (T.const 0) (T.gt_s (local.get $c) (local.get $x))) %s))"
                % (self.op, other)]
        body += ["(local.set $%s %s)" % s for s in made]
        # a loop small enough to be placed by its size, which the first
        # emission finds
        body += ["(loop $l",
                 "  (local.set $m (T.add (T.mul (local.get $m) (T.const 3)) (local.get $t)))",
                 "  (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))",
                 "(T.add (T.xor (local.get $m) (local.get $u)) (local.get $v)))"]
        head = ["  (func $%s (export \"%s\") (param $x T) (param $c T) (param $n i32) (result T)" % (self.name, self.name),
                "    (local $m T) (local $t T) (local $u T) (local $v T)"]
        return "\n".join(head + ["    " + b for b in body]).replace("T", "i%d" % self.bits)

    def answer(self, x, c, n):
        m1 = (1 << self.bits) - 1
        made, t = READERS[self.kind]
        other = {"reg": c * 7, "held": K}.get(self.kind, C)
        m = OPS[self.op](m1 if c > x else 0, other & m1)
        t = t(x, c, self.bits) & m1
        u, v = (c * c, c * c * c) if made[1:] else (0, 0)
        for _ in range(n):
            m = m * 3 + t & m1
        r = (m ^ u & m1) + v & m1
        return "i%d:%d" % (self.bits, r - (1 << self.bits) if r >> self.bits - 1 else r)

    def shapes(self):
        # the mask made of the flags, or read out of them
        return [";; shape: %s \\bcsetm\\b=%d" % (self.name, self.kind not in ("reg", "held"))]


FNS = [Fn(k, op, bits) for bits in (32, 64) for op in ("xor", "or", "and") for k in ("tested", "shifted", "inverted")]
FNS += [Fn("scaled", "xor", 32), Fn("scaled", "xor", 64), Fn("widened", "xor", 64)]
FNS += [Fn("reg", op, bits) for bits in (32, 64) for op in ("xor", "or", "and")]
FNS += [Fn("held", op, 32) for op in ("xor", "or", "and")]

HEADER = """\
;; A select of all ones or nothing is part of the and, or or xor that reads
;; it, a csel or csinv of the other operand (isel.c analyse_immediates) --
;; but not of one whose other operand is an immediate, which stays operand 1:
;; in a register, it would be no immediate to its other readers either once
;; the function is emitted again to place its loops, and they would fold in
;; what the allocation, kept from the first time, has a register for, and
;; read operands whose registers have long gone to something else.
;;
;; Each function has such an and, or or xor (the name's second part, 64 on
;; i64) and a loop small enough to be placed again.  Besides, 8 is read by
;;
;;   tested     an and a compare tests
;;   shifted scaled widened
;;              an add of a shifted value, of a product and of a widened i32,
;;              x's register taken by one of two values made in between
;;   inverted   an and of an inverted value, the same way
;;   reg        nothing: the mask's other operand is a value,
;;   held       or a constant that is in a register anyway, and no mask is
;;              made
;;
;; From test/gen_mask_imm.py, which works out every answer.
;;"""


def main():
    lines = [HEADER] + [s for f in FNS for s in f.shapes()]
    lines += [";; run: %s %d %d %d => %s" % (f.name, x, c, n, f.answer(x, c, n)) for f in FNS for x, c, n in CALLS]
    with open(sys.argv[1], "w") as fh:
        fh.write("\n".join(lines) + "\n(module\n" + "\n".join(f.wat() for f in FNS) + ")\n")


if __name__ == "__main__":
    main()

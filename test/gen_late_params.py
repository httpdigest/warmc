"""test/cases_opt/late_params.wat: parameters that arrive in registers behind
sixty and more that do not.  The module's header says what each function is;
every answer is worked out here.

  python3 test/gen_late_params.py test/cases_opt/late_params.wat
"""
import sys

M64 = (1 << 64) - 1


def s64(v):
    v &= M64
    return v - (1 << 64) if v >> 63 else v


# a type of parameter: how one is made of an i64 and read back as one, its
# add, sub and mul, and a constant
KINDS = {
    "i64": ("%s", "%s", "i64.", "(i64.const %d)"),
    "f64": ("(f64.convert_i64_s %s)", "(i64.trunc_f64_s %s)", "f64.", "(f64.const %d)"),
    "f32": ("(f32.convert_i64_s %s)", "(i64.trunc_f32_s %s)", "f32.", "(f32.const %d)"),
    "v128": ("(i64x2.splat %s)", "(call $lanes %s)", "i64x2.", "(i64x2.splat (i64.const %d))"),
}
ELEMS = sorted(KINDS)


class Fn:
    """n parameters of a type whose registers run out, then names, of type t.
    Two rounds of a loop, each a call through the table with args: what new
    names is made of its result, so the value it had ends at the call and
    lives in the register the call takes it in; the others live across it.
    tail: the n are read at the end"""

    def __init__(self, name, t, n, args, new="a", names="abc", tail=False):
        self.name, self.t, self.n, self.args, self.new = name, t, n, args, new
        self.names, self.tail = names, tail
        self.pad = "f32" if t == "i64" else "i32"

    def wat(self, slot):
        make, back, op, const = KINDS[self.t]
        pads = "(param%s) " % ((" " + self.pad) * self.n) if self.n else ""
        out = ["  (type $t_%s (func %s(param%s) (result i64)))"
               % (self.name, pads, (" " + self.t) * len(self.names)),
               "  (func $%s (type $t_%s) %s%s (result i64)"
               % (self.name, self.name, pads,
                  " ".join("(param $%s %s)" % (v, self.t) for v in self.names)),
               "    (local $n i32) (local $r %s) (local $s i64)" % self.t,
               "    (local.set $n (i32.const 2))",
               "    (loop $l",
               "      (local.set $r (call_indirect (type $h_%s) %s (i32.const %d)))"
               % (self.t, " ".join("(local.get $%s)" % v for v in self.args), ELEMS.index(self.t))]
        for i, v in enumerate(self.new):
            r = "(%smul (local.get $r) %s)" % (op, const % (i + 1)) if i else "(local.get $r)"
            out.append("      (local.set $%s %s)" % (v, r))
        out.append("      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))")
        ends = [back % ("(local.get $%s)" % v) for v in self.names]
        if self.tail:
            wide = "(i64.trunc_f32_s %s)" if self.pad == "f32" else "(i64.extend_i32_s %s)"
            ends += [wide % ("(local.get %d)" % i) for i in range(self.n)]
        out += ["    (local.set $s (i64.add (i64.mul (local.get $s) (i64.const 31)) %s))" % e
                for e in ends]
        out += ["    (local.get $s))",
                "  (func (export \"%s\") (param $x i64) (result i64)" % self.name,
                "    (call_indirect (type $t_%s)" % self.name]
        if self.n:
            pads = ["(%s.const %d)" % (self.pad, i + 1) for i in range(self.n)]
            out.append("      " + " ".join(pads))
        out += ["      " + " ".join(make % ("(i64.add (local.get $x) (i64.const %d))" % 10 ** i)
                                    for i in range(len(self.names))),
                "      (i32.const %d)))" % slot]
        return out

    def answer(self, x):
        v = {c: x + 10 ** i for i, c in enumerate(self.names)}
        for _ in range(2):
            p, q, r = (v[a] for a in self.args)
            for i, c in enumerate(self.new):
                v[c] = (p * 5 + q - r) * (i + 1)
        s = 0
        for e in [v[c] for c in self.names] + (list(range(1, self.n + 1)) if self.tail else []):
            s = s * 31 + e
        return "i64:%d" % s64(s)


FNS = [Fn("third%d" % n, "i64", n, "bca") for n in (0, 61, 62, 63, 64, 100)] + [
    Fn("second", "i64", 64, "cab"),
    Fn("up", "i64", 64, "cba", "c"),
    Fn("swap", "i64", 64, "cba", "ac"),
    Fn("ring", "i64", 64, "bca", "abc"),
    Fn("tail", "i64", 64, "bca", tail=True),
    Fn("more", "i64", 64, "bca", names="abcdefghi"),
    Fn("more_swap", "i64", 64, "cba", "ac", names="abcdefghi"),
]
RINGS = []
for t in ("f64", "f32", "v128"):
    FNS.append(Fn("third_" + t, t, 64, "bca"))
    RINGS += [Fn("swap_" + t, t, 64, "cba", "ac"), Fn("ring_" + t, t, 70, "bca", "abc")]
FNS += RINGS + [Fn("tail_f64", "f64", 64, "bca", tail=True)]

HEADER = """\
;; Parameters that arrive in registers behind sixty and more that do not.
;; Integers and floats have registers of their own: where the one kind's have
;; run out, its parameters go on the stack, and the first of the other kind
;; still arrives in a register, though it be the hundredth.  The prologue
;; moves each such parameter from the register it arrives in to the one it
;; lives in (isel.c and isel_x64.c emit_prologue): one after another where no
;; move writes a register that a later one reads, and all at once where one
;; does, wherever in the signature the two parameters stand.
;;
;; Each function takes n floats, or integers, and then a, b, c of the other
;; kind.  It calls through the table twice, in a loop, and a parameter that
;; the call's result replaces lives in the register the call takes it in, so
;; that one parameter's home is where another arrives:
;;   thirdN      a is the call's third argument, where c arrives; N ahead
;;   second      a is the second, where b arrives
;;   up          c is the first, where a arrives: no later move reads that
;;   swap        a and c change places
;;   ring        each of the three goes to the next one's
;;   tail        and the n are read at the end, from the stack
;;   more        and there are more behind than registers
;;   _f64 _f32 _v128  behind integers, in the vector registers
;;
;; On x86-64 a ring of vector registers takes one move through the scratch
;; register, which moves made one after another do not:"""


def main():
    out = [HEADER]
    out += [";; x64: %s vmovdqa\\s+%%xmm\\d+, %%xmm6$=1" % f.name for f in RINGS]
    out += [";; run: %s %d => %s" % (f.name, x, f.answer(x)) for f in FNS for x in (1, -40)]
    out += ["(module",
            "  ;; anybody may change the table: a function called through it is not made",
            "  ;; part of its caller, and keeps its parameters",
            "  (table (export \"table\") funcref (elem %s))"
            % " ".join(["$h_" + t for t in ELEMS] + ["$" + f.name for f in FNS]),
            "  (func $lanes (param $v v128) (result i64)",
            "    (i64.sub (i64.mul (i64x2.extract_lane 0 (local.get $v)) (i64.const 2))",
            "             (i64x2.extract_lane 1 (local.get $v))))"]
    for t in ELEMS:
        _, _, op, const = KINDS[t]
        out += ["  (type $h_%s (func (param %s %s %s) (result %s)))" % (t, t, t, t, t),
                "  (func $h_%s (type $h_%s) (param $p %s) (param $q %s) (param $r %s) (result %s)"
                % (t, t, t, t, t, t),
                "    (%sadd (%smul (local.get $p) %s) (%ssub (local.get $q) (local.get $r))))"
                % (op, op, const % 5, op)]
    for i, f in enumerate(FNS):
        out += f.wat(len(ELEMS) + i)
    with open(sys.argv[1], "w") as fh:
        fh.write("\n".join(out) + ")\n")


if __name__ == "__main__":
    main()

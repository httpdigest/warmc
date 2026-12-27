"""test/cases_opt/vec_regs.wat: vectors in the registers whose low halves are
a caller's.  The module's header says what each function is; every answer is
worked out here.

  python3 test/gen_vec_regs.py test/cases_opt/vec_regs.wat
"""
import sys

M64 = (1 << 64) - 1


def s64(v):
    v &= M64
    return v - (1 << 64) if v >> 63 else v


# the functions called: how many floats and how many vectors each has at once
CALLED = {"one": (17, 1), "many": (0, 26), "floats": (26, 0)}
KEPT = 8                        # what a caller keeps across its call
CROSS = 20                      # the vectors live across the allocations
ALLOCS = (3, 5000)


def called(name, nf, nv):
    """(result f64): f(i) = i + p, v(i) = (i + p, 2i + p), all made before one
    is read; the result is their sum, the vectors' high lanes' and all"""
    out = ["  (func $%s (type $c) (param $p i32) (result f64)" % name,
           "    (local $s f64) (local $t v128)"]
    out += ["    (local $f%d f64)" % i for i in range(nf)]
    out += ["    (local $v%d v128)" % i for i in range(nv)]
    # (loads, which nothing works out ahead of time)
    out += ["    (local.set $f%d (f64.add (f64.load offset=%d (local.get $p)) (f64.const %d)))" % (i, 8 * i, i)
            for i in range(nf)]
    out += ["    (local.set $v%d (f64x2.add (v128.load offset=%d (local.get $p)) (v128.const f64x2 %d %d)))"
            % (i, 16 * i, i, 2 * i) for i in range(nv)]
    out += ["    (local.set $t (f64x2.add (f64x2.mul (local.get $t) (v128.const f64x2 2 3)) (local.get $v%d)))" % i
            for i in range(nv)]
    out += ["    (local.set $s (f64.add (local.get $s) (local.get $f%d)))" % i for i in range(nf)]
    out += ["    (f64.add (local.get $s) (f64.add (f64x2.extract_lane 0 (local.get $t))",
            "                                 (f64x2.extract_lane 1 (local.get $t)))))"]
    return out


def called_answer(nf, nv):
    lo = hi = 0
    for i in range(nv):
        lo, hi = lo * 2 + i, hi * 3 + 2 * i
    assert hi < 1 << 53
    return sum(range(nf)) + lo + hi


def caller(kind, name, slot):
    """$x made KEPT floats of a kind that live across the call of one"""
    make = "%s.convert_i64_s" % kind
    out = ["  (func (export \"%s_%s\") (param $x i64) (result i64)" % (name, kind),
           "    (local $r f64) (local $s i64)" + "".join(" (local $k%d %s)" % (i, kind) for i in range(KEPT))]
    out += ["    (local.set $k%d (%s (i64.add (local.get $x) (i64.const %d))))" % (i, make, i)
            for i in range(KEPT)]
    out.append("    (local.set $r (call_indirect (type $c) (i32.const 64) (i32.const %d)))" % slot)
    out += ["    (local.set $s (i64.add (i64.mul (local.get $s) (i64.const 7)) (i64.trunc_%s_s (local.get $k%d))))"
            % (kind, i) for i in range(KEPT)]
    out.append("    (i64.add (local.get $s) (i64.trunc_f64_s (local.get $r))))")
    return out


def caller_answer(x, nf, nv):
    s = 0
    for i in range(KEPT):
        s = s * 7 + x + i
    return s64(s + called_answer(nf, nv))


def alloc():
    """CROSS vectors, each changed on every way round a loop that allocates"""
    out = ["  (func (export \"alloc\") (param $x i64) (param $n i32) (result i64)",
           "    (local $h (ref null $s)) (local $t v128)" +
           "".join(" (local $v%d v128)" % i for i in range(CROSS))]
    out += ["    (local.set $v%d (i64x2.replace_lane 1 (i64x2.splat (i64.add (local.get $x) (i64.const %d)))"
            " (i64.const %d)))" % (i, i, i + 100) for i in range(CROSS)]
    out += ["    (loop $l",
            "      (local.set $h (struct.new $s (i64.extend_i32_u (local.get $n)) (local.get $h)))"]
    out += ["      (local.set $v%d (i64x2.add (local.get $v%d) (local.get $v%d)))" % (i, i, (i + 1) % CROSS)
            for i in range(CROSS)]
    out.append("      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))")
    out += ["    (local.set $t (i64x2.add (i64x2.mul (local.get $t) (v128.const i64x2 31 33)) (local.get $v%d)))"
            % i for i in range(CROSS)]
    out += ["    (i64.add (i64.xor (i64x2.extract_lane 0 (local.get $t)) (i64x2.extract_lane 1 (local.get $t)))",
            "             (struct.get $s 0 (local.get $h))))"]
    return out


def alloc_answer(x, n):
    lo, hi = [x + i for i in range(CROSS)], [i + 100 for i in range(CROSS)]
    for _ in range(n):
        for i in range(CROSS):
            lo[i] = (lo[i] + lo[(i + 1) % CROSS]) & M64
            hi[i] = (hi[i] + hi[(i + 1) % CROSS]) & M64
    s = t = 0
    for i in range(CROSS):
        s, t = s * 31 + lo[i], t * 33 + hi[i]
    return s64(((s ^ t) & M64) + 1)


HEADER = """\
;; Vectors in the registers whose low halves a function gives back to its
;; caller as they were, v8 to v15.  One that takes such a register writes the
;; low half with the rest, so the function saves it as for a float, whichever
;; allocator chose it (regalloc.inc; ra2_assign.inc ra2_assign, which only the
;; two variables below turn on).  The high half nobody keeps: a vector live
;; across a call is saved around it even there.
;;
;;   one_        the function called has a vector and 17 floats at once
;;   many_       26 vectors
;;   floats_     26 floats
;;       f64 f32     what its caller keeps across the call, eight of them
;;   alloc       20 vectors changed on every way round a loop that allocates:
;;               its slow way is the one call the second allocator leaves
;;               vectors in registers for.  Restored after it are 21, three of
;;               them in v8 to v10, and three integers
;;"""


def main():
    ra2 = "WARMC_RA2=1 WARMC_RA2_ASSIGN=1"
    out = [HEADER]
    out += [";; flags: %s %s" % (ra2, lv) for lv in ("-O0", "-O1", "-O2", "-O3")]
    out += [";; stats %s -O2 a64: csa_restores=24" % ra2, ";;"]
    out += [";; run: %s_%s %d => i64:%d" % (name, kind, x, caller_answer(x, nf, nv))
            for name, (nf, nv) in CALLED.items() for kind in ("f64", "f32") for x in (5, -300)]
    out += [";; run: alloc 5 %d => i64:%d" % (n, alloc_answer(5, n)) for n in ALLOCS]
    out += ["(module",
            "  (type $s (struct (field i64) (field (ref null $s))))",
            "  (type $c (func (param i32) (result f64)))",
            "  (memory 1)",
            "  ;; anybody may change the table: a function called through it is not made",
            "  ;; part of its caller",
            "  (table (export \"table\") funcref (elem %s))" % " ".join("$" + name for name in CALLED)]
    for name, (nf, nv) in CALLED.items():
        out += called(name, nf, nv)
    for slot, name in enumerate(CALLED):
        for kind in ("f64", "f32"):
            out += caller(kind, name, slot)
    out += alloc()
    with open(sys.argv[1], "w") as fh:
        fh.write("\n".join(out) + ")\n")


if __name__ == "__main__":
    main()

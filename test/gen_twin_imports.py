"""test/cases_opt/twin_imports.wat: what a module writes to one import read
through another, where the two are one memory or one global and where they are
not.  The component's header says how it is made.

  python3 test/gen_twin_imports.py test/cases_opt/twin_imports.wat
"""
import sys

HEAD = """\
;; Two imports of a module may be bound to one memory or to one global, and
;; then a write through the one is read through the other (opt.c mem_may_be,
;; global_may_be).  The core module here imports each from "a" and from "b", and
;; one global from "c" and "d" too.  For twin-... these are one instance, "b"
;; by way of two that hand on what they import: what is written under one name
;; is not to be missed under another.  For apart-... they are four, as only the
;; component's links say (clink.c plan_imports_apart), and the same functions
;; give what two memories and two globals do; the counts are mostly of what is
;; done for them alone.  mem-... are of a module that has one memory twice in
;; its second instance, and glob-... of one that has a global twice there.
;;
;; Memory: an access of $m, of $n and of $m again, straight on, in a loop, in
;; loops by the vector and in a row that makes one.  Globals: $g and $h of each
;; type; $edge and $late are $g again, the last of the 64 globals a function's
;; effects are kept of by name and the first past them; $far may be $g as far
;; as the types say, and never is.  Imports of two types, one that is never
;; written and what the module has itself cannot be one, and keep-... and
;; lone-..., which touches one name alone, are done in both as if there were no
;; other.  test/gen_twin_imports.py makes the component.
;;
;; stats -O2 -fno-inline: dead_stores=11 gloop=16 gssa=5 licm=82 loads_fwd=54 slp_groups=1 vectorised=7
;; flags: -O2 -fno-inline
;; flags: -O2 -fno-inline -fexact-trap
"""

# name, type, a value of $x's, $x again from the value
TYPES = [("i64", "i64", "(i64.extend_i32_s %s)", "(i32.wrap_i64 %s)"),
         ("f32", "f32", "(f32.convert_i32_s %s)", "(i32.trunc_f32_s %s)"),
         ("f64", "f64", "(f64.convert_i32_s %s)", "(i32.trunc_f64_s %s)"),
         ("v128", "v128", "(i32x4.splat %s)", "(i32x4.extract_lane 2 %s)")]
CONSTS = 50     # as many as put $edge at 63 and $late at 64

EXPORTER = """\
  (core module $X
    (memory (export "m") 1)
    (memory (export "w") i64 1)
    (data (memory 0) (i32.const 0) "\\01\\00\\00\\00\\02\\00\\00\\00\\03\\00\\00\\00\\04")
    (data (memory 0) (i32.const 64) "\\64")
    (global (export "i32") (mut i32) (i32.const 0))
    (global (export "i64") (mut i64) (i64.const 0))
    (global (export "f32") (mut f32) (f32.const 0))
    (global (export "f64") (mut f64) (f64.const 0))
    (global (export "v128") (mut v128) (v128.const i64x2 0 0))
    (global (export "ref") (mut funcref) (ref.null func))
    (global %s i64 (i64.const 0)))
""" % " ".join("(export \"k%d\")" % i for i in range(CONSTS))
NAMES = [("i32", "i32")] + [(n, t) for n, t, _, _ in TYPES] + [("ref", "funcref")]


def from_(mod, mem, glob):
    """the imports of one instance: memories mem and mem64, globals glob_TYPE"""
    return ("    (import \"%s\" \"m\" (memory %s 1)) (import \"%s\" \"w\" (memory %s_w i64 1))\n" % (mod, mem, mod, mem)
            + "".join("    (import \"%s\" \"%s\" (global %s_%s (mut %s)))\n" % (mod, n, glob, n, t) for n, t in NAMES))


# hands on what it imports, what is the first of its kind elsewhere the last here
AGAIN = ("  (core module $R\n"
         "    (import \"x\" \"w\" (memory $w i64 1)) (import \"x\" \"m\" (memory $m 1))\n"
         "    (export \"w\" (memory $w)) (export \"m\" (memory $m))\n"
         + "".join("    (import \"x\" \"%s\" (global $%s (mut %s)))\n" % (n, n, t) for n, t in NAMES[::-1])
         + "".join("    (export \"%s\" (global $%s))\n" % (n, n) for n, _ in NAMES) + "  )\n")

IMPORTS = (from_("a", "$m", "$g") + from_("b", "$n", "$h") + "    (import \"e\" \"i32\" (global $far (mut i32)))\n    "
           + " ".join("(import \"a\" \"k%d\" (global%s i64))" % (i, "" if i else " $k") for i in range(CONSTS)) + """
    (import "c" "i32" (global $edge (mut i32))) (import "d" "i32" (global $late (mut i32))) (import "c" "k1" (global i64))
    (memory $own 1)
    (global $mine (mut i32) (i32.const 0))
    (type $box (struct (field (mut i32))))
    (global $held (ref $box) (struct.new $box (i32.const 0)))
    (elem declare func $set_h)
    (func $set_g (param i32) (global.set $g_i32 (local.get 0)))
    (func $set_h (param i32) (global.set $h_i64 (i64.extend_i32_s (local.get 0))))
    (func $get_h (result i32) (i32.wrap_i64 (global.get $h_i64)))
    ;; writes the slot under $g, as a function without a frame does its red zone
    (func $leaf (param i32) (i32.store $m (i32.sub (global.get $g_i32) (i32.const 8)) (local.get 0)))
""")

AT = "(i32.const 64)"
STEP = "(br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))"
ADD = "(local.set $s (i32.add (local.get $s) %s))"
COUNT = "(global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))"
G64, H64 = "(i32.wrap_i64 (global.get $g_i64))", "(i32.wrap_i64 (global.get $h_i64))"
COUNT64 = "(global.set $g_i64 (i64.add (global.get $g_i64) (i64.const 1)))"


def loop(*body):
    """body, $k times, and $s after it"""
    return "(loop $l\n" + "".join("        %s\n" % b for b in body + (STEP,)) + "      )\n      (local.get $s)"


# name, parameters, body, [(arguments, as twins, apart)]
F = []


def case(name, params, body, *runs):
    F.append((name, params, body, runs))


# ---- memory: word 64 holds 100, words 0 to 3 hold 1, 2, 3 and 4
for name, m, n, at in (("fwd", "$m", "$n", AT), ("fwd-w", "$m_w", "$n_w", "(i64.const 64)")):
    case(name, "x", "(i32.store %s %s (i32.const 1)) (i32.store %s %s (local.get $x)) (i32.load %s %s)"
         % (m, at, n, at, m, at), ((7,), 7, 1))
case("dead", "x", "(i32.store $m %s (local.get $x)) (local.set $s (i32.load $n %s))\n"
     "      (i32.store $m %s (i32.const 5)) (local.get $s)" % (AT, AT, AT), ((7,), 7, 100))
case("still", "k", loop(ADD % ("(i32.load $m %s)" % AT), "(i32.store $n %s (local.get $k))" % AT),
     ((3,), 105, 300))
case("first", "x k", loop("(i32.store $m %s (local.get $x))" % AT, ADD % ("(i32.load $n %s)" % AT),
                          "(i32.store $n %s (local.get $k))" % AT), ((7, 3), 21, 105))
case("again", "x k", "(i32.store $m %s (local.get $x))\n      " % AT
     + loop(ADD % ("(i32.load $n %s)" % AT), "(i32.store $n %s (local.get $k))" % AT,
            "(i32.store $m %s (local.get $x))" % AT), ((7, 3), 21, 105))
# n[q + i] = m[p + i] + 1, a word at a time
case("vec", "p q k", loop("(i32.store $n (local.get $q) (local.tee $s (i32.add (i32.load $m (local.get $p)) (i32.const 1))))",
                          "(local.set $p (i32.add (local.get $p) (i32.const 4)))",
                          "(local.set $q (i32.add (local.get $q) (i32.const 4)))"),
     ((1024, 1028, 64), 64, 1), ((1028, 1024, 64), 1, 1))
case("vec-at", "k", loop("(i32.store $n offset=1028 (local.get $p) (local.tee $s (i32.add (i32.load $m offset=1024 (local.get $p)) (i32.const 1))))",
                         "(local.set $p (i32.add (local.get $p) (i32.const 4)))"), ((64,), 64, 1))
case("row", "p", "\n      ".join("(i32.store $n offset=%d (local.get $p) (i32.load $m offset=%d (local.get $p)))"
                                 % (i + 4, i) for i in (0, 4, 8, 12)) + "\n      (i32.load $n offset=16 (local.get $p))",
     ((0,), 1, 4))
# each stored, then the other over it, then read back
for name, n, at in (("keep-w", "$m_w", "(i64.const 64)"), ("keep-own", "$own", AT)):
    case(name, "x", "(i32.store %s %s (i32.const 3)) (i32.store $m %s (local.get $x)) (local.set $s (i32.load %s %s))\n"
         "      (i32.store %s %s (i32.const 9)) (i32.add (i32.mul (local.get $s) (i32.const 10)) (i32.load $m %s))"
         % (n, at, AT, n, at, n, at, AT), ((7,), 37, 37))
HELD = "(struct.%s $box 0 (global.get $held)%s)"
case("keep-field", "x", "%s (i32.store $m %s (local.get $x)) (local.set $s %s)\n      %s (i32.add (i32.mul (i32.load $m %s) (i32.const 10)) (local.get $s))"
     % (HELD % ("set", " (i32.const 9)"), AT, HELD % ("get", ""), HELD % ("set", " (i32.const 5)"), AT), ((7,), 79, 79))

# ---- globals, all 0 at first
for name, g, h in (("late-set", "$g_i32", "$late"), ("edge-set", "$edge", "$g_i32")):
    case(name, "x", "(global.set %s (i32.const 1)) (global.set %s (local.get $x)) (global.get %s)" % (g, h, g), ((7,), 7, 1))
for n, t, to, back in [("i32", "i32", "%s", "%s")] + TYPES:
    case("set-" + n, "x", "(global.set $g_%s %s) (global.set $h_%s %s) %s"
         % (n, to % "(i32.const 1)", n, to % "(local.get $x)", back % ("(global.get $g_%s)" % n)), ((7,), 7, 1))
case("set-ref", "x", "(global.set $g_ref (ref.null func)) (global.set $h_ref (ref.func $set_h)) (ref.is_null (global.get $g_ref))",
     ((7,), 0, 1))
for name, h in (("read", "$h_i32"), ("late-read", "$late")):
    case(name, "x", "(global.set $g_i32 (local.get $x)) (local.set $s (global.get %s)) (global.set $g_i32 (i32.const 5)) (local.get $s)"
         % h, ((7,), 7, 0))
case("same", "k", loop(ADD % G64, "(global.set $h_i64 (i64.extend_i32_s (local.get $k)))"), ((3,), 5, 0))
case("late-same", "k", loop(ADD % "(global.get $late)", "(global.set $g_i32 (local.get $k))"), ((3,), 5, 0))
case("called", "k", loop(ADD % G64, "(call $set_h (local.get $k))"), ((3,), 5, 0))
case("late-called", "k", loop(ADD % "(global.get $late)", "(call $set_g (local.get $k))"), ((3,), 5, 0))
for name, count, h in (("count", COUNT64, H64), ("late-count", COUNT, "(global.get $late)"), ("called-count", COUNT64, "(call $get_h)")):
    case(name, "k", loop(count, ADD % h), ((3,), 6, 0))
# the way out reads what the loop counted, and divides by it before it traps
for name, h in (("out", "$h_i32"), ("late-out", "$late")):
    case(name, "k", "(loop $l\n        " + COUNT + "\n        " + STEP + ")\n"
         "      (drop (i32.div_u (i32.const 1) (global.get %s))) (unreachable)" % h,
         ((3,), "trap: unreachable", "trap: integer divide by zero"))
FLOW = ("(if (local.get $x) (then " + COUNT + ") (else (global.set $g_i32 (i32.const 7))))\n%s"
        "      (if (i32.gt_u (local.get $x) (i32.const 1)) (then (global.set $g_i32 (i32.mul (global.get $g_i32) (i32.const 3)))))\n"
        "      (global.get $g_i32)")
for name, h in (("flow", "$h_i32"), ("late-flow", "$late")):
    case(name, "x", FLOW % ("      (global.set %s (i32.add (global.get %s) (i32.const 2)))\n" % (h, h)), ((2,), 9, 3), ((0,), 9, 7))
# traps in the round after the one that sets $g past 5
for name, h in (("guard", "$h_i32"), ("late-guard", "$late")):
    case(name, "k", "(loop $l\n        (if (i32.gt_u (global.get $g_i32) (i32.const 5)) (then (unreachable)))\n"
         "        (global.set %s (local.get $k))\n        " % h + STEP + ")\n      (global.get $g_i32)",
         ((9,), "trap: unreachable", 0), ((3,), 1, 0))


def frame(at):
    """$leaf's slot, 8 under $g, written in a loop that reads the word at $p + at,
    whose address a write ahead of the loop has made"""
    word = "(i32.add (local.get $p) (i32.const %d))" % at
    return ("(i32.store $m %s (i32.const 1))\n      " % word
            + loop(ADD % ("(i32.load $m %s)" % word), "(call $leaf (local.get $k))"))


SET_G, UP = "(global.set $g_i32 (local.get $p)) ", "(i32.add (local.get $p) (i32.const 64))"
case("frame", "p k", SET_G + "(global.set $h_i32 %s)\n      " % UP + frame(56), ((2048, 3), 6, 3))
case("keep-frame", "p k", SET_G + "(global.set $g_i64 (i64.extend_i32_u %s))\n      " % UP + frame(56), ((2048, 3), 3, 3))
case("far-frame", "p k", "(call $set_g (local.get $p)) (call $far_frame (local.get $p) (local.get $k))", ((2048, 3), 6, 6))
IMPORTS += """    (func $far_frame (param $p i32) (param $k i32) (result i32) (local $s i32)
      (global.set $far %s)
      %s)
""" % (UP, frame(-8))

# what must not take what is known of $g_i32 from it
case("keep-type", "x", "(global.set $g_i32 (local.get $x)) (global.set $g_i64 (i64.const 9)) (global.get $g_i32)", ((7,), 7, 7))
case("keep-ref", "x", "(global.set $g_i32 (local.get $x)) (global.set $g_ref (ref.null func)) (global.get $g_i32)", ((7,), 7, 7))
case("keep-same", "k", loop(ADD % "(global.get $g_i32)", "(global.set $g_i64 (i64.extend_i32_s (local.get $k)))"), ((3,), 0, 0))
case("keep-called", "k", loop(ADD % "(global.get $g_i32)", "(call $set_h (local.get $k))"), ((3,), 0, 0))
case("keep-mine", "x", "(global.set $mine (i32.const 3)) (global.set $g_i32 (local.get $x)) (local.set $s (global.get $mine))\n"
     "      (global.set $mine (i32.const 9)) (i32.add (i32.mul (local.get $s) (i32.const 10)) (global.get $g_i32))", ((7,), 37, 37))
case("keep-const", "k", loop(COUNT64, ADD % "(i32.wrap_i64 (global.get $k))") + " (i32.add %s)" % G64, ((3,), 3, 3))
case("keep-read", "x", "(local.set $s (i32.wrap_i64 (global.get $k))) (global.set $g_i64 (i64.extend_i32_s (local.get $x)))\n"
     "      (i32.add (i32.add (local.get $s) (i32.wrap_i64 (global.get $k))) %s)" % G64, ((7,), 7, 7))
case("lone-count", "k", loop(COUNT) + " (i32.add (global.get $g_i32))", ((3,), 3, 3))
case("lone-flow", "x", FLOW % "", ((2,), 3, 3), ((0,), 7, 7))


def funcs(which):
    return "".join("    (func (export \"%s\") %s (result i32)%s\n      %s)\n" % (
        name, " ".join("(param $%s i32)" % p for p in params.split()),
        "".join(" (local $%s i32)" % l for l in "sp" if "$" + l in body and l not in params.split()), body)
        for name, params, body, _ in which)


def main():
    few = [c for c in F if c[0] in ("fwd", "set-i32")]
    # the column of the answers in runs, by which kind the function is of
    mods = [("twin", "$T", F, (1, 1), ["$one", "$again", "$one", "$one", "$two"]),
            ("apart", "$A", F, (2, 2), ["$one", "$two", "$three", "$four", "$five"]),
            ("mem-apart", "$M", few, (2, 2), ["$one", "$two"]), ("mem-twin", "$M", few, (1, 2), ["$one", "$mem"]),
            ("glob-apart", "$G", few, (2, 2), ["$one", "$two"]), ("glob-twin", "$G", few, (2, 1), ["$one", "$glob"])]
    out = [HEAD]
    for who, _, cases, col, _ in mods:
        for name, _, _, runs in cases:
            for r in runs:
                a = r[col[name.startswith("set")]]
                out.append(";; run: %s-%s %s => %s\n" % (who, name, " ".join(map(str, r[0])),
                                                        a if isinstance(a, str) else "i32:%d" % a))
    out.append("(component\n" + EXPORTER + AGAIN)
    for mod in ("$T", "$A"):
        out.append("  (core module %s\n" % mod + IMPORTS + funcs(F) + "  )\n")
    for mod in ("$M", "$G"):
        out.append("  (core module %s\n" % mod + "".join(
            "    (import \"%s\" \"m\" (memory %s 1)) (import \"%s\" \"i32\" (global %s (mut i32)))\n" % (a, m, a, g)
            for a, m, g in (("a", "$m", "$g_i32"), ("b", "$n", "$h_i32"))) + funcs(few) + "  )\n")
    out += ["  (core instance $%s (instantiate $X))\n" % n for n in ("one", "two", "three", "four", "five")]
    out += ["  (core instance %s (instantiate $R (with \"x\" (instance %s))))\n" % x
            for x in (("$once", "$one"), ("$again", "$once"))]
    out += ["  (core instance %s (export \"m\" (memory %s \"m\")) (export \"i32\" (global %s \"i32\")))\n" % x
            for x in (("$mem", "$again", "$two"), ("$glob", "$two", "$again"))]
    for who, mod, cases, _, of in mods:
        out.append("  (core instance $%s (instantiate %s%s))\n" % (
            who, mod, "".join(" (with \"%s\" (instance %s))" % x for x in zip("abcde", of))))
        for name, params, _, _ in cases:
            out.append("  (func (export \"%s-%s\") %s (result s32) (canon lift (core func $%s \"%s\")))\n" % (
                who, name, " ".join("(param \"%s\" s32)" % p for p in params.split()), who, name))
    open(sys.argv[1], "w").write("".join(out) + ")\n")


main()

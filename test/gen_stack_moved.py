"""test/cases_opt/stack_moved.wat: functions whose addresses go round a ring of
locals, one local a turn.  The module's header says what each function is.

  python3 test/gen_stack_moved.py test/cases_opt/stack_moved.wat
"""
import sys

HEAD = """\
;; -fdead-frames (opt.c df_scan): what a function's values are addresses from is
;; found in rounds, and an address that goes round a ring of locals takes one
;; for each.  Twenty locals are more than there are rounds, three are not.
;; $moveN goes round N of them, all the stack pointer it found, and takes 16
;; off one a turn: from the N-th on it returns with the stack pointer moved.
;; farmoved and nearmoved store at the stack pointer after such a call and
;; read that back from their own frame's address.  $upN reads through the
;; stack pointer it found gone round so, up into its caller's frame, and
;; $keepN keeps a parameter that has gone round, which $use reads through
;; after its caller has stored there.  $same goes round twenty, all the one
;; address, and puts back what it found: the store after it, which nothing
;; reads, is gone.  test/gen_stack_moved.py makes the module.
;;
;; flags: -O2 -fdead-frames -fno-inline
;; stats -O3 -fno-inline: dead_frame_stores=1
;; run: farmoved 20 => i32:42
;; run: nearmoved 3 => i32:42
;; run: farup 20 => i32:7
;; run: farup 21 => i32:8
;; run: nearup 3 => i32:7
;; run: nearup 4 => i32:8
;; run: farkept 19 => i32:42
;; run: farkept 20 => i32:43
;; run: nearkept 2 => i32:42
;; run: nearkept 3 => i32:43
;; run: unmoved 0 => i32:0
;; run: unmoved 25 => i32:25
(module
  (memory 1)
  (global $sp (mut i32) (i32.const 1024))
  (global $kept (mut i32) (i32.const 0))
  (func $use (result i32) (i32.load (global.get $kept)))
"""
SP, PUSH = "(local.tee $s (global.get $sp))", "(global.set $sp (i32.sub (local.get $s) (i32.const 16)))"


def ring(k, params, first, rest, step, last, result=""):
    """a function of k locals, the last of them first and the others rest (or
    it too), that takes each turn of $n the next one's value, and the last its
    own and step more; then last, of the first"""
    a = ["$a%d" % i for i in range(1, k + 1)]
    sets = lambda pairs: "".join(" (local.set %s %s)" % p for p in pairs)
    get = "(local.get %s)"
    return ("(param %s i32)%s (local $s i32)%s\n" % (" i32) (param ".join(params), result, "".join(" (local %s i32)" % x for x in a))
            + "   " + sets([(a[-1], first)] + [(x, rest or get % a[-1]) for x in a[:-1]]) + "\n"
            + ("    " + PUSH + "\n" if first == SP else "")
            + "    (block $x (loop $l\n"
            "      (br_if $x (i32.eqz (local.get $n))) (local.set $n (i32.sub (local.get $n) (i32.const 1)))\n"
            "     " + sets([(x, get % y) for x, y in zip(a, a[1:])] + [(a[-1], "(i32.add (local.get %s) (i32.const %d))" % (a[-1], step))])
            + "\n      (br $l)))\n    " + last % (get % a[0]) + ")\n")


def framed(name, *body):
    """an export that has a frame of 16 bytes at $fp while body runs"""
    return ("  (func (export \"%s\") (param $n i32) (result i32) (local $fp i32) (local $r i32)\n"
            "    (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))\n" % name
            + "".join("    %s\n" % b for b in body)
            + "    (global.set $sp (i32.add (local.get $fp) (i32.const 16)))\n    (local.get $r))\n")


def main():
    out = [HEAD]
    for name, k in (("far", 20), ("near", 3)):
        out.append("  (func $move%d " % k + ring(k, ["$n"], SP, None, -16, "(global.set $sp %s)"))
        out.append("  (func $up%d " % k + ring(k, ["$n"], "(i32.sub (global.get $sp) (i32.const 4))", None, 4,
                                               "(i32.load %s)", " (result i32)"))
        out.append("  (func $keep%d " % k + ring(k, ["$p", "$n"], "(local.get $p)", "(i32.const 0)", 4,
                                                 "(global.set $kept %s)"))
        out.append(framed(name + "moved", "(call $move%d (local.get $n))" % k,
                          "(i32.store (global.get $sp) (i32.const 42))",
                          "(local.set $r (i32.load (i32.sub (local.get $fp) (i32.const 16))))"))
        out.append(framed(name + "up", "(i32.store (local.get $fp) (i32.const 7))",
                          "(i32.store offset=4 (local.get $fp) (i32.const 8))",
                          "(local.set $r (call $up%d (local.get $n)))" % k))
        out.append(framed(name + "kept", "(call $keep%d (local.get $fp) (local.get $n))" % k,
                          "(i32.store (local.get $fp) (i32.const 42))",
                          "(i32.store offset=4 (local.get $fp) (i32.const 43))", "(local.set $r (call $use))"))
    out.append("  (func $same " + ring(20, ["$n"], SP, None, 0, "(global.set $sp %s)"))
    out.append(framed("unmoved", "(local.set $r (local.get $n))", "(call $same (local.get $n))",
                      "(i32.store (global.get $sp) (i32.const 42))"))
    open(sys.argv[1], "w").write("".join(out) + ")\n")


main()

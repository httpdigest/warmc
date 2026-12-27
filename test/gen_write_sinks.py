"""test/cases_opt/write_sinks.wat: writes a function makes at its start, which a
start of its own (codegen.c sw_sink_to) or one inlined (inline.c pinl_sink_to)
makes later, on the side of a branch that returns.  The module's header says
what each function is; the answers are worked out here.

  python3 test/gen_write_sinks.py test/cases_opt/write_sinks.wat
"""
import sys

M32 = (1 << 32) - 1
# as many as keep the inliner from taking in a function whole
ROUNDS = 24
OOB = "trap: out of bounds array access"


def s32(v):
    return (v & M32) - (1 << 32 if v & 1 << 31 else 0)


def big(n):
    s = 0
    for i in range(1 + (n & 7)):
        s = (s * 7 + (i ^ n)) & M32
    return s


def side(n, v):
    """what a function comes to that read v: v itself up to n = 5"""
    if n <= 5:
        return s32(v)
    a = big(n & M32)
    b = big(a)
    c = big(b)
    d = big(c)
    e = big(d)
    for k in range(ROUNDS):
        e = ((e ^ a) * (2 * k + 3) + (b >> k)) & M32
        e = ((e ^ c) * (2 * k + 5) + (d >> k)) & M32
    return s32((a ^ b) + (c ^ d) + e * n + v)


class State:
    def __init__(self):
        self.mem = {1024: 1, 1028: 2, 1032: 3, 1036: 4}
        self.obj = [0, 0]
        self.arr = [0] * 4


def count(st, p, n):
    st.mem[p] = st.mem.get(p, 0) + 1
    return side(n, (((n * 2654435 & M32) ^ p) >> 3) * (n + 5) & M32)


def counted(st, p, n):
    count(st, p, n)
    return st.mem[p]


def vector(st, p, n):
    st.mem[p] = n
    return side(n, sum(st.mem[1024 + 4 * i] for i in range(4)))


def reads(st, p, n):
    return side(n, vector(State(), 2048, 0) ^ p)


def load(st, p, q, n):
    st.mem[p] = n
    return side(n, st.mem.get(q, 0))


def field(st, p, q, n):
    st.obj[p] = n
    return side(n, st.obj[q])


def elem(st, p, q, n):
    if p > 3:
        return OOB
    st.arr[p] = n
    return OOB if q > 3 else side(n, st.arr[q])


def thrice(st, p, n):
    """each function from three places, for the inliner to take its start in"""
    s = 0
    for k in range(3):
        for f, a in ((count, (p,)), (vector, (p,)), (load, (p, p)), (field, (k & 1, k & 1)), (elem, (k, k))):
            s = s * 3 + f(st, *a, n + k)
    return s32(s)


RUNS = [(count, (64, 3), (64, 9), (68, 5), (64, 6)),
        (counted, (64, 3), (64, 9), (1028, 5), (1032, 60)),
        (vector, (1024, 4), (1028, 5), (1036, 77), (1032, 0), (2048, 1)),
        (reads, (7, 0), (8, 5), (9, 6), (0, 70)),
        (load, (96, 96, 4), (96, 100, 5), (100, 96, 3), (96, 96, 44), (100, 100, 2)),
        (field, (0, 0, 4), (0, 1, 5), (1, 0, 3), (1, 1, 60), (0, 0, 2)),
        (elem, (2, 2, 4), (2, 3, 5), (3, 2, 3), (3, 3, 60), (1, 1, 2), (4, 0, 1), (0, 4, 5), (0, 0, 4)),
        (thrice, (1024, 0), (1028, 2), (1032, 4), (1036, 9))]

# name, params, the write, the read
FNS = [("count", "p", "(i32.store (local.get $p) (i32.add (i32.load (local.get $p)) (i32.const 1)))", """(local.set $v
      (i32.mul (i32.shr_u (i32.xor (i32.mul (local.get $n) (i32.const 2654435)) (local.get $p)) (i32.const 3))
        (i32.add (local.get $n) (i32.const 5))))"""),
       ("vector", "p", "(i32.store (local.get $p) (local.get $n))", """(loop $l
      (local.set $v (i32.add (local.get $v) (i32.load offset=1024 (i32.mul (local.get $i) (i32.const 4)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 4))))"""),
       ("reads", "p", "", """(loop $l
      (local.set $v (i32.add (local.get $v) (i32.load offset=1024 (i32.mul (local.get $i) (i32.const 4)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 4))))
    (local.set $v (i32.xor (local.get $v) (local.get $p)))"""),
       ("load", "pq", "(i32.store (local.get $p) (local.get $n))", "(local.set $v (i32.load (local.get $q)))"),
       ("field", "pq", "(struct.set $s 0 (local.get $p) (local.get $n))",
        "(local.set $v (struct.get $s 0 (local.get $q)))"),
       ("elem", "pq", "(array.set $ai (global.get $arr) (local.get $p) (local.get $n))",
        "(local.set $v (array.get $ai (global.get $arr) (local.get $q)))")]


def params(name, ps):
    return " ".join("(param $%s %s)" % (c, "(ref $s)" if name == "field" else "i32") for c in ps)


def function(name, ps, write, read):
    return """  (func $%s %s (param $n i32) (result i32) (local $v i32)
    (local $a i32) (local $b i32) (local $c i32) (local $d i32) (local $e i32) (local $i i32)
    %s
    %s
    (if (i32.le_u (local.get $n) (i32.const 5)) (then (return (local.get $v))))
    (local.set $a (call $big (local.get $n)))
    (local.set $b (call $big (local.get $a)))
    (local.set $c (call $big (local.get $b)))
    (local.set $d (call $big (local.get $c)))
    (local.set $e (call $big (local.get $d)))
%s    (i32.add (i32.add (i32.xor (local.get $a) (local.get $b)) (i32.xor (local.get $c) (local.get $d)))
      (i32.add (i32.mul (local.get $e) (local.get $n)) (local.get $v))))
""" % (name, params(name, ps), write, read, "".join(
        "    (local.set $e (i32.add (i32.mul (i32.xor (local.get $e) (local.get $%s)) (i32.const %d))\n"
        "      (i32.shr_u (local.get $%s) (i32.const %d))))\n" % (x, 2 * k + m, y, k)
        for k in range(ROUNDS) for x, y, m in (("a", "b", 3), ("c", "d", 5))))


def export(name, ps):
    a = ["(local.get $%s)" % c for c in ps]
    if name == "field":
        a = ["(select (result (ref $s)) (global.get $o1) (global.get $o0) %s)" % x for x in a]
    return """  (func (export "%s") %s (param $n i32) (result i32)
    (call $%s %s (local.get $n)))
""" % (name, " ".join("(param $%s i32)" % c for c in ps), name, " ".join(a))


def main():
    out = [""";; A write a function makes at its start, on its way to a branch one side of
;; which returns: the other side runs the whole function, which makes the
;; write again, so the start makes it on the side that returns -- a start of
;; its own (codegen.c sw_sink_to), or one inlined (inline.c pinl_sink_to).
;; Past what only computes it goes there (count); not past a read of what it
;; may write, a vector loop's (vector, whose loop is one pass of four) no less
;; than a load (load, field, elem).  A read alone may be made twice (reads).
;; Each function writes, reads, and returns what it read for n up to 5.
;; test/gen_write_sinks.py makes the module and works out the answers.
;;
;; flags: -O2 -fno-inline
;; stats -O2 -fno-inline a64: shrink_wrapped=2
;; stats -O2 a64: inl_partial=9
"""]
    for f, *calls in RUNS:
        for a in calls:
            r = f(State(), *a)
            out.append(";; run: %s %s => %s\n" % (f.__name__, " ".join(map(str, a)),
                                                  r if isinstance(r, str) else "i32:%d" % r))
    out.append("""(module
  (memory 1)
  (data (i32.const 1024) "\\01\\00\\00\\00\\02\\00\\00\\00\\03\\00\\00\\00\\04\\00\\00\\00")
  (type $s (struct (field (mut i32))))
  (type $ai (array (mut i32)))
  (global $o0 (ref $s) (struct.new_default $s))
  (global $o1 (ref $s) (struct.new_default $s))
  (global $arr (ref $ai) (array.new_default $ai (i32.const 4)))
  (func $big (param $n i32) (result i32) (local $i i32) (local $s i32)
    (loop $l
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 7)) (i32.xor (local.get $i) (local.get $n))))
      (br_if $l (i32.le_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.and (local.get $n) (i32.const 7)))))
    (local.get $s))
""")
    for name, ps, write, read in FNS:
        out.append(function(name, ps, write, read))
    for name, ps, write, read in FNS:
        out.append(export(name, ps))
    out.append("""  (func (export "counted") (param $p i32) (param $n i32) (result i32)
    (drop (call $count (local.get $p) (local.get $n)))
    (i32.load (local.get $p)))
  (func (export "thrice") (param $p i32) (param $n i32) (result i32) (local $s i32)
""")
    for k in range(3):
        p, i = "(local.get $p)", "(i32.const %d)" % k
        for call in ("$count " + p, "$vector " + p, "$load %s %s" % (p, p),
                     "$field (global.get $o{0}) (global.get $o{0})".format(k & 1), "$elem %s %s" % (i, i)):
            out.append("    (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3))\n"
                       "      (call %s (i32.add (local.get $n) (i32.const %d)))))\n" % (call, k))
    out.append("    (local.get $s))\n)\n")
    open(sys.argv[1], "w").write("".join(out))


main()

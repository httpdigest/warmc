"""test/cases_opt/ne_loops.wat: loops over arrays that go on while a counter is
not its bound (opt.c bv_loop's tests made anew).  The module's header says
what each function is; wateval.py works out every answer.

  python3 test/gen_ne_loops.py test/cases_opt/ne_loops.wat
"""
import sys

import wateval

MAX, MIN = (1 << 31) - 1, -(1 << 31)
MAX64, MIN64 = (1 << 63) - 1, -(1 << 63)

PRE = """  (type $i32 (array (mut i32)))
  (func $mix (param $h i64) (param $v i64) (result i64)
    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const 1099511628211)))
    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
  (func $ints (param $n i32) (param $k i32) (result (ref null $i32)) (local $a (ref $i32)) (local $i i32)
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $i32))))
    (local.set $a (array.new_default $i32 (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.mul (i32.add (local.get $i) (local.get $k)) (i32.const 0x9E3779B1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $held (param $a (ref null $i32)) (param $h i64) (result i64) (local $i i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get $i32 (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
"""


def get(x):
    return "(local.get $%s)" % x


class Fns:
    def __init__(self):
        self.text, self.runs, self.shapes, self.copied, self.vecs = [], [], [], 0, 0

    def loop(self, name, shape, test, runs, t="i32", down=False, by=1, off=0, body=None, more="", behind="",
             ahead="", locals="", old=False, copied=True, vec=True, grid=True):
        """a loop over a, a[i + off] in every round, i stepping by one from its
        argument, whose test to go on is `test` of {c}, the counter before
        the step, {i}, the one after it, and {m}, the bound:

             first   c = i;  i = i + 1;  body of c;  goes on by test
             last    body of i;  i = i + 1;  goes on by test
             leave   body of i;  leaves where not test;  i = i + 1
             top     leaves where not test;  body of i;  i = i + 1

        ahead of the loop, more of the body, behind the step, locals: wasm text;
        old: c is read past the loop.  runs: (length, i, m), the length -1
        for no array.  copied, vec: what becomes of it"""
        step = "(local.set $i (%s.%s (local.get $i) (%s.const %d)))" % (t, "sub" if down else "add", t, by)
        at = get("c") if shape == "first" else get("i")
        idx = "(%s.add %s (%s.const %d))" % (t, at, t, off) if off else at
        idx = "(i32.wrap_i64 %s)" % idx if t == "i64" else idx
        body = (body or READ % "{x}").format(x=idx, c=at)
        tst = test.format(c=at, i=get("i"), m=get("m"), t=t)
        leave = "(br_if $x (i32.eqz %s))" % tst if test else ""
        o = {"first": ["(loop $l", "(local.set $c (local.get $i))", step, body, more, "(br_if $l %s))" % tst],
             "last": ["(loop $l", body, more, step, "(br_if $l %s))" % tst],
             "leave": ["(block $x (loop $l", body, more, leave, step, behind, "(br $l)))"],
             "top": ["(block $x (loop $l", leave, body, more, step, "(br $l)))"]}[shape]
        w = (lambda v: v) if t == "i64" else (lambda v: "(i64.extend_i32_s %s)" % v)
        self.text.append(
            "  (func $%s (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i %s) (param $m %s) (result i64)\n"
            "    (local $s i32) (local $c %s) (local $k i32)%s\n    %s\n"
            "    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul %s (i64.const 0x100000001B3))))"
            % (name, t, t, t, locals, "\n      ".join(x for x in [ahead] + o if x),
               w(get("i")) if not old else "(i64.add %s (i64.mul %s (i64.const 1000003)))" % (w(get("i")), w(get("c")))))
        self.text.append(
            '  (func (export "%s") (param $n i32) (param $i %s) (param $m %s) (result i64) (local $b (ref null $i32)) (local $r i64)\n'
            "    (local.set $b (call $ints (local.get $n) (i32.const 5000)))\n"
            "    (local.set $r (call $%s (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))\n"
            "    (call $held (local.get $b) (local.get $r)))" % (name, t, t, name))
        if grid:
            self.grid(name, t, down, "{c}" in test)
        self.runs += [(name, *r) for r in runs]
        self.copied += copied
        self.vecs += copied and vec

    def grid(self, name, t, down, incl):
        """every loop of 1 to 40 rounds from the index 0, 1 or 7 on"""
        num = lambda v: v if t == "i32" else "(i64.extend_i32_s %s)" % v
        lo, hi = "(local.get $lo)", "(i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1))"
        i, last = (hi, lo) if down else (lo, hi)
        m = last if incl else "(i32.%s %s (i32.const 1))" % ("sub" if down else "add", last)
        self.text.append(
            '  (func (export "%s_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)\n'
            "    (loop $o\n"
            "      (local.set $n (i32.const 1))\n"
            "      (local.set $a (call $ints (i32.const 47) (i32.const 77)))\n"
            "      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))\n"
            "      (loop $l\n"
            "        (local.set $h (call $mix (local.get $h) (call $%s (local.get $a) (local.get $b) %s %s)))\n"
            "        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))\n"
            "      (local.set $h (call $held (local.get $b) (local.get $h)))\n"
            "      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))\n"
            "    (local.get $h))" % (name, name, num(i), num(m)))
        self.runs.append((name + "_all",))

    def known(self, name, i, m, checks, down=False):
        """the loop `first`, or `last` down, from i to m of an array of 100,
        or of n and from its length to an argument (i None): the compiler knows
        then what the copy is entered by, or some of it.  checks: those left,
        where only one of the two loops is"""
        n = i is None
        self.text.append(
            '  (func $%s (export "%s")%s (result i32) (local $a (ref $i32)) (local $i i32) (local $c i32) (local $s i32)\n'
            "    (local.set $a (array.new_default $i32 %s))\n"
            "    (array.set $i32 (local.get $a) (i32.const 99) (i32.const 7))\n"
            "    (local.set $i %s)\n"
            "    (loop $l\n"
            "      (local.set $c (local.get $i))\n"
            "      (local.set $i (i32.%s (local.get $i) (i32.const 1)))\n"
            "      %s\n"
            "      (br_if $l (i32.ne %s %s)))\n"
            "    (local.get $s))" % (name, name, " (param $n i32) (param $m i32)" if n else "", "(local.get $n)" if n else "(i32.const 100)",
                                    "(array.len (local.get $a))" if n else "(i32.const %d)" % i,
                                    "sub" if down else "add", READ % get("i" if down else "c"), get("i" if down else "c"),
                                    get("m") if n else "(i32.const %d)" % m))
        self.runs += [(name, 120, 5), (name, 100, 0), (name, 100, -1), (name, 100, 100)] if n else [(name,)]
        if not n:
            self.shapes.append((name, checks))
        self.copied += 1
        self.vecs += not checks


READ = "(local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) %s)))"
NE_C, NE_I = "({t}.ne {c} {m})", "({t}.ne {i} {m})"
# to the end, past it, from the bound on, from past it, from below the array, and of none
UP_C = [(9, 0, 8), (9, 0, 9), (9, 3, 3), (9, 4, 3), (9, -1, 5), (-1, 0, 3)]
UP_I = [(9, 0, 9), (9, 0, 10), (9, 3, 3), (9, 4, 3), (9, -1, 5), (-1, 0, 3)]
DOWN_C = [(9, 8, 0), (9, 9, 0), (9, 3, 3), (9, 3, 4), (9, 5, -1), (-1, 3, 0)]
DOWN_I = [(9, 8, -1), (9, 9, -1), (9, 3, 3), (9, 3, 4), (9, 5, -2), (-1, 3, 0)]
FOUND = sum((k + 77) * 0x9E3779B1 for k in range(5, 24)) & 0xffffffff      # (a[0] to a[18])


def cases():
    F = Fns()
    # up: what it is that is not the bound
    F.loop("incl", "first", NE_C, UP_C)
    F.loop("excl", "last", NE_I, UP_I)
    F.loop("leave", "leave", NE_C, UP_C[:4], old=True)
    F.loop("before", "first", "({t}.lt_s {c} {m})", UP_C, old=True)
    F.loop("plus3", "last", "({t}.ne ({t}.add {i} ({t}.const 3)) {m})", [(9, 0, 12), (9, 0, 13), (9, 3, 6), (9, 3, 7)], grid=False)
    F.loop("round", "top", NE_I, UP_I[:4])
    # down
    F.loop("downto", "first", NE_C, DOWN_C, down=True)
    F.loop("down", "last", NE_I, DOWN_I, down=True)
    F.loop("down_leave", "leave", NE_C, DOWN_C[:4], down=True)
    F.loop("down_before", "first", "({t}.gt_s {c} {m})", DOWN_C[:5], down=True)
    F.loop("while", "last", "{i}", [(9, 9, 5), (9, 10, 5), (9, 0, 5), (9, -1, 5)], down=True, off=-1, grid=False)
    F.loop("postdec", "first", "{c}", [(9, 8, 5), (9, 9, 5), (9, 0, 5), (9, -1, 5)], down=True, grid=False)
    # i64
    F.loop("incl64", "first", NE_C, UP_C[:4], t="i64")
    F.loop("excl64", "last", NE_I, UP_I[:4], t="i64")
    F.loop("downto64", "first", NE_C, DOWN_C[:4], t="i64", down=True, old=True)
    F.loop("ahead64", "last", NE_I, [(9, 0, 8), (9, 0, 9), (9, 3, 3), (9, -2, 3)], t="i64", off=1, grid=False)
    F.loop("while64", "last", "(i32.eqz (i64.eqz {i}))", [(9, 9, 5), (9, 10, 5), (9, 0, 5)], t="i64", down=True, off=-1, grid=False)
    # what else is in the loop
    F.loop("window", "first", "({t}.ne {m} {c})", [(9, 1, 7), (9, 1, 8), (9, 0, 5), (9, 3, 2)], grid=False,
           body=" ".join(READ % x for x in ("(i32.sub {c} (i32.const 1))", "{c}", "(i32.add {c} (i32.const 1))")))
    F.loop("write", "first", NE_C, UP_C[:4],
           body="(array.set $i32 (local.get $b) {x} (i32.xor (array.get $i32 (local.get $a) {x}) (i32.const 5)))")
    F.loop("found", "leave", NE_C, UP_C[:4] + [(47, 0, 40)], vec=False, more="(br_if $x (i32.eq (local.get $s) (i32.const %d)))" % FOUND)
    F.loop("pair", "first", NE_C, UP_C[:4], ahead="(local.set $k (i32.const 2))", grid=False,
           body="(array.set $i32 (local.get $b) (local.get $k) (array.get $i32 (local.get $a) {x}))"
                " (local.set $k (i32.add (local.get $k) (i32.const 1)))")
    F.loop("shift", "first", NE_C, [(9, 0, 4), (9, 0, 5), (9, 3, 3), (9, 4, 3), (9, -1, 3)], grid=False,
           ahead="(local.set $k (i32.shr_u (array.len (local.get $a)) (i32.const 1)))",
           body="(array.set $i32 (local.get $b) (i32.add {c} (local.get $k)) (array.get $i32 (local.get $a) {c}))")
    F.loop("both", "leave", NE_C, [(9, 4, 1), (9, 4, 0), (9, 4, -4), (9, 1, 2), (9, 5, 1), (9, 0, 3)], down=True, off=4, grid=False,
           behind="(br_if $x (i32.eqz (local.get $i)))")
    F.loop("early", "leave", "(i32.ne (local.get $s) (i32.const 7))", [(9, 8, 0), (9, 9, 0), (9, 1, 0), (9, 0, 0)], down=True, vec=False, grid=False,
           behind="(br_if $l (local.get $i)) (br $x)")
    F.loop("either64", "first", NE_C, [(9, 0, 6), (9, 0, 7), (9, 3, 3), (9, -3, 3)], t="i64", grid=False,
           body=READ % "(i32.add (i32.wrap_i64 (local.get $i)) (i32.const 1))")
    # the ends of the numbers: the bound is one, or the rounds go past one
    F.loop("last", "first", NE_C, [(9, MAX - 2, MAX), (9, MAX - 2, MAX - 1), (9, MAX, MAX), (9, MAX - 2, MIN + 1), (9, MAX - 2, MIN + 6)],
           off=2 - MAX, grid=False, vec=False)
    F.loop("over", "last", NE_I, [(9, MAX - 2, MIN + 3), (9, MAX - 2, MIN + 6), (9, MAX - 2, MIN + 7), (9, MAX - 2, MIN)],
           off=2 - MAX, grid=False, vec=False)
    F.loop("least", "first", NE_C, [(9, MIN + 5, MIN), (9, MIN, MIN), (9, MIN + 8, MIN + 2), (9, MIN + 9, MIN)],
           down=True, off=MIN, grid=False, vec=False)
    F.loop("zero", "last", NE_I, [(9, -3, 6), (9, -3, 7), (9, -3, -3), (9, -4, 2)], off=3, grid=False)
    # what is no such loop
    F.loop("step2", "first", NE_C, [(9, 0, 8), (9, 0, 7), (9, 1, 7)], by=2, copied=False, grid=False)
    F.loop("below", "first", "(i32.lt_u {c} {m})", [(9, -1, 5), (9, 0, 5), (9, -1, 0), (9, 0, 8)], off=1, copied=False, grid=False)
    F.loop("less3", "last", "(i32.lt_s (i32.add {i} (i32.const 3)) {m})", [(9, MAX - 4, MIN + 2), (9, MAX - 4, MIN + 6)],
           ahead="(local.set $k (i32.add (array.len (local.get $a)) (i32.const %d)))" % (4 - MAX - 9 + (1 << 32)),
           body=READ % "(i32.add {c} (local.get $k))", copied=False, grid=False)
    F.loop("reads", "leave", NE_C, UP_C[:4], copied=False, behind=(READ % "(local.get $i)").replace("$a", "$b"))
    F.loop("some", "leave", "", [(9, 0, 8), (9, 0, 7), (9, 0, 6), (9, 0, 5), (9, 3, 3), (9, 4, 4)], copied=False, grid=False,
           more="(if (i32.and (local.get $s) (i32.const 1)) (then (br_if $x (i32.eq (local.get $i) (local.get $m))))"
                " (else (array.set $i32 (local.get $b) (local.get $i) (i32.const 3))))")
    F.loop("moves", "first", "({t}.ne {c} (i32.sub {m} (i32.and (local.get $s) (i32.const 1))))", UP_C[:4], copied=False, grid=False)
    F.loop("calls", "top", NE_I, UP_I[:4], copied=False, grid=False,
           more="(local.set $s (i32.xor (local.get $s) (i32.wrap_i64 (call $held (local.get $b) (i64.extend_i32_u (local.get $s))))))")
    F.known("to_99", 0, 99, 0)
    F.known("to_100", 0, 100, 1)
    F.known("at_99", 99, 99, 0)
    F.known("from_101", 101, 5, 1, down=True)
    F.known("from_len", None, None, 0, down=True)
    return F


HEAD = """\
;; Loops over arrays that go on while a counter is not its bound, stepping by
;; one (opt.c bv_loop), from test/gen_ne_loops.py; test/wateval.py works out
;; every answer.  Behind tests that the array is long enough and the start on
;; the near side of the bound runs a copy that goes on while the next value
;; lies there: it has no bounds check, and is vectorised.  From the bound or
;; from past it the loop as it was goes on until it traps.
;;
;; NAME n i m is one loop over an array of n (-1: none) from i to m; NAME_all
;; is many of 1 to 40 rounds.  The sum of what is read, a[i], the counter past
;; the loop, and what was written make the answer.
;;   incl excl       while i != m, of the i before the step and behind it; the
;;                   same in i64, and downto and down
;;   leave           it leaves by i == m ahead of the step (down_leave)
;;   before          while i++ < m (down_before: i-- > m)
;;   plus3           while i + 3 != m
;;   round           with its test at the top
;;   while postdec   a[i - 1] while --i, and a[i] while i--
;;   ahead64         a[i + 1], in i64
;;   window write found pair shift
;;                   a[i - 1] + a[i] + a[i + 1]; b[i] = a[i] ^ 5; left early for
;;                   the sum; b[k++] = a[i]; b[i + k] = a[i]
;;   both            it leaves by i == m, steps, and goes on while i is not 0,
;;                   which comes before m from 4 to -4
;;   early           it leaves by the sum, steps, and goes on while i is not 0
;;   either64        a[(int) (i + 1) + 1], in i64
;;   last over least zero
;;                   to the greatest number, on past it to the least, down to
;;                   the least, and from -3 to above 0
;; and loops with no such copy:
;;   step2           by two, past its bound and on
;;   below less3     while i++ < m unsigned, from -1; while i + 3 < m where that
;;                   passes the greatest number
;;   reads           leaves by i == m, and reads b behind the step
;;   some            looks for the end in some rounds alone, writes b[i] in the others
;;   moves           a bound that is another in every round
;;   calls           with its test at the top, and a call
;; to_99 to_100 at_99 from_101 are loops of an array of 100 whose tests the
;; compiler decides: the shapes count the checks of the one loop that stays.
;; from_len goes down from the length of n, as the copy may, to m.
"""


def write(path, head, F, more=""):
    text = "(module\n" + PRE + "\n".join(F.text) + ")\n"
    M = wateval.Module(text)
    with open(path, "w", newline="\n") as f:
        f.write(head)
        # (and $ints' loop, which is vectorised)
        f.write(";; stats -O2 -fno-inline: bce_versioned=%d vectorised=%d%s\n" % (F.copied, F.vecs + 1, more))
        for name, n in F.shapes:
            f.write(";; shape: %s b\\.hs=%d\n" % (name, n))
        for r in F.runs:
            f.write(";; run: %s => %s\n" % (" ".join(map(str, r)), M.answer(*r)))
        f.write(text)
    print("wrote %s: %d functions, %d runs" % (path, len(F.text), len(F.runs)))


if __name__ == "__main__":
    write(sys.argv[1], HEAD, cases(), " bce_version_sym=2")

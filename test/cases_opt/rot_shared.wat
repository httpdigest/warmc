;; Loops tested at the top whose way out goes where a break in the body goes,
;; too: turned round (opt.c rotate_one), the block past them takes what the
;; loop leaves from each of its ways.  Where both tests are of the loop's
;; counters (rot_counted): it may run in vectors then.  A search leaves by
;; what it read, and stays as it is, its ways out laid out for that
;; (exit_defer.wat).
;;
;;   counted   i < n, i < m: turned
;;   behind    i < n, i + 1 < m, the second in a block that reads nothing the
;;             header makes but the sum it hands on: turned
;;   lengths   i < a.length, i < b.length: turned
;;   scaled    i < n, i * 4 + 8 < m: turned
;;   away      j, 2 on a round, beside i: turned
;;   found     a break by what was read
;;   sought    a break by a counter, under a test at the top of what the last
;;             round read
;;   next      a loop in another, whose way out goes to the other's header, which
;;             lies ahead of all that reads what this one's makes: turned
;;   merged    a counter of rounds in one arm only
;;   mixed     a break by one of two sums of the counter, each from an arm
;;   masked    a break by the counter's bits: no sum of it
;;   apart     found's break with a block of its own to go to: turned
;;   last      what the round before read, which only the code past the loop
;;             reads: turned
;;   either    a break with one of two numbers, one of which a jump brings
;;   chosen    the same with numbers from ahead of the loop, so that both ways
;;             of one branch lead past it: turned
;;   which     one of two objects: both ways of one branch lead there: turned
;;   stored    a break that stores first: the jump behind it is no test
;;   few       six values of the last round that only the code past the loop
;;             reads, each brought there from both ways out: turned
;;   many      seven: more than rotation hands on (WARMC_ROT_ESC)
;;   field     i < o.n, a field, of an object that may be none: turned
;;   shrinks   the same, and every third round takes one off: turned, and
;;             read as often as before
;;
;; stats -O2: rotated=14
;; run: counted 0 5 => i32:0
;; run: counted 5 0 => i32:0
;; run: counted 5 9 => i32:120
;; run: counted 9 5 => i32:120
;; run: counted 7 7 => i32:182
;; run: counted 40 33 => i32:1716
;; run: lengths 0 5 => i32:0
;; run: lengths 5 9 => i32:245
;; run: lengths 9 5 => i32:245
;; run: lengths 40 33 => i32:1617
;; run: scaled 9 0 => i32:0
;; run: scaled 9 9 => i32:32
;; run: scaled 9 45 => i32:360
;; run: scaled 40 73 => i32:816
;; run: away 9 0 => i32:0
;; run: away 9 9 => i32:160
;; run: away 9 40 => i32:324
;; run: found 9 0 => i32:0
;; run: found 9 10 => i32:160
;; run: found 9 99 => i32:324
;; run: sought 9 0 => i32:28
;; run: sought 9 10 => i32:198
;; run: sought 9 99 => i32:324
;; run: behind 9 5 => i32:600030
;; run: behind 5 9 => i32:600055
;; run: behind 40 33 => i32:38411440
;; run: behind 0 4 => i32:0
;; run: behind 7 0 => i32:0
;; run: mixed 9 5 => i32:0
;; run: mixed 9 9 => i32:0
;; run: mixed 9 14 => i32:198
;; run: mixed 5 99 => i32:160
;; run: mixed 40 33 => i32:1224
;; run: next 9 5 => i32:9600154
;; run: next 5 9 => i32:4800180
;; run: next 0 4 => i32:0
;; run: next 7 1 => i32:0
;; run: next 7 2 => i32:1700022
;; run: merged 9 0 => i32:0
;; run: merged 9 3 => i32:307
;; run: merged 9 99 => i32:1251
;; run: masked 9 0 => i32:324
;; run: masked 9 70 => i32:280
;; run: masked 9 77 => i32:28
;; run: masked 30 66 => i32:468
;; run: apart 9 0 => i32:100000
;; run: apart 9 10 => i32:100020
;; run: apart 9 99 => i32:324
;; run: last 9 0 => i32:-1000
;; run: last 9 1 => i32:0
;; run: last 9 5 => i32:8060
;; run: last 5 9 => i32:8060
;; run: last 0 9 => i32:-1000
;; run: last 40 33 => i32:67168
;; run: either 9 0 => i32:7000
;; run: either 9 3 => i32:7009
;; run: either 9 6 => i32:1036
;; run: either 9 8 => i32:1064
;; run: either 9 9 => i32:81
;; run: either 5 9 => i32:25
;; run: either 0 0 => i32:0
;; run: chosen 9 0 => i32:0
;; run: chosen 9 3 => i32:3000009
;; run: chosen 9 6 => i32:9036
;; run: chosen 9 8 => i32:9064
;; run: chosen 9 9 => i32:81
;; run: chosen 5 9 => i32:25
;; run: chosen 0 0 => i32:0
;; run: which 9 0 => i32:7000
;; run: which 9 3 => i32:7009
;; run: which 9 6 => i32:1036
;; run: which 9 8 => i32:1064
;; run: which 9 9 => i32:81
;; run: which 5 9 => i32:25
;; run: which 0 0 => i32:0
;; run: which 40 33 => i32:2089
;; run: stored 9 0 => i32:100
;; run: stored 9 3 => i32:112
;; run: stored 9 6 => i32:142
;; run: stored 9 8 => i32:172
;; run: stored 9 9 => i32:81
;; run: stored 5 9 => i32:25
;; run: stored 0 0 => i32:0
;; run: stored 40 33 => i32:1222
;; run: few 9 0 => i32:0
;; run: few 9 3 => i32:2150367
;; run: few 9 6 => i32:2973930
;; run: few 9 8 => i32:3522982
;; run: few 9 9 => i32:3797511
;; run: few 5 9 => i32:2699407
;; run: few 0 0 => i32:0
;; run: few 40 33 => i32:10386807
;; run: many 9 0 => i32:0
;; run: many 9 3 => i32:16974141
;; run: many 9 6 => i32:22738962
;; run: many 9 8 => i32:26582186
;; run: many 9 9 => i32:28503801
;; run: many 5 9 => i32:20817353
;; run: many 0 0 => i32:0
;; run: many 40 33 => i32:74623161
;; run: field -1 => trap: null reference
;; run: field 0 => i32:0
;; run: field 1 => i32:1000
;; run: field 9 => i32:9036
;; run: shrinks -1 => trap: null reference
;; run: shrinks 0 => i32:0
;; run: shrinks 1 => i32:1000
;; run: shrinks 9 => i32:7021
;; run: shrinks 40 => i32:30435
(module
  (type $a (array (mut i32)))
  (type $o (struct (field $n (mut i32)) (field $s (mut i32))))
  (func $o (param $n i32) (result (ref null $o))
    (if (result (ref null $o)) (i32.eq (local.get $n) (i32.const -1)) (then (ref.null $o)) (else (struct.new $o (local.get $n) (i32.const 0)))))
  (func $field (param $o (ref null $o)) (result i32) (local $i i32)
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (struct.get $o $n (local.get $o))))
        (i32.store (i32.const 800) (i32.add (i32.load (i32.const 800)) (local.get $i)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (i32.load (i32.const 800)) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "field") (param $n i32) (result i32)
    (call $field (call $o (local.get $n))))
  (func $shrinks (param $o (ref null $o)) (result i32) (local $i i32)
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (struct.get $o $n (local.get $o))))
        (struct.set $o $s (local.get $o) (i32.add (struct.get $o $s (local.get $o)) (local.get $i)))
        (struct.set $o $n (local.get $o) (i32.sub (struct.get $o $n (local.get $o)) (i32.eqz (i32.rem_u (local.get $i) (i32.const 3)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (struct.get $o $s (local.get $o)) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "shrinks") (param $n i32) (result i32)
    (call $shrinks (call $o (local.get $n))))
  (memory 1)
  (func $fill (param $n i32) (local $i i32)
    (loop $l
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (i32.shl (local.get $i) (i32.const 1)))
      (br_if $l (i32.le_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
  (func (export "counted") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $i) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 20))))
  (func (export "lengths") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (local $a (ref $a)) (local $b (ref $a))
    (local.set $a (array.new $a (i32.const 6) (local.get $n)))
    (local.set $b (array.new $a (i32.const 7) (local.get $m)))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (array.len (local.get $a))))
        (br_if $out (i32.ge_s (local.get $i) (array.len (local.get $b))))
        (local.set $s (i32.add (local.get $s)
          (i32.add (array.get $a (local.get $a) (local.get $i)) (array.get $a (local.get $b) (local.get $i)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 36))))
  (func (export "scaled") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (i32.add (i32.mul (local.get $i) (i32.const 4)) (i32.const 8)) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 32))))
  (func (export "away") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (local.set $j (i32.add (local.get $j) (i32.const 2)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (i32.mul (local.get $i) (i32.const 10)) (i32.mul (local.get $j) (i32.const 9)))))
  (func (export "found") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.eq (local.tee $x (i32.load (i32.shl (local.get $i) (i32.const 2)))) (local.get $k)))
        (local.set $s (i32.add (local.get $s) (local.get $x)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 28))))
  (func (export "sought") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 99))
    (local.set $x (i32.const -1))
    (block $out
      (loop $l
        (br_if $out (i32.eq (local.get $x) (local.get $k)))
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
        (local.set $s (i32.add (local.get $s) (local.get $x)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 28))))
  (func (export "behind") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (local.set $j (i32.add (local.get $i) (i32.const 1)))
        (if (i32.and (local.get $i) (i32.const 3))
          (then (i32.store (i32.const 800) (i32.add (i32.load (i32.const 800)) (local.get $i)))))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.mul (local.get $j) (local.get $j))))
        (local.set $i (local.get $j))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (i32.load (i32.const 800)) (i32.const 100000))))
  (func (export "next") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (block $out
      (loop $o
        (br_if $out (i32.ge_s (local.tee $j (i32.add (local.get $j) (i32.const 1))) (local.get $m)))
        (local.set $i (i32.const 0))
        (loop $l
          (br_if $o (i32.ge_s (local.get $i) (local.get $n)))
          (if (i32.and (local.get $i) (i32.const 3))
            (then (i32.store (i32.const 800) (i32.add (i32.load (i32.const 800)) (local.get $i)))))
          (local.set $s (i32.add (local.get $s) (i32.xor (local.get $i) (local.get $j))))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br $l))))
    (i32.add (local.get $s) (i32.mul (i32.load (i32.const 800)) (i32.const 100000))))
  (func (export "mixed") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
        (if (i32.and (local.get $x) (i32.const 2))
          (then (local.set $j (i32.add (local.get $i) (i32.const 5)))
                (i32.store offset=1024 (i32.const 0) (local.get $x)))
          (else (local.set $j (i32.add (local.get $i) (i32.const 9)))
                (i32.store offset=2048 (i32.const 0) (local.get $x))))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (local.get $x)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 28))))
  (func (export "merged") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $x (i32.load (i32.shl (i32.add (local.get $i) (local.get $j)) (i32.const 2))))
        (if (i32.and (local.get $x) (i32.const 2))
          (then (local.set $i (i32.add (local.get $i) (i32.const 1)))
                (i32.store offset=1024 (i32.const 0) (local.get $x)))
          (else (local.set $j (i32.add (local.get $j) (i32.const 1)))
                (i32.store offset=2048 (i32.const 0) (local.get $x))))
        (local.set $s (i32.add (local.get $s) (local.get $x)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (i32.mul (local.get $i) (i32.const 28)) (i32.mul (local.get $j) (i32.const 77)))))
  (func (export "masked") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.lt_u (i32.xor (local.get $i) (i32.const 77)) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 28))))
  (func (export "apart") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (if (i32.eq (local.tee $x (i32.load (i32.shl (local.get $i) (i32.const 2)))) (local.get $k))
          (then (return (i32.add (local.get $s) (i32.const 100000)))))
        (local.set $s (i32.add (local.get $s) (local.get $x)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 28))))
  (func (export "last") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 99))
    (local.set $x (i32.const -1))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $i) (local.get $m)))
        (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
        (local.set $s (i32.add (local.get $s) (i32.mul (local.get $x) (i32.const 3))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $x) (i32.const 1000))))
  (func (export "either") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32) (local $w i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (if (i32.ge_s (local.get $i) (local.get $m))
          (then
            (local.set $w (i32.const 1000))
            (br_if $out (i32.gt_s (local.get $i) (i32.const 5)))
            (local.set $w (i32.const 7000))
            (br $out)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (local.get $w) (local.get $i))))
  (func (export "chosen") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32) (local $w i32) (local $x i32) (local $y i32)
    (call $fill (i32.const 99))
    (local.set $x (i32.mul (local.get $n) (i32.const 1000)))
    (local.set $y (i32.mul (local.get $m) (i32.const 1000000)))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (if (i32.ge_s (local.get $i) (local.get $m))
          (then
            (local.set $w (local.get $x))
            (br_if $out (i32.gt_s (local.get $i) (i32.const 5)))
            (local.set $w (local.get $y))
            (br $out)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (local.get $w) (local.get $i))))
  (func $which (param $n i32) (param $m i32) (param $w (ref null $o)) (param $p (ref null $o)) (param $q (ref null $o)) (result i32)
    (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (if (i32.ge_s (local.get $i) (local.get $m))
          (then
            (local.set $w (local.get $p))
            (br_if $out (i32.gt_s (local.get $i) (i32.const 5)))
            (local.set $w (local.get $q))
            (br $out)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (struct.get $o $n (local.get $w)) (local.get $i))))
  (table 1 funcref) (elem (i32.const 0) $which)
  (func (export "which") (param $n i32) (param $m i32) (result i32)
    (call_indirect (param i32 i32 (ref null $o) (ref null $o) (ref null $o)) (result i32)
      (local.get $n) (local.get $m) (call $o (i32.const 0)) (call $o (i32.const 1000)) (call $o (i32.const 7000)) (i32.const 0)))
  (func (export "stored") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (i32.store offset=1024 (i32.const 0) (i32.const 0))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (if (i32.ge_s (local.get $i) (local.get $m))
          (then (i32.store offset=1024 (i32.const 0) (i32.add (local.get $i) (i32.const 100))) (br $out)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (i32.load offset=1024 (i32.const 0)) (local.get $i))))
  (func (export "few") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (local $a i32) (local $b i32) (local $c i32) (local $d i32) (local $e i32) (local $f i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $i) (local.get $m)))
        (local.set $a (i32.load offset=4 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $b (i32.load offset=8 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $c (i32.load offset=12 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $d (i32.load offset=16 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $e (i32.load offset=20 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $f (i32.load offset=24 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (call $seven (i32.add (local.get $s) (local.get $i))
      (local.get $a) (local.get $b) (local.get $c) (local.get $d) (local.get $e) (local.get $f) (i32.const 0)))
  (func (export "many") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (local $a i32) (local $b i32) (local $c i32) (local $d i32) (local $e i32) (local $f i32) (local $g i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $i) (local.get $m)))
        (local.set $a (i32.load offset=4 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $b (i32.load offset=8 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $c (i32.load offset=12 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $d (i32.load offset=16 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $e (i32.load offset=20 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $f (i32.load offset=24 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $g (i32.load offset=28 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (call $seven (i32.add (local.get $s) (local.get $i))
      (local.get $a) (local.get $b) (local.get $c) (local.get $d) (local.get $e) (local.get $f) (local.get $g)))
  (func $seven (param $s i32) (param $a i32) (param $b i32) (param $c i32) (param $d i32) (param $e i32) (param $f i32) (param $g i32) (result i32)
    (i32.add (local.get $s) (i32.mul (i32.const 7) (i32.add (local.get $a) (i32.mul (i32.const 7) (i32.add (local.get $b)
      (i32.mul (i32.const 7) (i32.add (local.get $c) (i32.mul (i32.const 7) (i32.add (local.get $d)
      (i32.mul (i32.const 7) (i32.add (local.get $e) (i32.mul (i32.const 7) (i32.add (local.get $f)
      (i32.mul (i32.const 7) (local.get $g)))))))))))))))))

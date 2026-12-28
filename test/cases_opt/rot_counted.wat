;; Which loops with a second way out to where the test at their top goes are
;; turned round (opt.c rotate_one; rot_shared.wat): those both of whose tests
;; are of the loop's counters (rot_counted), and what the block past them is
;; handed from each way.
;;
;; What makes a counter:
;;
;;   skips     j, one more a round or, the other way round, the same: turned
;;   down      n down, by a subtraction: turned
;;   crossed   i and j, each the other's next
;;   strides   i, k more a round, an argument
;;   jumps jumped
;;             j, one more a round or, the other way round, what was read;
;;             the one way round first, and the other
;;   joined    j, which two arms bring
;;
;; What makes a test of counters:
;;
;;   zero      n == 0, n < m: turned
;;   wrapped signed unsigned
;;             a counter's low half, and one widened: turned
;;   both pair an or and an and of two tests: turned
;;   rest less times unlike
;;             m - i == 0, 3 > m - i, i * m > 99, i + i != j: turned
;;   table     a break by a br_table
;;   fields    i < o.n, a field written in the loop, and i < m
;;   reads     the same field, tested at the top alone, what was read used in
;;             the loop and past it: turned
;;
;; What is handed on, 16 values for the two ways out of the test:
;;
;;   forked    past the break two ways to one block, each with a number of its
;;             own: turned
;;   states    past the loop two blocks that go on to each other, one for each
;;             way out, the one at the top hinted likely: turned
;;   tangled   the same, the block from the top reading n * 3, which is made
;;             there: neither way out leads to the other block alone
;;   seven     i and seven more that only the code past the loop reads: turned
;;   eight     i and eight more
;;
;; stats -O2: rotated=16
;; run: skips 0 5 => i32:0
;; run: skips 9 0 => i32:0
;; run: skips 9 2 => i32:202002
;; run: skips 9 9 => i32:509072
;; run: skips 40 11 => i32:1123506
;; run: skips 3 40 => i32:203006
;; run: down 0 0 => i32:0
;; run: down 9 0 => i32:90
;; run: down 9 4 => i32:4070
;; run: down 4 9 => i32:4000
;; run: down 40 7 => i32:8584
;; run: down -5 -9 => i32:-5000
;; run: crossed 0 5 => i32:0
;; run: crossed 9 0 => i32:0
;; run: crossed 9 9 => i32:1109036
;; run: crossed 30 20 => i32:2020170
;; run: strides 0 5 1 => i32:0
;; run: strides 9 5 1 => i32:5020
;; run: strides 5 9 2 => i32:6012
;; run: strides 40 33 3 => i32:33330
;; run: jumps 0 5 => i32:0
;; run: jumps 9 0 => i32:0
;; run: jumps 9 3 => i32:602002
;; run: jumps 9 99 => i32:9409072
;; run: jumps 40 999 => i32:41560
;; run: jumped 0 5 => i32:0
;; run: jumped 9 0 => i32:0
;; run: jumped 9 3 => i32:403006
;; run: jumped 9 99 => i32:3509072
;; run: jumped 40 999 => i32:6641560
;; run: joined 0 5 => i32:0
;; run: joined 9 4 => i32:0
;; run: joined 9 5 => i32:2002
;; run: joined 9 7 => i32:4012
;; run: joined 40 33 => i32:30870
;; run: zero 0 5 => i32:0
;; run: zero 9 0 => i32:90
;; run: zero 9 5 => i32:4070
;; run: zero 40 7 => i32:7598
;; run: wrapped 0 5 => i32:0
;; run: wrapped 9 5 => i32:5020
;; run: wrapped 5 9 => i32:5020
;; run: wrapped 40 33 => i32:34056
;; run: signed -20 -21 5 => i32:-20000
;; run: signed -20 -5 5 => i32:-3760
;; run: signed -20 5 -5 => i32:-3760
;; run: signed -3 40 33 => i32:36590
;; run: unsigned -1 0 => i32:1000
;; run: unsigned 9 5 => i32:6030
;; run: unsigned 5 9 => i32:6030
;; run: unsigned 40 33 => i32:35122
;; run: both 0 5 => i32:0
;; run: both 9 5 => i32:3006
;; run: both 5 40 => i32:5020
;; run: both 40 99 => i32:14182
;; run: both -1 21 => i32:11110
;; run: pair 0 0 => i32:0
;; run: pair 9 4 => i32:5020
;; run: pair 9 9 => i32:9072
;; run: pair 40 7 => i32:20380
;; run: pair 40 33 => i32:34056
;; run: rest 0 5 => i32:0
;; run: rest 9 5 => i32:5020
;; run: rest 9 0 => i32:0
;; run: rest 40 33 => i32:34056
;; run: less 0 5 => i32:0
;; run: less 9 2 => i32:0
;; run: less 9 7 => i32:5020
;; run: less 40 36 => i32:35122
;; run: times 0 5 => i32:0
;; run: times 9 11 => i32:9072
;; run: times 9 12 => i32:9072
;; run: times 9 50 => i32:2002
;; run: times 40 4 => i32:25600
;; run: unlike 0 0 => i32:0
;; run: unlike 9 0 => i32:9072
;; run: unlike 9 4 => i32:0
;; run: unlike 40 0 => i32:41560
;; run: table 0 5 => i32:0
;; run: table 9 4 => i32:7042
;; run: table 9 0 => i32:3006
;; run: table 40 25 => i32:28756
;; run: table 40 32 => i32:36190
;; run: fields -1 0 => trap: null reference
;; run: fields 0 5 => i32:0
;; run: fields 9 4 => i32:4012
;; run: fields 9 9 => i32:7042
;; run: fields 40 33 => i32:30870
;; run: reads -1 => trap: null reference
;; run: reads 0 => i32:0
;; run: reads 1 => i32:101001
;; run: reads 9 => i32:606160
;; run: reads 40 => i32:2738935
;; run: forked 0 5 => i32:0
;; run: forked 9 3 => i32:20492
;; run: forked 9 6 => i32:9000036
;; run: forked 9 9 => i32:81
;; run: forked 40 33 => i32:21602
;; run: states 0 0 0 => i32:7
;; run: states 9 5 1 => i32:1011
;; run: states 5 30 0 => i32:47
;; run: states 5 30 1 => i32:1008
;; run: states 9 99 0 => i32:115
;; run: states 20 40 1 => i32:1063
;; run: tangled 0 0 0 => i32:7
;; run: tangled 9 5 1 => i32:1011
;; run: tangled 5 30 0 => i32:247
;; run: tangled 5 30 1 => i32:1032
;; run: tangled 9 99 0 => i32:763
;; run: tangled 20 40 1 => i32:1667
;; run: seven 0 5 => i32:0
;; run: seven 9 5 => i32:649
;; run: seven 5 9 => i32:649
;; run: seven 40 33 => i32:3029
;; run: eight 0 5 => i32:0
;; run: eight 9 5 => i32:869
;; run: eight 5 9 => i32:869
;; run: eight 40 33 => i32:3809
(module
  (type $o (struct (field $n (mut i32)) (field $s (mut i32))))
  (func $o (param $n i32) (result (ref null $o))
    (if (result (ref null $o)) (i32.eq (local.get $n) (i32.const -1)) (then (ref.null $o)) (else (struct.new $o (local.get $n) (i32.const 0)))))
  (memory 1)
  (func $fill (param $n i32) (local $i i32)
    (loop $l
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (i32.shl (local.get $i) (i32.const 1)))
      (br_if $l (i32.le_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
  (func (export "skips") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br_if $l (i32.and (local.get $s) (i32.const 4)))
        (i32.store (i32.const 1024) (local.get $s))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (i32.mul (local.get $i) (i32.const 1000)) (i32.mul (local.get $j) (i32.const 100000)))))
  (func (export "down") (param $n i32) (param $m i32) (result i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.le_s (local.get $n) (i32.const 0)))
        (br_if $out (i32.le_s (local.get $n) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $n) (i32.const 2)))))
        (local.set $n (i32.sub (local.get $n) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $n) (i32.const 1000))))
  (func (export "crossed") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $k i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $k (i32.add (local.get $j) (i32.const 1)))
        (local.set $j (i32.add (local.get $i) (i32.const 3)))
        (local.set $i (local.get $k))
        (br $l)))
    (i32.add (local.get $s) (i32.add (i32.mul (local.get $i) (i32.const 1000)) (i32.mul (local.get $j) (i32.const 100000)))))
  (func (export "strides") (param $n i32) (param $m i32) (param $k i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $i) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (local.get $k)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "wrapped") (param $n i32) (param $m i32) (result i32) (local $i i64) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (i32.wrap_i64 (local.get $i)) (local.get $n)))
        (br_if $out (i32.ge_s (i32.wrap_i64 (local.get $i)) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (i32.wrap_i64 (local.get $i)) (i32.const 2)))))
        (local.set $i (i64.add (local.get $i) (i64.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (i32.wrap_i64 (local.get $i)) (i32.const 1000))))
  (func (export "signed") (param $i i32) (param $n i64) (param $m i64) (result i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i64.gt_s (i64.extend_i32_s (local.get $i)) (local.get $n)))
        (br_if $out (i64.lt_s (local.get $m) (i64.extend_i32_s (local.get $i))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 80)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "unsigned") (param $n i64) (param $m i64) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i64.gt_u (i64.extend_i32_u (local.get $i)) (local.get $n)))
        (br_if $out (i64.lt_u (local.get $m) (i64.extend_i32_u (local.get $i))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "both") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_u (local.get $i) (local.get $n)))
        (br_if $out (i32.or (i32.ge_s (local.get $j) (local.get $m)) (i32.gt_u (i32.add (local.get $i) (local.get $j)) (i32.const 40))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (local.set $j (i32.add (local.get $j) (i32.const 2)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "pair") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.eq (local.get $i) (local.get $n)))
        (br_if $out (i32.and (i32.ge_s (local.get $i) (local.get $m)) (i32.le_u (local.get $n) (local.get $j))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (local.set $j (i32.add (local.get $j) (i32.const 2)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "rest") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.eqz (i32.sub (local.get $m) (local.get $i))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "less") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.gt_s (i32.const 3) (i32.sub (local.get $m) (local.get $i))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "times") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.gt_s (i32.mul (local.get $i) (local.get $m)) (i32.const 99)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "zero") (param $n i32) (param $m i32) (result i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.eqz (local.get $n)))
        (br_if $out (i32.lt_u (local.get $n) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $n) (i32.const 2)))))
        (local.set $n (i32.add (local.get $n) (i32.const -1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $n) (i32.const 1000))))
  (func (export "table") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (block $go
          (br_table $go $go $go $out $go $go $out $go $go $go $out $go (i32.sub (local.get $i) (local.get $m))))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func $fields (param $o (ref null $o)) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (struct.get $o $n (local.get $o))))
        (br_if $out (i32.ge_s (local.get $i) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (struct.set $o $n (local.get $o) (i32.sub (struct.get $o $n (local.get $o)) (i32.eqz (i32.rem_u (local.get $i) (i32.const 3)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "fields") (param $n i32) (param $m i32) (result i32)
    (call $fields (call $o (local.get $n)) (local.get $m)))
  (func $reads (param $o (ref null $o)) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.tee $x (struct.get $o $n (local.get $o)))))
        (local.set $s (i32.add (local.get $s) (i32.mul (local.get $x) (i32.add (local.get $i) (i32.const 1)))))
        (struct.set $o $n (local.get $o) (i32.sub (local.get $x) (i32.and (local.get $i) (i32.const 1))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (i32.mul (local.get $i) (i32.const 1000)) (i32.mul (local.get $x) (i32.const 100000)))))
  (func (export "reads") (param $n i32) (result i32)
    (call $reads (call $o (local.get $n))))
  (func (export "joined") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (if (i32.and (local.get $i) (i32.const 1))
          (then (local.set $j (i32.add (local.get $i) (i32.const 2)))
                (i32.store offset=1024 (i32.const 0) (local.get $s)))
          (else (local.set $j (i32.add (local.get $i) (i32.const 4)))
                (i32.store offset=2048 (i32.const 0) (local.get $s))))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "jumps") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br_if $l (i32.and (local.get $s) (i32.const 4)))
        (i32.store (i32.const 1024) (local.get $s))
        (local.set $j (i32.load (i32.shl (local.get $j) (i32.const 2))))
        (br $l)))
    (i32.add (local.get $s) (i32.add (i32.mul (local.get $i) (i32.const 1000)) (i32.mul (local.get $j) (i32.const 100000)))))
  (func (export "jumped") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $j i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (if (i32.and (local.get $s) (i32.const 4))
          (then (local.set $j (i32.load (i32.shl (local.get $j) (i32.const 2))))
                (br $l)))
        (i32.store (i32.const 1024) (local.get $s))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (i32.mul (local.get $i) (i32.const 1000)) (i32.mul (local.get $j) (i32.const 100000)))))
  (func (export "unlike") (param $n i32) (param $j i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ne (i32.add (local.get $i) (local.get $i)) (local.get $j)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (local.set $j (i32.add (local.get $j) (i32.const 2)))
        (br $l)))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 1000))))
  (func (export "forked") (param $n i32) (param $m i32) (result i32) (local $i i32) (local $s i32)
    (local $w i32) (local $x i32) (local $y i32)
    (call $fill (i32.const 99))
    (local.set $x (i32.xor (local.get $m) (i32.const 0x5000)))
    (local.set $y (i32.mul (local.get $n) (i32.const 1000000)))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (if (i32.ge_s (local.get $i) (local.get $m))
          (then
            (local.set $w (local.get $x))
            (br_if $out (i32.and (local.get $m) (i32.const 1)))
            (local.set $w (local.get $y))
            (br $out)))
        (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $s) (i32.add (local.get $w) (local.get $i))))
  (func (export "states") (param $n i32) (param $m i32) (param $k i32) (result i32) (local $i i32) (local $s i32)
    (local $to i32)
    (call $fill (i32.const 99))
    (block $done
      (loop $go
        (block $two
          (block $one
            (block $first
              (br_table $first $one $two (local.get $to)))
            (loop $l
              (local.set $to (i32.const 1))
              (@metadata.code.branch_hint "\01") (br_if $go (i32.ge_s (local.get $i) (local.get $n)))
              (local.set $to (i32.const 2))
              (br_if $go (i32.ge_s (local.get $i) (local.get $m)))
              (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
              (local.set $i (i32.add (local.get $i) (i32.const 1)))
              (br $l)))
          (local.set $s (i32.add (local.get $s) (i32.mul (local.get $n) (i32.const 3))))
          (i32.store (i32.const 2048) (local.get $s))
          (br_if $done (i32.gt_s (local.get $s) (i32.const 1000)))
          (local.set $to (i32.const 2))
          (br $go))
        (local.set $s (i32.add (local.get $s) (i32.const 7)))
        (i32.store (i32.const 2052) (local.get $s))
        (br_if $done (i32.eqz (local.get $k)))
        (local.set $to (i32.const 1))
        (br $go)))
    (i32.add (local.get $s) (local.get $i)))
  (func (export "tangled") (param $n i32) (param $m i32) (param $k i32) (result i32) (local $i i32) (local $s i32)
    (local $to i32)
    (call $fill (i32.const 99))
    (block $done
      (loop $go
        (block $two
          (block $one
            (block $first
              (br_table $first $one $two (local.get $to)))
            (loop $l
              (local.set $to (i32.const 1))
              (@metadata.code.branch_hint "\01") (br_if $go (i32.ge_s (local.get $i) (i32.mul (local.get $n) (i32.const 3))))
              (local.set $to (i32.const 2))
              (br_if $go (i32.ge_s (local.get $i) (local.get $m)))
              (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
              (local.set $i (i32.add (local.get $i) (i32.const 1)))
              (br $l)))
          (local.set $s (i32.add (local.get $s) (i32.mul (local.get $n) (i32.const 3))))
          (i32.store (i32.const 2048) (local.get $s))
          (br_if $done (i32.gt_s (local.get $s) (i32.const 1000)))
          (local.set $to (i32.const 2))
          (br $go))
        (local.set $s (i32.add (local.get $s) (i32.const 7)))
        (i32.store (i32.const 2052) (local.get $s))
        (br_if $done (i32.eqz (local.get $k)))
        (local.set $to (i32.const 1))
        (br $go)))
    (i32.add (local.get $s) (local.get $i)))
  (func (export "seven") (param $n i32) (param $m i32) (result i32) (local $i i32)
    (local $x0 i32) (local $x1 i32) (local $x2 i32) (local $x3 i32) (local $x4 i32) (local $x5 i32) (local $x6 i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $i) (local.get $m)))
        (local.set $x0 (i32.load offset=0 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x1 (i32.load offset=4 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x2 (i32.load offset=8 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x3 (i32.load offset=12 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x4 (i32.load offset=16 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x5 (i32.load offset=20 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x6 (i32.load offset=24 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (i32.add (i32.add (i32.add (i32.add (i32.add (i32.add (local.get $i) (i32.mul (local.get $x0) (i32.const 3))) (i32.mul (local.get $x1) (i32.const 4))) (i32.mul (local.get $x2) (i32.const 5))) (i32.mul (local.get $x3) (i32.const 6))) (i32.mul (local.get $x4) (i32.const 7))) (i32.mul (local.get $x5) (i32.const 8))) (i32.mul (local.get $x6) (i32.const 9))))
  (func (export "eight") (param $n i32) (param $m i32) (result i32) (local $i i32)
    (local $x0 i32) (local $x1 i32) (local $x2 i32) (local $x3 i32) (local $x4 i32) (local $x5 i32) (local $x6 i32) (local $x7 i32)
    (call $fill (i32.const 99))
    (block $out
      (loop $l
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $out (i32.ge_s (local.get $i) (local.get $m)))
        (local.set $x0 (i32.load offset=0 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x1 (i32.load offset=4 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x2 (i32.load offset=8 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x3 (i32.load offset=12 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x4 (i32.load offset=16 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x5 (i32.load offset=20 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x6 (i32.load offset=24 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $x7 (i32.load offset=28 (i32.shl (local.get $i) (i32.const 2))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (i32.add (i32.add (i32.add (i32.add (i32.add (i32.add (i32.add (local.get $i) (i32.mul (local.get $x0) (i32.const 3))) (i32.mul (local.get $x1) (i32.const 4))) (i32.mul (local.get $x2) (i32.const 5))) (i32.mul (local.get $x3) (i32.const 6))) (i32.mul (local.get $x4) (i32.const 7))) (i32.mul (local.get $x5) (i32.const 8))) (i32.mul (local.get $x6) (i32.const 9))) (i32.mul (local.get $x7) (i32.const 10)))))

;; The ordering after a loop was vectorised, made from the one before it
;; (ir.c ir_order_spliced) where the loop is left for one block alone,
;; forward, and from its latch if not from there only, and anew where not:
;;
;; row: loops one after the other, each behind the blocks made for the one
;; before.  nested: two loops in another, whose depth and whose header the new
;; blocks are given.  ends: either of two tests ends the loop, whose header and
;; latch are two blocks.  stops: nothing past the loop returns, which the
;; layout goes by.  round: the loop's way out goes back to the header of the
;; loop around it, so the order is made anew.  arm: the way out leads to a
;; merge that others lead to as well.  middle: a second way out, from the
;; loop's middle, to a block of its own: anew again.  leaves: that way leads
;; where the latch's does; the loop after goes by the order made so.  kept: ifs
;; that become selects take blocks out of the loops, of one in a row of three
;; in another loop the way of an if, of the next both ways of one and an if in
;; it.  arms: of a loop with one such if and three that store, whose ways stay
;; blocks; the last one's come by number in the other order than its branch
;; has them.  refuses: two of its loops are no vectors, as shows when their
;; bodies have been made, of the one a value and of the other the test of a
;; store; what was made is taken back, or the loops after them would be
;; ordered anew.  first: such a loop with an if, the first of its function,
;; which has its own shape back when the next is asked for who reads what it
;; makes (opt.c v_loop, test/mutants/readers.py).  threes: the second loop, of
;; three words in each of twenty rounds, becomes vectors once it has been
;; unrolled in its place: the block past it reads another value then for the
;; counter's last.  More loops are $fill's copies.
;; WARMC_VERIFY_GATES=1 compares every such ordering with a whole one
;; (test/run_same.py, test/mutants/vec_order.py).  Answers from
;; test/wateval.py.
;;
;; stats -O2: vectorised=33 spliced_orders=31
;; stats -O3: vectorised=33 spliced_orders=31
;;
;; run: row 1 => i32:171188
;; run: row 4 => i32:450937
;; run: row 37 => i32:52126932
;; run: threes 1 => i32:1769111397
;; run: threes 4 => i32:-47152132
;; run: threes 5 => i32:-1934668605
;; run: threes 20 => i32:1609946899
;; run: nested 40 3 => i32:1160
;; run: nested 5 2 => i32:75
;; run: nested 41 1 => trap: out of bounds array access
;; run: nested 0 2 => i32:0
;; run: ends 40 33 => i32:66
;; run: ends 9 40 => i32:14
;; run: ends 41 50 => trap: out of bounds array access
;; run: stops 0 => i32:396798
;; run: stops 33 => trap: unreachable
;; run: round 33 3 => i32:64231128
;; run: round 2 2 => i32:115598
;; run: round 9 0 => i32:0
;; run: arm 35 4 => i32:24123825
;; run: arm 35 2 => i32:924678
;; run: arm 35 1 => i32:1
;; run: arm 3 5 => i32:131458
;; run: middle 40 17 => i32:-6156086
;; run: middle 17 40 => i32:6156093
;; run: middle 33 33 => i32:22714245
;; run: middle 2 1 => i32:-18350
;; run: leaves 40 17 => i32:5505938
;; run: leaves 17 40 => i32:5505938
;; run: leaves 33 33 => i32:22833594
;; run: leaves 2 1 => i32:10
;; run: leaves 5 0 => i32:0
;; run: leaves 40 64 => i32:31714244
;; run: kept 40 1 => i32:29715222
;; run: kept 40 3 => i32:80038412
;; run: kept 3 2 => i32:-707996
;; run: kept 17 1 => i32:2644
;; run: kept 1 1 => i32:-289571
;; run: arms 40 500000 => i32:1079309
;; run: arms 17 0 => i32:758922
;; run: arms 1 -1 => i32:-4
;; run: arms 64 900000 => i32:2020369
;; run: refuses 40 5 => i32:2107572172
;; run: refuses 17 0 => i32:20812566
;; run: refuses 1 3 => i32:9179
;; run: refuses 64 100000 => i32:-897704502
;; run: first 10 => i32:640801347
;; run: first 1 => i32:-21
;; run: first 33 => i32:640800864
(module
  (type $A (array (mut i32)))
  (memory 1)

  (func $fill (param $n i32) (local $i i32)
    (block $out
      (loop $l
        (br_if $out (i32.ge_u (local.get $i) (local.get $n)))
        (i32.store (i32.shl (local.get $i) (i32.const 2))
          (i32.xor (i32.mul (local.get $i) (i32.const 40503)) (i32.const 9176)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l))))

  (func (export "row") (param $n i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 64))
    (loop $a
      (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $b
      (local.set $s (i32.xor (local.get $s) (i32.load offset=8 (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $b (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $c
      (i32.store offset=512 (i32.shl (local.get $i) (i32.const 2))
        (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $c (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.add (local.get $s) (i32.load offset=508 (i32.shl (local.get $n) (i32.const 2)))))

  (func (export "threes") (param $n i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 64))
    (loop $a
      (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $b
      (i32.store offset=512 (i32.mul (local.get $i) (i32.const 12))
        (i32.add (local.get $s) (i32.load (i32.mul (local.get $i) (i32.const 12)))))
      (i32.store offset=516 (i32.mul (local.get $i) (i32.const 12))
        (i32.add (local.get $s) (i32.load offset=4 (i32.mul (local.get $i) (i32.const 12)))))
      (i32.store offset=520 (i32.mul (local.get $i) (i32.const 12))
        (i32.add (local.get $s) (i32.load offset=8 (i32.mul (local.get $i) (i32.const 12)))))
      (br_if $b (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 20))))
    (local.set $s (i32.add (local.get $s) (local.get $i)))
    (local.set $i (i32.const 0))
    (loop $c
      (local.set $s (i32.add (i32.rotl (local.get $s) (i32.const 5)) (i32.load offset=512 (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $c (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 80))))
    (local.get $s))

  (func (export "nested") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $a (ref null $A))
    (local.set $a (array.new $A (i32.const 5) (i32.const 40)))
    (loop $o
      (local.set $i (i32.const 0))
      (block $x
        (loop $l
          (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
          (array.set $A (local.get $a) (local.get $i)
            (i32.add (array.get $A (local.get $a) (local.get $i)) (local.get $k)))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br $l)))
      (local.set $i (i32.const 0))
      (block $y
        (loop $l
          (br_if $y (i32.ge_s (local.get $i) (local.get $n)))
          (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br $l)))
      (br_if $o (i32.gt_s (local.tee $k (i32.sub (local.get $k) (i32.const 1))) (i32.const 0))))
    (local.get $s))

  (func (export "ends") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $a (ref null $A))
    (local.set $a (array.new $A (i32.const 5) (i32.const 40)))
    (block $x
      (loop $l
        (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
        (br_if $x (i32.ge_s (local.get $i) (local.get $k)))
        (array.set $A (local.get $a) (local.get $i) (local.get $k))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.add (local.get $i) (array.get $A (local.get $a) (i32.const 17))))

  (func (export "stops") (param $n i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 64))
    (if (i32.eqz (local.get $n)) (then (return (i32.load (i32.const 40)))))
    (loop $a
      (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.store offset=2048 (i32.const 0) (local.get $s))
    (unreachable))

  (func (export "round") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 64))
    (block $x
      (loop $o
        (br_if $x (i32.eqz (local.get $k)))
        (local.set $k (i32.sub (local.get $k) (i32.const 1)))
        (local.set $i (i32.const 0))
        (loop $a
          (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
          (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
        (br $o)))
    (local.get $s))

  (func (export "arm") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32)
    (call $fill (i32.const 64))
    (if (i32.gt_s (local.get $k) (i32.const 3))
      (then
        (loop $a
          (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
          (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
      (else
        (if (i32.gt_s (local.get $k) (i32.const 1))
          (then
            (loop $a
              (local.set $s (i32.xor (local.get $s) (i32.load offset=4 (i32.shl (local.get $i) (i32.const 2)))))
              (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))))))
    (i32.add (local.get $s) (local.get $k)))

  (func (export "middle") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 64))
    (block $side
      (block $done
        (loop $l
          (br_if $side (i32.ge_u (local.get $i) (local.get $k)))
          (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
          (local.set $s (i32.add (local.get $s) (local.get $x)))
          (i32.store offset=512 (i32.shl (local.get $i) (i32.const 2)) (i32.xor (local.get $x) (i32.const 5)))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br_if $l (i32.ne (local.get $i) (local.get $n)))))
      (return (i32.add (local.get $s) (i32.load offset=508 (i32.shl (local.get $i) (i32.const 2))))))
    (i32.sub (i32.const 7) (i32.add (local.get $s) (i32.load offset=508 (i32.shl (local.get $i) (i32.const 2))))))

  (func (export "kept") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $t i32) (local $x i32)
    (call $fill (i32.const 64))
    (local.set $s (i32.const -99999))
    (loop $o
      (local.set $i (i32.const 0))
      (loop $a
        (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
        (if (i32.gt_s (local.get $x) (local.get $s)) (then (local.set $s (local.get $x))))
        (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (local.set $s (i32.sub (local.get $s) (i32.const 70000)))
      (local.set $i (i32.const 0))
      (loop $b
        (local.set $x (i32.load offset=8 (i32.shl (local.get $i) (i32.const 2))))
        (if (i32.gt_s (local.get $x) (i32.const 900000))
          (then (local.set $t (i32.add (local.get $t) (local.get $x))))
          (else (if (i32.lt_s (local.get $x) (i32.const 300000))
            (then (local.set $t (i32.sub (local.get $t) (local.get $x)))))))
        (br_if $b (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (local.set $i (i32.const 0))
      (loop $c
        (local.set $t (i32.xor (local.get $t) (i32.load offset=4 (i32.shl (local.get $i) (i32.const 2)))))
        (br_if $c (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (br_if $o (i32.gt_s (local.tee $k (i32.sub (local.get $k) (i32.const 1))) (i32.const 0))))
    (i32.add (i32.mul (local.get $s) (i32.const 3)) (local.get $t)))

  (func (export "leaves") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 64))
    (block $out
      (loop $l
        (br_if $out (i32.ge_u (local.get $i) (local.get $k)))
        (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
        (local.set $s (i32.add (local.get $s) (local.get $x)))
        (i32.store offset=512 (i32.shl (local.get $i) (i32.const 2)) (i32.xor (local.get $x) (i32.const 9)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br_if $l (i32.ne (local.get $i) (local.get $n)))))
    (local.set $x (i32.const 0))
    (loop $m
      (local.set $s (i32.xor (local.get $s) (i32.load offset=512 (i32.shl (local.get $x) (i32.const 2)))))
      (br_if $m (i32.lt_u (local.tee $x (i32.add (local.get $x) (i32.const 1))) (local.get $n))))
    (i32.add (local.get $s) (local.get $i)))

  (func (export "arms") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 64))
    (loop $l
      (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
      (if (i32.gt_s (local.get $x) (local.get $s)) (then (local.set $s (local.get $x))))
      (block $on
        (block $else
          (br_if $else (i32.gt_s (local.get $x) (local.get $k)))
          (i32.store offset=768 (i32.shl (local.get $i) (i32.const 2)) (i32.xor (local.get $x) (i32.const 5)))
          (br $on))
        (i32.store offset=512 (i32.shl (local.get $i) (i32.const 2)) (i32.add (local.get $x) (i32.const 3))))
      (if (i32.and (local.get $x) (i32.const 64))
        (then (i32.store offset=1024 (i32.shl (local.get $i) (i32.const 2)) (local.get $k)))
        (else (i32.store offset=1280 (i32.shl (local.get $i) (i32.const 2)) (local.get $x))))
      (block $end
        (block $not
          (block $so
            (br_if $so (i32.and (local.get $x) (i32.const 128)))
            (br $not))
          (i32.store offset=1536 (i32.shl (local.get $i) (i32.const 2)) (local.get $x))
          (br $end))
        (i32.store offset=1792 (i32.shl (local.get $i) (i32.const 2)) (local.get $k)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $m
      (local.set $s (i32.xor (local.get $s) (i32.load offset=512 (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $m (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 256))))
    (local.get $s))

  (func (export "refuses") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (call $fill (i32.const 64))
    (loop $a
      (i32.store offset=512 (i32.shl (local.get $i) (i32.const 2))
        (i32.shl (i32.load (i32.shl (local.get $i) (i32.const 2))) (local.get $i)))
      (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $b
      (local.set $s (i32.add (local.get $s) (i32.load offset=512 (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $b (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $c
      (if (i32.gt_s (i32.shl (i32.load (i32.shl (local.get $i) (i32.const 2))) (local.get $i)) (local.get $k))
        (then (i32.store offset=512 (i32.shl (local.get $i) (i32.const 2)) (local.get $k))))
      (br_if $c (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $d
      (local.set $s (i32.xor (local.get $s) (i32.load offset=512 (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $d (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s))

  (func (export "first") (param $n i32) (result i32) (local $i i32) (local $s i32) (local $x i32)
    (i32.store (i32.const 4) (i32.const 1000003))
    (i32.store (i32.const 12) (i32.const -77))
    (i32.store (i32.const 36) (i32.const 1234567))
    (loop $a
      (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
      (if (i32.gt_s (local.get $x) (i32.const 5))
        (then (local.set $s (i32.add (local.get $s) (i32.mul (local.get $x) (i32.const 3)))))
        (else (local.set $s (i32.sub (local.get $s) (i32.xor (local.get $x) (i32.const 21))))))
      (i32.store offset=512 (i32.shl (local.get $i) (i32.const 2)) (i32.shl (local.get $x) (local.get $i)))
      (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $b
      (local.set $s (i32.add (local.get $s) (i32.load offset=512 (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $b (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s))
)

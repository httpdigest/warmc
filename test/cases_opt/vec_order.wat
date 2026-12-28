;; The ordering after a loop was vectorised, made from the one before it
;; (ir.c ir_order_spliced) where one edge leaves the loop, forward and from
;; its latch, and anew where not:
;;
;; row: loops one after the other, each behind the blocks made for the one
;; before.  nested: two loops in another, whose depth and whose header the
;; new blocks are given.  ends: either of two tests ends the loop, whose
;; header and latch are two blocks.  stops: nothing past the loop returns,
;; which the layout goes by.  round: the loop's way out goes back to the
;; header of the loop around it, so the order is made anew.  arm: the way
;; out leads to a merge that others lead to as well.  middle: a second way
;; out, from the loop's middle: anew again.  refuses: two of its loops are no
;; vectors, as shows when their bodies have been made, of the one a value and
;; of the other the test of a store; what was made is taken back, or the
;; loops after them would be ordered anew.  Six more loops are $fill's
;; copies.  WARMC_VERIFY_GATES=1 compares every such ordering with a whole
;; one (test/run_same.py, test/mutants/vec_order.py).  Answers from
;; test/wateval.py.
;;
;; stats -O2: vectorised=19 spliced_orders=17
;; stats -O3: vectorised=19 spliced_orders=17
;;
;; run: row 1 => i32:171188
;; run: row 4 => i32:450937
;; run: row 37 => i32:52126932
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
;; run: refuses 40 5 => i32:2107572172
;; run: refuses 17 0 => i32:20812566
;; run: refuses 1 3 => i32:9179
;; run: refuses 64 100000 => i32:-897704502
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

)

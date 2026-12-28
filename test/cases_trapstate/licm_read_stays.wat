;; A read with its check on it stays behind what the loop does before it where
;; nothing ahead of the loop says that the check holds (LICM, opt.c
;; gc_checks_hold_at): of no array, or none so long, what the first round
;; wrote is there after the trap.  Ahead of len nothing is read; of arm on one
;; of two ways only; of other another array; of elem another element.
;; run: len:0,3 r => trap 1
;; run: len:1,3 r => 3 3
;; run: arm:0,0,3 r => trap 1
;; run: arm:1,1,3 r => 6 3
;; run: arm:0,1,3 r => 3 3
;; run: other:0,3 r => trap 1
;; run: other:1,3 r => 6 3
;; run: elem:9,3 r => trap 1
;; run: elem:1,3 r => 9 3
(module
  (type $a (array (mut i32)))
  (global $g (mut i32) (i32.const 0))
  (func $some (param $yes i32) (param $n i32) (result (ref null $a))
    (if (result (ref null $a)) (local.get $yes)
      (then (array.new $a (local.get $n) (local.get $n))) (else (ref.null $a))))
  (func $len (param $a (ref null $a)) (result i32) (local $i i32)
    (loop $l
      (global.set $g (i32.add (global.get $g) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (array.len (local.get $a)))))
    (local.get $i))
  (func (export "len") (param $yes i32) (param $n i32) (result i32)
    (call $len (call $some (local.get $yes) (local.get $n))))
  (func $arm (param $k i32) (param $a (ref null $a)) (result i32) (local $i i32) (local $s i32)
    (if (local.get $k) (then (local.set $s (array.len (local.get $a)))))
    (loop $l
      (global.set $g (i32.add (global.get $g) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (array.len (local.get $a)))))
    (i32.add (local.get $s) (local.get $i)))
  (func (export "arm") (param $k i32) (param $yes i32) (param $n i32) (result i32)
    (call $arm (local.get $k) (call $some (local.get $yes) (local.get $n))))
  (func $other (param $a (ref null $a)) (param $b (ref null $a)) (result i32) (local $i i32) (local $s i32)
    (local.set $s (array.len (local.get $b)))
    (loop $l
      (global.set $g (i32.add (global.get $g) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (array.len (local.get $a)))))
    (i32.add (local.get $s) (local.get $i)))
  (func (export "other") (param $yes i32) (param $n i32) (result i32)
    (call $other (call $some (local.get $yes) (local.get $n)) (call $some (i32.const 1) (local.get $n))))
  (func $elem (param $a (ref null $a)) (param $k i32) (result i32) (local $i i32) (local $s i32)
    (local.set $s (array.get $a (local.get $a) (i32.const 0)))
    (loop $l
      (global.set $g (i32.add (global.get $g) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (array.get $a (local.get $a) (local.get $k)))))
    (i32.add (local.get $s) (i32.mul (local.get $i) (i32.const 2))))
  (func (export "elem") (param $k i32) (param $n i32) (result i32)
    (call $elem (call $some (i32.const 1) (local.get $n)) (local.get $k)))
  (func (export "r") (result i32) (global.get $g)))

;; A global read at a loop's head and written in a loop inside.  opt.c
;; pass_memopt takes it for what the ways in are known to hold, and news of a
;; write in the innermost of N loops that exit at their tops goes one loop
;; outwards a sweep: eight loops are as many as its sweeps settle.  setN and
;; callN read it in the outermost loop, set12 in the third as well, and write
;; it in the innermost or call what does.  Nothing in onlyN writes it: its
;; value is known in every loop, however deep.  late9 writes it again after
;; the nest, and what it reads then is what it wrote, settled or not.
;; test/gen_global_nests.py makes the module and works out the answers.
;;
;; stats -O2: loads_fwd=6
;; run: set8 0 => i32:5
;; run: set8 1 => i32:22
;; run: set8 2 => i32:73
;; run: set9 0 => i32:5
;; run: set9 1 => i32:22
;; run: set9 2 => i32:73
;; run: set12 0 => i32:5
;; run: set12 1 => i32:208
;; run: set12 2 => i32:37466587
;; run: call9 0 => i32:5
;; run: call9 1 => i32:22
;; run: call9 2 => i32:73
;; run: only12 0 => i32:5
;; run: only12 1 => i32:200
;; run: only3 0 => i32:5
;; run: only3 3 => i32:1724892240
;; run: late9 0 => i32:37
;; run: late9 1 => i32:88
;; run: late9 2 => i32:241
(module
  (global $g (mut i32) (i32.const 0))
  (func $put (param $d i32)
    (if (i32.gt_s (local.get $d) (i32.const 100)) (then (call $put (i32.sub (local.get $d) (i32.const 1)))))
    (global.set $g (i32.const 7)))
  (func (export "set8") (param $n i32) (result i32) (local $a i32) (local $i1 i32) (local $i2 i32) (local $i3 i32) (local $i4 i32) (local $i5 i32) (local $i6 i32) (local $i7 i32) (local $i8 i32)
    (global.set $g (i32.const 5))
    (local.set $i1 (i32.const 0)) (block $x1 (loop $l1
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x1 (i32.ge_u (local.get $i1) (local.get $n))) (local.set $i1 (i32.add (local.get $i1) (i32.const 1)))
    (local.set $i2 (i32.const 0)) (block $x2 (loop $l2
      (br_if $x2 (i32.ge_u (local.get $i2) (local.get $n))) (local.set $i2 (i32.add (local.get $i2) (i32.const 1)))
    (local.set $i3 (i32.const 0)) (block $x3 (loop $l3
      (br_if $x3 (i32.ge_u (local.get $i3) (local.get $n))) (local.set $i3 (i32.add (local.get $i3) (i32.const 1)))
    (local.set $i4 (i32.const 0)) (block $x4 (loop $l4
      (br_if $x4 (i32.ge_u (local.get $i4) (local.get $n))) (local.set $i4 (i32.add (local.get $i4) (i32.const 1)))
    (local.set $i5 (i32.const 0)) (block $x5 (loop $l5
      (br_if $x5 (i32.ge_u (local.get $i5) (local.get $n))) (local.set $i5 (i32.add (local.get $i5) (i32.const 1)))
    (local.set $i6 (i32.const 0)) (block $x6 (loop $l6
      (br_if $x6 (i32.ge_u (local.get $i6) (local.get $n))) (local.set $i6 (i32.add (local.get $i6) (i32.const 1)))
    (local.set $i7 (i32.const 0)) (block $x7 (loop $l7
      (br_if $x7 (i32.ge_u (local.get $i7) (local.get $n))) (local.set $i7 (i32.add (local.get $i7) (i32.const 1)))
    (local.set $i8 (i32.const 0)) (block $x8 (loop $l8
      (br_if $x8 (i32.ge_u (local.get $i8) (local.get $n))) (local.set $i8 (i32.add (local.get $i8) (i32.const 1)))
      (global.set $g (i32.const 7))
    (br $l8))) (br $l7))) (br $l6))) (br $l5))) (br $l4))) (br $l3))) (br $l2))) (br $l1)))
    (local.get $a))
  (func (export "set9") (param $n i32) (result i32) (local $a i32) (local $i1 i32) (local $i2 i32) (local $i3 i32) (local $i4 i32) (local $i5 i32) (local $i6 i32) (local $i7 i32) (local $i8 i32) (local $i9 i32)
    (global.set $g (i32.const 5))
    (local.set $i1 (i32.const 0)) (block $x1 (loop $l1
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x1 (i32.ge_u (local.get $i1) (local.get $n))) (local.set $i1 (i32.add (local.get $i1) (i32.const 1)))
    (local.set $i2 (i32.const 0)) (block $x2 (loop $l2
      (br_if $x2 (i32.ge_u (local.get $i2) (local.get $n))) (local.set $i2 (i32.add (local.get $i2) (i32.const 1)))
    (local.set $i3 (i32.const 0)) (block $x3 (loop $l3
      (br_if $x3 (i32.ge_u (local.get $i3) (local.get $n))) (local.set $i3 (i32.add (local.get $i3) (i32.const 1)))
    (local.set $i4 (i32.const 0)) (block $x4 (loop $l4
      (br_if $x4 (i32.ge_u (local.get $i4) (local.get $n))) (local.set $i4 (i32.add (local.get $i4) (i32.const 1)))
    (local.set $i5 (i32.const 0)) (block $x5 (loop $l5
      (br_if $x5 (i32.ge_u (local.get $i5) (local.get $n))) (local.set $i5 (i32.add (local.get $i5) (i32.const 1)))
    (local.set $i6 (i32.const 0)) (block $x6 (loop $l6
      (br_if $x6 (i32.ge_u (local.get $i6) (local.get $n))) (local.set $i6 (i32.add (local.get $i6) (i32.const 1)))
    (local.set $i7 (i32.const 0)) (block $x7 (loop $l7
      (br_if $x7 (i32.ge_u (local.get $i7) (local.get $n))) (local.set $i7 (i32.add (local.get $i7) (i32.const 1)))
    (local.set $i8 (i32.const 0)) (block $x8 (loop $l8
      (br_if $x8 (i32.ge_u (local.get $i8) (local.get $n))) (local.set $i8 (i32.add (local.get $i8) (i32.const 1)))
    (local.set $i9 (i32.const 0)) (block $x9 (loop $l9
      (br_if $x9 (i32.ge_u (local.get $i9) (local.get $n))) (local.set $i9 (i32.add (local.get $i9) (i32.const 1)))
      (global.set $g (i32.const 7))
    (br $l9))) (br $l8))) (br $l7))) (br $l6))) (br $l5))) (br $l4))) (br $l3))) (br $l2))) (br $l1)))
    (local.get $a))
  (func (export "set12") (param $n i32) (result i32) (local $a i32) (local $i1 i32) (local $i2 i32) (local $i3 i32) (local $i4 i32) (local $i5 i32) (local $i6 i32) (local $i7 i32) (local $i8 i32) (local $i9 i32) (local $i10 i32) (local $i11 i32) (local $i12 i32)
    (global.set $g (i32.const 5))
    (local.set $i1 (i32.const 0)) (block $x1 (loop $l1
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x1 (i32.ge_u (local.get $i1) (local.get $n))) (local.set $i1 (i32.add (local.get $i1) (i32.const 1)))
    (local.set $i2 (i32.const 0)) (block $x2 (loop $l2
      (br_if $x2 (i32.ge_u (local.get $i2) (local.get $n))) (local.set $i2 (i32.add (local.get $i2) (i32.const 1)))
    (local.set $i3 (i32.const 0)) (block $x3 (loop $l3
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x3 (i32.ge_u (local.get $i3) (local.get $n))) (local.set $i3 (i32.add (local.get $i3) (i32.const 1)))
    (local.set $i4 (i32.const 0)) (block $x4 (loop $l4
      (br_if $x4 (i32.ge_u (local.get $i4) (local.get $n))) (local.set $i4 (i32.add (local.get $i4) (i32.const 1)))
    (local.set $i5 (i32.const 0)) (block $x5 (loop $l5
      (br_if $x5 (i32.ge_u (local.get $i5) (local.get $n))) (local.set $i5 (i32.add (local.get $i5) (i32.const 1)))
    (local.set $i6 (i32.const 0)) (block $x6 (loop $l6
      (br_if $x6 (i32.ge_u (local.get $i6) (local.get $n))) (local.set $i6 (i32.add (local.get $i6) (i32.const 1)))
    (local.set $i7 (i32.const 0)) (block $x7 (loop $l7
      (br_if $x7 (i32.ge_u (local.get $i7) (local.get $n))) (local.set $i7 (i32.add (local.get $i7) (i32.const 1)))
    (local.set $i8 (i32.const 0)) (block $x8 (loop $l8
      (br_if $x8 (i32.ge_u (local.get $i8) (local.get $n))) (local.set $i8 (i32.add (local.get $i8) (i32.const 1)))
    (local.set $i9 (i32.const 0)) (block $x9 (loop $l9
      (br_if $x9 (i32.ge_u (local.get $i9) (local.get $n))) (local.set $i9 (i32.add (local.get $i9) (i32.const 1)))
    (local.set $i10 (i32.const 0)) (block $x10 (loop $l10
      (br_if $x10 (i32.ge_u (local.get $i10) (local.get $n))) (local.set $i10 (i32.add (local.get $i10) (i32.const 1)))
    (local.set $i11 (i32.const 0)) (block $x11 (loop $l11
      (br_if $x11 (i32.ge_u (local.get $i11) (local.get $n))) (local.set $i11 (i32.add (local.get $i11) (i32.const 1)))
    (local.set $i12 (i32.const 0)) (block $x12 (loop $l12
      (br_if $x12 (i32.ge_u (local.get $i12) (local.get $n))) (local.set $i12 (i32.add (local.get $i12) (i32.const 1)))
      (global.set $g (i32.const 7))
    (br $l12))) (br $l11))) (br $l10))) (br $l9))) (br $l8))) (br $l7))) (br $l6))) (br $l5))) (br $l4))) (br $l3))) (br $l2))) (br $l1)))
    (local.get $a))
  (func (export "call9") (param $n i32) (result i32) (local $a i32) (local $i1 i32) (local $i2 i32) (local $i3 i32) (local $i4 i32) (local $i5 i32) (local $i6 i32) (local $i7 i32) (local $i8 i32) (local $i9 i32)
    (global.set $g (i32.const 5))
    (local.set $i1 (i32.const 0)) (block $x1 (loop $l1
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x1 (i32.ge_u (local.get $i1) (local.get $n))) (local.set $i1 (i32.add (local.get $i1) (i32.const 1)))
    (local.set $i2 (i32.const 0)) (block $x2 (loop $l2
      (br_if $x2 (i32.ge_u (local.get $i2) (local.get $n))) (local.set $i2 (i32.add (local.get $i2) (i32.const 1)))
    (local.set $i3 (i32.const 0)) (block $x3 (loop $l3
      (br_if $x3 (i32.ge_u (local.get $i3) (local.get $n))) (local.set $i3 (i32.add (local.get $i3) (i32.const 1)))
    (local.set $i4 (i32.const 0)) (block $x4 (loop $l4
      (br_if $x4 (i32.ge_u (local.get $i4) (local.get $n))) (local.set $i4 (i32.add (local.get $i4) (i32.const 1)))
    (local.set $i5 (i32.const 0)) (block $x5 (loop $l5
      (br_if $x5 (i32.ge_u (local.get $i5) (local.get $n))) (local.set $i5 (i32.add (local.get $i5) (i32.const 1)))
    (local.set $i6 (i32.const 0)) (block $x6 (loop $l6
      (br_if $x6 (i32.ge_u (local.get $i6) (local.get $n))) (local.set $i6 (i32.add (local.get $i6) (i32.const 1)))
    (local.set $i7 (i32.const 0)) (block $x7 (loop $l7
      (br_if $x7 (i32.ge_u (local.get $i7) (local.get $n))) (local.set $i7 (i32.add (local.get $i7) (i32.const 1)))
    (local.set $i8 (i32.const 0)) (block $x8 (loop $l8
      (br_if $x8 (i32.ge_u (local.get $i8) (local.get $n))) (local.set $i8 (i32.add (local.get $i8) (i32.const 1)))
    (local.set $i9 (i32.const 0)) (block $x9 (loop $l9
      (br_if $x9 (i32.ge_u (local.get $i9) (local.get $n))) (local.set $i9 (i32.add (local.get $i9) (i32.const 1)))
      (call $put (local.get $n))
    (br $l9))) (br $l8))) (br $l7))) (br $l6))) (br $l5))) (br $l4))) (br $l3))) (br $l2))) (br $l1)))
    (local.get $a))
  (func (export "only12") (param $n i32) (result i32) (local $a i32) (local $i1 i32) (local $i2 i32) (local $i3 i32) (local $i4 i32) (local $i5 i32) (local $i6 i32) (local $i7 i32) (local $i8 i32) (local $i9 i32) (local $i10 i32) (local $i11 i32) (local $i12 i32)
    (global.set $g (i32.const 5))
    (local.set $i1 (i32.const 0)) (block $x1 (loop $l1
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x1 (i32.ge_u (local.get $i1) (local.get $n))) (local.set $i1 (i32.add (local.get $i1) (i32.const 1)))
    (local.set $i2 (i32.const 0)) (block $x2 (loop $l2
      (br_if $x2 (i32.ge_u (local.get $i2) (local.get $n))) (local.set $i2 (i32.add (local.get $i2) (i32.const 1)))
    (local.set $i3 (i32.const 0)) (block $x3 (loop $l3
      (br_if $x3 (i32.ge_u (local.get $i3) (local.get $n))) (local.set $i3 (i32.add (local.get $i3) (i32.const 1)))
    (local.set $i4 (i32.const 0)) (block $x4 (loop $l4
      (br_if $x4 (i32.ge_u (local.get $i4) (local.get $n))) (local.set $i4 (i32.add (local.get $i4) (i32.const 1)))
    (local.set $i5 (i32.const 0)) (block $x5 (loop $l5
      (br_if $x5 (i32.ge_u (local.get $i5) (local.get $n))) (local.set $i5 (i32.add (local.get $i5) (i32.const 1)))
    (local.set $i6 (i32.const 0)) (block $x6 (loop $l6
      (br_if $x6 (i32.ge_u (local.get $i6) (local.get $n))) (local.set $i6 (i32.add (local.get $i6) (i32.const 1)))
    (local.set $i7 (i32.const 0)) (block $x7 (loop $l7
      (br_if $x7 (i32.ge_u (local.get $i7) (local.get $n))) (local.set $i7 (i32.add (local.get $i7) (i32.const 1)))
    (local.set $i8 (i32.const 0)) (block $x8 (loop $l8
      (br_if $x8 (i32.ge_u (local.get $i8) (local.get $n))) (local.set $i8 (i32.add (local.get $i8) (i32.const 1)))
    (local.set $i9 (i32.const 0)) (block $x9 (loop $l9
      (br_if $x9 (i32.ge_u (local.get $i9) (local.get $n))) (local.set $i9 (i32.add (local.get $i9) (i32.const 1)))
    (local.set $i10 (i32.const 0)) (block $x10 (loop $l10
      (br_if $x10 (i32.ge_u (local.get $i10) (local.get $n))) (local.set $i10 (i32.add (local.get $i10) (i32.const 1)))
    (local.set $i11 (i32.const 0)) (block $x11 (loop $l11
      (br_if $x11 (i32.ge_u (local.get $i11) (local.get $n))) (local.set $i11 (i32.add (local.get $i11) (i32.const 1)))
    (local.set $i12 (i32.const 0)) (block $x12 (loop $l12
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x12 (i32.ge_u (local.get $i12) (local.get $n))) (local.set $i12 (i32.add (local.get $i12) (i32.const 1)))
    (br $l12))) (br $l11))) (br $l10))) (br $l9))) (br $l8))) (br $l7))) (br $l6))) (br $l5))) (br $l4))) (br $l3))) (br $l2))) (br $l1)))
    (local.get $a))
  (func (export "only3") (param $n i32) (result i32) (local $a i32) (local $i1 i32) (local $i2 i32) (local $i3 i32)
    (global.set $g (i32.const 5))
    (local.set $i1 (i32.const 0)) (block $x1 (loop $l1
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x1 (i32.ge_u (local.get $i1) (local.get $n))) (local.set $i1 (i32.add (local.get $i1) (i32.const 1)))
    (local.set $i2 (i32.const 0)) (block $x2 (loop $l2
      (br_if $x2 (i32.ge_u (local.get $i2) (local.get $n))) (local.set $i2 (i32.add (local.get $i2) (i32.const 1)))
    (local.set $i3 (i32.const 0)) (block $x3 (loop $l3
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x3 (i32.ge_u (local.get $i3) (local.get $n))) (local.set $i3 (i32.add (local.get $i3) (i32.const 1)))
    (br $l3))) (br $l2))) (br $l1)))
    (local.get $a))
  (func (export "late9") (param $n i32) (result i32) (local $a i32) (local $i1 i32) (local $i2 i32) (local $i3 i32) (local $i4 i32) (local $i5 i32) (local $i6 i32) (local $i7 i32) (local $i8 i32) (local $i9 i32)
    (global.set $g (i32.const 5))
    (local.set $i1 (i32.const 0)) (block $x1 (loop $l1
      (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (global.get $g)))
      (br_if $x1 (i32.ge_u (local.get $i1) (local.get $n))) (local.set $i1 (i32.add (local.get $i1) (i32.const 1)))
    (local.set $i2 (i32.const 0)) (block $x2 (loop $l2
      (br_if $x2 (i32.ge_u (local.get $i2) (local.get $n))) (local.set $i2 (i32.add (local.get $i2) (i32.const 1)))
    (local.set $i3 (i32.const 0)) (block $x3 (loop $l3
      (br_if $x3 (i32.ge_u (local.get $i3) (local.get $n))) (local.set $i3 (i32.add (local.get $i3) (i32.const 1)))
    (local.set $i4 (i32.const 0)) (block $x4 (loop $l4
      (br_if $x4 (i32.ge_u (local.get $i4) (local.get $n))) (local.set $i4 (i32.add (local.get $i4) (i32.const 1)))
    (local.set $i5 (i32.const 0)) (block $x5 (loop $l5
      (br_if $x5 (i32.ge_u (local.get $i5) (local.get $n))) (local.set $i5 (i32.add (local.get $i5) (i32.const 1)))
    (local.set $i6 (i32.const 0)) (block $x6 (loop $l6
      (br_if $x6 (i32.ge_u (local.get $i6) (local.get $n))) (local.set $i6 (i32.add (local.get $i6) (i32.const 1)))
    (local.set $i7 (i32.const 0)) (block $x7 (loop $l7
      (br_if $x7 (i32.ge_u (local.get $i7) (local.get $n))) (local.set $i7 (i32.add (local.get $i7) (i32.const 1)))
    (local.set $i8 (i32.const 0)) (block $x8 (loop $l8
      (br_if $x8 (i32.ge_u (local.get $i8) (local.get $n))) (local.set $i8 (i32.add (local.get $i8) (i32.const 1)))
    (local.set $i9 (i32.const 0)) (block $x9 (loop $l9
      (br_if $x9 (i32.ge_u (local.get $i9) (local.get $n))) (local.set $i9 (i32.add (local.get $i9) (i32.const 1)))
      (global.set $g (i32.const 7))
    (br $l9))) (br $l8))) (br $l7))) (br $l6))) (br $l5))) (br $l4))) (br $l3))) (br $l2))) (br $l1)))
    (global.set $g (i32.const 11))
    (local.set $a (i32.add (i32.mul (local.get $a) (i32.const 3)) (i32.add (global.get $g) (global.get $g))))
    (local.get $a))
)

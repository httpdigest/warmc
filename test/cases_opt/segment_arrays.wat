;; Arrays made and filled from segments (rt/rt.c data_slice, elem_slice): a
;; slice the segment has not is out of the segment's bounds however long it is
;; -- also one that no heap has room for, or whose bytes are no number of 32
;; bits -- and an array that ends too soon says so before the segment does.  A
;; dropped segment has nothing, which is as much as an empty slice wants.
;; Answers are the sums of the slices, each element times its place counted from
;; 1, by test/gen_segment_arrays.py, which writes this file: a change goes there.
;;
;; run: new_b 0 17 => i32:1785
;; run: new_b 3 9 => i32:420
;; run: new_b 17 0 => i32:0
;; run: new_b 18 0 => trap: out of bounds memory access
;; run: new_b 16 2 => trap: out of bounds memory access
;; run: new_b 0 18 => trap: out of bounds memory access
;; run: new_b 0xffffffff 1 => trap: out of bounds memory access
;; run: new_b 0xffffffff 2 => trap: out of bounds memory access
;; run: new_b 0 0x80000000 => trap: out of bounds memory access
;; run: new_b 0x80000000 0x80000000 => trap: out of bounds memory access
;; run: new_b 0 0x7fffffff => trap: out of bounds memory access
;; run: new_b 0x80000000 0x7fffffff => trap: out of bounds memory access
;; run: new_b 0 0xffffffff => trap: out of bounds memory access
;; run: new_b 0x80000000 0xffffffff => trap: out of bounds memory access
;; run: new_w 0 4 => i32:2020500570
;; run: new_w 1 4 => i32:-2106036636
;; run: new_w 2 4 => trap: out of bounds memory access
;; run: new_w 17 0 => i32:0
;; run: new_w 0 0x40000001 => trap: out of bounds memory access
;; run: new_w 0xfffffffc 1 => trap: out of bounds memory access
;; run: new_w 0xfffffffc 2 => trap: out of bounds memory access
;; run: new_w 0 0x80000000 => trap: out of bounds memory access
;; run: new_w 0x80000000 0x80000000 => trap: out of bounds memory access
;; run: new_w 0 0x7fffffff => trap: out of bounds memory access
;; run: new_w 0x80000000 0x7fffffff => trap: out of bounds memory access
;; run: new_w 0 0xffffffff => trap: out of bounds memory access
;; run: new_w 0x80000000 0xffffffff => trap: out of bounds memory access
;; run: new_v 0 1 => i32:67305985
;; run: new_v 1 1 => i32:84148994
;; run: new_v 2 1 => trap: out of bounds memory access
;; run: new_v 0 2 => trap: out of bounds memory access
;; run: new_v 0 0x10000001 => trap: out of bounds memory access
;; run: new_v 0xfffffff0 2 => trap: out of bounds memory access
;; run: new_v 0 0x80000000 => trap: out of bounds memory access
;; run: new_v 0x80000000 0x80000000 => trap: out of bounds memory access
;; run: new_v 0 0x7fffffff => trap: out of bounds memory access
;; run: new_v 0x80000000 0x7fffffff => trap: out of bounds memory access
;; run: new_v 0 0xffffffff => trap: out of bounds memory access
;; run: new_v 0x80000000 0xffffffff => trap: out of bounds memory access
;; run: new_r 0 5 => i32:770
;; run: new_r 1 3 => i32:147
;; run: new_r 5 0 => i32:0
;; run: new_r 6 0 => trap: out of bounds table access
;; run: new_r 4 2 => trap: out of bounds table access
;; run: new_r 0 6 => trap: out of bounds table access
;; run: new_r 0xffffffff 1 => trap: out of bounds table access
;; run: new_r 0xffffffff 2 => trap: out of bounds table access
;; run: new_r 0 0x80000000 => trap: out of bounds table access
;; run: new_r 0x80000000 0x80000000 => trap: out of bounds table access
;; run: new_r 0 0x7fffffff => trap: out of bounds table access
;; run: new_r 0x80000000 0x7fffffff => trap: out of bounds table access
;; run: new_r 0 0xffffffff => trap: out of bounds table access
;; run: new_r 0x80000000 0xffffffff => trap: out of bounds table access
;; run: last_b 0 5 => i32:1354
;; run: last_b 2 3 => i32:565
;; run: last_b 4 1 => i32:81
;; run: last_b 1 5 => trap: out of bounds memory access
;; run: last_r 0 4 => i32:549
;; run: last_r 1 3 => i32:354
;; run: last_r 3 1 => i32:41
;; run: last_r 2 3 => trap: out of bounds table access
;; run: dropped_b 0 0 => i32:0
;; run: dropped_b 0 1 => trap: out of bounds memory access
;; run: dropped_b 1 0 => trap: out of bounds memory access
;; run: dropped_b 0 0x80000000 => trap: out of bounds memory access
;; run: dropped_r 0 0 => i32:0
;; run: dropped_r 0 1 => trap: out of bounds table access
;; run: dropped_r 1 0 => trap: out of bounds table access
;; run: dropped_r 0 0x80000000 => trap: out of bounds table access
;; run: init_w 0 0 4 => i32:2020500669
;; run: init_w 2 1 3 => i32:1952996513
;; run: init_w 6 0 0 => i32:189
;; run: init_w 7 0 0 => trap: out of bounds array access
;; run: init_w 5 0 2 => trap: out of bounds array access
;; run: init_w 6 18 0 => trap: out of bounds memory access
;; run: init_w 7 18 0 => trap: out of bounds array access
;; run: init_w 3 6 3 => trap: out of bounds memory access
;; run: init_w 0 0 5 => trap: out of bounds memory access
;; run: init_w 0 0 0x80000000 => trap: out of bounds array access
;; run: init_w 0xffffffff 0 2 => trap: out of bounds array access
;; run: init_w 0 0xfffffffc 2 => trap: out of bounds memory access
;; run: init_r 0 0 4 => i32:2470
;; run: init_r 2 1 3 => i32:2183
;; run: init_r 6 0 0 => i32:4200
;; run: init_r 7 0 0 => trap: out of bounds array access
;; run: init_r 5 0 2 => trap: out of bounds array access
;; run: init_r 6 18 0 => trap: out of bounds table access
;; run: init_r 7 18 0 => trap: out of bounds array access
;; run: init_r 3 6 3 => trap: out of bounds table access
;; run: init_r 0 0 5 => i32:1970
;; run: init_r 0 0 0x80000000 => trap: out of bounds array access
;; run: init_r 0xffffffff 0 2 => trap: out of bounds array access
;; run: init_r 0 0xfffffffc 2 => trap: out of bounds table access
(module
  (type $b (array (mut i8)))
  (type $w (array (mut i32)))
  (type $v (array (mut v128)))
  (type $box (struct (field i32)))
  (type $r (array (mut (ref null $box))))
  (data $d "\01\02\03\04\05\06\07\08\09\0a\0b\0c\0d\0e\0f\10\11")
  (data $d2 "\01\02\03\04\05\06\07\08\09\0a\0b\0c\0d\0e\0f\10\11")
  (elem $e (ref null $box) (item (struct.new $box (i32.const 5))) (item (ref.null $box)) (item (struct.new $box (i32.const 7))) (item (struct.new $box (i32.const 11))) (item (ref.null $box)))
  (elem $e2 (ref null $box) (item (struct.new $box (i32.const 5))) (item (ref.null $box)) (item (struct.new $box (i32.const 7))) (item (struct.new $box (i32.const 11))) (item (ref.null $box)))
  (data $d3 "\33\07\f0\29\51")
  (elem $e3 (ref null $box) (item (struct.new $box (i32.const 23))) (item (struct.new $box (i32.const 31))) (item (ref.null $box)) (item (struct.new $box (i32.const 41))))
  (func $val (param (ref null $box)) (result i32)
    (if (result i32) (ref.is_null (local.get 0))
      (then (i32.const 100)) (else (struct.get $box 0 (local.get 0)))))
  (func $sum_b (param $a (ref $b)) (result i32) (local $i i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (i32.mul (i32.add (local.get $i) (i32.const 1)) (array.get_u $b (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func $sum_w (param $a (ref $w)) (result i32) (local $i i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (i32.mul (i32.add (local.get $i) (i32.const 1)) (array.get $w (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func $sum_v (param $a (ref $v)) (result i32) (local $i i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (i32.mul (i32.add (local.get $i) (i32.const 1)) (i32x4.extract_lane 0 (array.get $v (local.get $a) (local.get $i))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func $sum_r (param $a (ref $r)) (result i32) (local $i i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (i32.mul (i32.add (local.get $i) (i32.const 1)) (call $val (array.get $r (local.get $a) (local.get $i))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "new_b") (param i32 i32) (result i32)
    (call $sum_b (array.new_data $b $d (local.get 0) (local.get 1))))
  (func (export "new_w") (param i32 i32) (result i32)
    (call $sum_w (array.new_data $w $d (local.get 0) (local.get 1))))
  (func (export "new_v") (param i32 i32) (result i32)
    (call $sum_v (array.new_data $v $d (local.get 0) (local.get 1))))
  (func (export "new_r") (param i32 i32) (result i32)
    (call $sum_r (array.new_elem $r $e (local.get 0) (local.get 1))))
  (func (export "last_b") (param i32 i32) (result i32)
    (call $sum_b (array.new_data $b $d3 (local.get 0) (local.get 1))))
  (func (export "last_r") (param i32 i32) (result i32)
    (call $sum_r (array.new_elem $r $e3 (local.get 0) (local.get 1))))
  (func (export "dropped_b") (param i32 i32) (result i32)
    (data.drop $d2)
    (call $sum_b (array.new_data $b $d2 (local.get 0) (local.get 1))))
  (func (export "dropped_r") (param i32 i32) (result i32)
    (elem.drop $e2)
    (call $sum_r (array.new_elem $r $e2 (local.get 0) (local.get 1))))
  (func (export "init_w") (param i32 i32 i32) (result i32) (local $a (ref $w))
    (local.set $a (array.new $w (i32.const 9) (i32.const 6)))
    (array.init_data $w $d (local.get $a) (local.get 0) (local.get 1) (local.get 2))
    (call $sum_w (local.get $a)))
  (func (export "init_r") (param i32 i32 i32) (result i32) (local $a (ref $r))
    (local.set $a (array.new $r (struct.new $box (i32.const 200)) (i32.const 6)))
    (array.init_elem $r $e (local.get $a) (local.get 0) (local.get 1) (local.get 2))
    (call $sum_r (local.get $a))))

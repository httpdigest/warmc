;; Two values a loop keeps under one condition share its mask (opt.c: the
;; twins pass_vectorize leaves, a mask for each value, are found by the
;; pass_cse after it).  No loop here is unrolled, whose own clean-up would
;; find them too.
;;
;;   sum_count   if (a[i] >u k) { s += a[i]; c++ } of 64-bit words, whose
;;               compare x86-64 makes of four instructions
;;   sum_xor     if (a[i] >=u k) { s += b[i]; x ^= a[i] } of 32-bit ones
;;   two_masks   the same with a condition each: two masks
;;   truths      s ^= a[i] >u k; c ^= a[i] >u j: the one a truth is, made once
;;   zeros       if (a[i]) s += b[i]; if (b[i]) c ^= a[i]: one zero for both
;;
;; stats -O2: vectorised=5
;; shape: sum_count \scmhi\.2d\s=5
;; shape: sum_xor \scmh[is]\.4s\s=5
;; shape: two_masks \scmh[is]\.4s\s=10
;; shape: truths \sdup\.4s\s=4
;; shape: zeros \sdup\.4s\s=1
;; x64: sum_count \svpcmpgtq\s=3
;; x64: sum_xor \svpcmpeqd\s=3
;; x64: two_masks \svpcmpeqd\s=6
;;
;; run: sum_count 11 9223372036854775807 => i64:-4253460319402755307
;; run: sum_count 12 0 => i64:3691192513643928106
;; run: sum_count 1 5 => i64:6465651173486370561
;; run: sum_count 9 -9223372036854775808 => i64:4969911717452020500
;; run: sum_xor 23 -2147483648 => i32:800736402
;; run: sum_xor 20 1 => i32:-1249253837
;; run: sum_xor 3 0 => i32:1077356053
;; run: two_masks 15 -2147483648 5 => i32:270712220
;; run: two_masks 14 1 -2 => i32:-1450843708
;; run: truths 23 -2147483648 5 => i32:32
;; run: truths 20 1 -2 => i32:1
;; run: truths 3 0 2147483647 => i32:32
;; run: zeros 23 => i32:898229811
;; run: zeros 20 => i32:898229811
;; run: zeros 2 => i32:67372067
;;
(module
  (memory 1)
  (data (i32.const 0) "\00\01\02\03\04\05\06\87\11\22\33\44\55\66\77\08\ff\ff\ff\ff\ff\ff\ff\7f\00\00\00\00\00\00\00\80")
  (data (i32.const 32) "\01\00\00\00\00\00\00\80\ff\ff\ff\ff\ff\ff\ff\ff\00\00\00\00\00\00\00\00\88\77\66\55\44\33\22\11")
  (data (i32.const 64) "\f0\e1\d2\c3\b4\a5\96\87\78\69\5a\4b\3c\2d\1e\0f\00\00\00\80\ff\ff\ff\7f\01\00\00\80\fe\ff\ff\7f")
  (func $sum_count (export "sum_count") (param $n i32) (param $k i64) (result i64)
    (local $i i32) (local $x i64) (local $s i64) (local $c i64)
    (loop $l
      (local.set $x (i64.load (i32.shl (local.get $i) (i32.const 3))))
      (if (i64.gt_u (local.get $x) (local.get $k))
        (then (local.set $s (i64.add (local.get $s) (local.get $x)))
              (local.set $c (i64.add (local.get $c) (i64.const 1)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.mul (local.get $s) (i64.const 31)) (local.get $c)))
  (func $sum_xor (export "sum_xor") (param $n i32) (param $k i32) (result i32)
    (local $i i32) (local $x i32) (local $s i32) (local $c i32)
    (loop $l
      (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
      (if (i32.ge_u (local.get $x) (local.get $k))
        (then (local.set $s (i32.add (local.get $s) (i32.load offset=32 (i32.shl (local.get $i) (i32.const 2)))))
              (local.set $c (i32.xor (local.get $c) (local.get $x)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.add (i32.mul (local.get $s) (i32.const 31)) (local.get $c)))
  (func $two_masks (export "two_masks") (param $n i32) (param $k i32) (param $j i32) (result i32)
    (local $i i32) (local $x i32) (local $s i32) (local $c i32)
    (loop $l
      (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
      (if (i32.ge_u (local.get $x) (local.get $k))
        (then (local.set $s (i32.add (local.get $s) (i32.load offset=32 (i32.shl (local.get $i) (i32.const 2)))))))
      (if (i32.ge_u (local.get $x) (local.get $j))
        (then (local.set $c (i32.xor (local.get $c) (local.get $x)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.add (i32.mul (local.get $s) (i32.const 31)) (local.get $c)))
  (func $truths (export "truths") (param $n i32) (param $k i32) (param $j i32) (result i32)
    (local $i i32) (local $x i32) (local $s i32) (local $c i32)
    (loop $l
      (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
      (local.set $s (i32.xor (local.get $s) (i32.gt_u (local.get $x) (local.get $k))))
      (local.set $c (i32.xor (local.get $c) (i32.gt_u (local.get $x) (local.get $j))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.add (i32.mul (local.get $s) (i32.const 31)) (local.get $c)))
  (func $zeros (export "zeros") (param $n i32) (result i32)
    (local $i i32) (local $x i32) (local $y i32) (local $s i32) (local $c i32)
    (loop $l
      (local.set $x (i32.load (i32.shl (local.get $i) (i32.const 2))))
      (local.set $y (i32.load offset=32 (i32.shl (local.get $i) (i32.const 2))))
      (if (local.get $x) (then (local.set $s (i32.add (local.get $s) (local.get $y)))))
      (if (local.get $y) (then (local.set $c (i32.xor (local.get $c) (local.get $x)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.add (i32.mul (local.get $s) (i32.const 31)) (local.get $c)))
)

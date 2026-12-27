;; What the walks over the ways into a block find through many merges in a
;; row, from test/gen_merge_walks.py, which works out every answer.
;;
;; A loop whose counter steps up by one in some arms and stays in others is
;; copied behind a test of its bound (opt.c bv_mono), the copy's read left
;; without a check, for as many merges as the prover follows, 15:
;;   step4 step5 step15   so many ifs in a row
;;   step17               two more: neither copied nor proved
;;   round4 round15       in a loop of their own, which hands the counter on
;;                        to itself
;;   tables               three tables of eight ways
;;   down5                one of the five steps down: not copied
;; (the shapes count the one check left and the test of $fill's loop).
;; most5: five tables swap two bytes or not, and neither needs a check as an
;; index of an array of 256 (ir.c ir_value_max).
;; stats -O2: bce_versioned=6
;; shape: most5 b\.hs=0
;; shape: step5 b\.hs=2
;; shape: step15 b\.hs=2
;; shape: step17 b\.hs=2
;; shape: round15 b\.hs=2
;; shape: down5 b\.hs=2
;; run: step4 60 0 0 => i32:295254
;; run: step4 99 5 40 => i32:1455492
;; run: step4 100 17 88 => i32:556836
;; run: step4 7 3 7 => i32:0
;; run: step4 120 9 80 => trap: out of bounds array access
;; run: step4 50 11 -1 => trap: out of bounds array access
;; run: step5 60 0 0 => i32:249201
;; run: step5 99 5 40 => i32:1079800
;; run: step5 100 17 88 => i32:344397
;; run: step5 7 3 7 => i32:0
;; run: step5 120 9 80 => trap: out of bounds array access
;; run: step5 50 11 -1 => trap: out of bounds array access
;; run: step15 60 0 0 => i32:126526
;; run: step15 99 5 40 => i32:521204
;; run: step15 100 17 88 => i32:206043
;; run: step15 7 3 7 => i32:0
;; run: step15 120 9 80 => trap: out of bounds array access
;; run: step15 50 11 -1 => trap: out of bounds array access
;; run: step17 60 0 0 => i32:100565
;; run: step17 99 5 40 => i32:432375
;; run: step17 100 17 88 => i32:206043
;; run: step17 7 3 7 => i32:0
;; run: step17 120 9 80 => trap: out of bounds array access
;; run: step17 50 11 -1 => trap: out of bounds array access
;; run: round4 60 0 0 => i32:207680
;; run: round4 99 5 40 => i32:906594
;; run: round4 100 17 88 => i32:285781
;; run: round4 7 3 7 => i32:0
;; run: round4 120 9 80 => trap: out of bounds array access
;; run: round4 50 11 -1 => trap: out of bounds array access
;; run: round15 60 0 0 => i32:91862
;; run: round15 99 5 40 => i32:391239
;; run: round15 100 17 88 => i32:139658
;; run: round15 7 3 7 => i32:0
;; run: round15 120 9 80 => trap: out of bounds array access
;; run: round15 50 11 -1 => trap: out of bounds array access
;; run: tables 60 0 0 => i32:110838
;; run: tables 99 5 40 => i32:516237
;; run: tables 100 17 88 => i32:211304
;; run: tables 7 3 7 => i32:0
;; run: tables 120 9 80 => trap: out of bounds array access
;; run: tables 50 11 -1 => trap: out of bounds array access
;; run: down5 60 0 0 => i32:218145
;; run: down5 99 5 40 => i32:1287460
;; run: down5 100 17 88 => i32:634423
;; run: down5 7 3 7 => i32:0
;; run: down5 120 9 80 => trap: out of bounds array access
;; run: down5 50 11 -1 => trap: out of bounds array access
;; run: most5 0 0 => i32:50697
;; run: most5 3 1 => i32:19209
;; run: most5 3 78 => i32:27401
;; run: most5 9 341 => i32:48393
;; run: most5 12 475 => i32:31753
;; run: most5 20 682 => i32:22025
(module
  (memory 1)
  (data (i32.const 0) "\c6\7e\81\6b\4b\fb\e2\fb\54\f6\bd\df\7c\1c\e1\87\01\bf\31\de\56\72\0f\47\67\66\87\59\aa\88\3c\59")
  (type $A (array (mut i32)))
  (global $len (mut i32) (i32.const 100))
  ;; $len long, element q q * q
  (func $fill (result (ref $A)) (local $a (ref $A)) (local $q i32)
    (local.set $a (array.new_default $A (global.get $len)))
    (block $d (loop $l
      (br_if $d (i32.ge_u (local.get $q) (array.len (local.get $a))))
      (array.set $A (local.get $a) (local.get $q) (i32.mul (local.get $q) (local.get $q)))
      (local.set $q (i32.add (local.get $q) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $step4 (export "step4") (param $n i32) (param $p i32) (param $i i32) (result i32)
    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))
    (local.set $a (call $fill))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))
      (local.set $t (i32.add (local.get $t) (i32.const 1)))
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
      (local.set $j (local.get $i))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 0)) (i32.const 31))) (i32.const 15)) (i32.const 0))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31))) (i32.const 15)) (i32.const 7))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 2)) (i32.const 31))) (i32.const 15)) (i32.const 14))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 3)) (i32.const 31))) (i32.const 15)) (i32.const 5))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (local.set $i (local.get $j))
      (br $l)))
    (local.get $s))
  (func $step5 (export "step5") (param $n i32) (param $p i32) (param $i i32) (result i32)
    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))
    (local.set $a (call $fill))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))
      (local.set $t (i32.add (local.get $t) (i32.const 1)))
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
      (local.set $j (local.get $i))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 0)) (i32.const 31))) (i32.const 15)) (i32.const 0))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31))) (i32.const 15)) (i32.const 7))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 2)) (i32.const 31))) (i32.const 15)) (i32.const 14))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 3)) (i32.const 31))) (i32.const 15)) (i32.const 5))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 4)) (i32.const 31))) (i32.const 15)) (i32.const 12))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (local.set $i (local.get $j))
      (br $l)))
    (local.get $s))
  (func $step15 (export "step15") (param $n i32) (param $p i32) (param $i i32) (result i32)
    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))
    (local.set $a (call $fill))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))
      (local.set $t (i32.add (local.get $t) (i32.const 1)))
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
      (local.set $j (local.get $i))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 0)) (i32.const 31))) (i32.const 15)) (i32.const 0))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31))) (i32.const 15)) (i32.const 7))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 2)) (i32.const 31))) (i32.const 15)) (i32.const 14))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 3)) (i32.const 31))) (i32.const 15)) (i32.const 5))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 4)) (i32.const 31))) (i32.const 15)) (i32.const 12))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 5)) (i32.const 31))) (i32.const 15)) (i32.const 3))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 6)) (i32.const 31))) (i32.const 15)) (i32.const 10))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 7)) (i32.const 31))) (i32.const 15)) (i32.const 1))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 8)) (i32.const 31))) (i32.const 15)) (i32.const 8))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 9)) (i32.const 31))) (i32.const 15)) (i32.const 15))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 10)) (i32.const 31))) (i32.const 15)) (i32.const 6))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 11)) (i32.const 31))) (i32.const 15)) (i32.const 13))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 12)) (i32.const 31))) (i32.const 15)) (i32.const 4))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 13)) (i32.const 31))) (i32.const 15)) (i32.const 11))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 14)) (i32.const 31))) (i32.const 15)) (i32.const 2))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (local.set $i (local.get $j))
      (br $l)))
    (local.get $s))
  (func $step17 (export "step17") (param $n i32) (param $p i32) (param $i i32) (result i32)
    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))
    (local.set $a (call $fill))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))
      (local.set $t (i32.add (local.get $t) (i32.const 1)))
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
      (local.set $j (local.get $i))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 0)) (i32.const 31))) (i32.const 15)) (i32.const 0))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31))) (i32.const 15)) (i32.const 7))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 2)) (i32.const 31))) (i32.const 15)) (i32.const 14))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 3)) (i32.const 31))) (i32.const 15)) (i32.const 5))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 4)) (i32.const 31))) (i32.const 15)) (i32.const 12))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 5)) (i32.const 31))) (i32.const 15)) (i32.const 3))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 6)) (i32.const 31))) (i32.const 15)) (i32.const 10))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 7)) (i32.const 31))) (i32.const 15)) (i32.const 1))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 8)) (i32.const 31))) (i32.const 15)) (i32.const 8))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 9)) (i32.const 31))) (i32.const 15)) (i32.const 15))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 10)) (i32.const 31))) (i32.const 15)) (i32.const 6))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 11)) (i32.const 31))) (i32.const 15)) (i32.const 13))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 12)) (i32.const 31))) (i32.const 15)) (i32.const 4))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 13)) (i32.const 31))) (i32.const 15)) (i32.const 11))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 14)) (i32.const 31))) (i32.const 15)) (i32.const 2))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 15)) (i32.const 31))) (i32.const 15)) (i32.const 9))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 16)) (i32.const 31))) (i32.const 15)) (i32.const 0))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (local.set $i (local.get $j))
      (br $l)))
    (local.get $s))
  (func $round4 (export "round4") (param $n i32) (param $p i32) (param $i i32) (result i32)
    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))
    (local.set $a (call $fill))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))
      (local.set $t (i32.add (local.get $t) (i32.const 1)))
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
      (local.set $j (local.get $i))
      (local.set $m (i32.const 2))
      (loop $r
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 0)) (i32.const 31))) (i32.const 15)) (i32.const 0))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31))) (i32.const 15)) (i32.const 7))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 2)) (i32.const 31))) (i32.const 15)) (i32.const 14))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 3)) (i32.const 31))) (i32.const 15)) (i32.const 5))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (br_if $r (local.tee $m (i32.sub (local.get $m) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (local.set $i (local.get $j))
      (br $l)))
    (local.get $s))
  (func $round15 (export "round15") (param $n i32) (param $p i32) (param $i i32) (result i32)
    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))
    (local.set $a (call $fill))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))
      (local.set $t (i32.add (local.get $t) (i32.const 1)))
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
      (local.set $j (local.get $i))
      (local.set $m (i32.const 2))
      (loop $r
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 0)) (i32.const 31))) (i32.const 15)) (i32.const 0))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31))) (i32.const 15)) (i32.const 7))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 2)) (i32.const 31))) (i32.const 15)) (i32.const 14))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 3)) (i32.const 31))) (i32.const 15)) (i32.const 5))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 4)) (i32.const 31))) (i32.const 15)) (i32.const 12))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 5)) (i32.const 31))) (i32.const 15)) (i32.const 3))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 6)) (i32.const 31))) (i32.const 15)) (i32.const 10))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 7)) (i32.const 31))) (i32.const 15)) (i32.const 1))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 8)) (i32.const 31))) (i32.const 15)) (i32.const 8))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 9)) (i32.const 31))) (i32.const 15)) (i32.const 15))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 10)) (i32.const 31))) (i32.const 15)) (i32.const 6))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 11)) (i32.const 31))) (i32.const 15)) (i32.const 13))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 12)) (i32.const 31))) (i32.const 15)) (i32.const 4))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 13)) (i32.const 31))) (i32.const 15)) (i32.const 11))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 14)) (i32.const 31))) (i32.const 15)) (i32.const 2))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (br_if $r (local.tee $m (i32.sub (local.get $m) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (local.set $i (local.get $j))
      (br $l)))
    (local.get $s))
  (func $tables (export "tables") (param $n i32) (param $p i32) (param $i i32) (result i32)
    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))
    (local.set $a (call $fill))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))
      (local.set $t (i32.add (local.get $t) (i32.const 1)))
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
      (local.set $j (local.get $i))
      (block $o0 (block $s0 (br_table $o0 $s0 $o0 $o0 $o0 $s0 $o0 $o0
          (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 0)) (i32.const 31))) (i32.const 7))))
        (i32.store offset=64 (local.get $p) (local.get $s))
        (local.set $j (i32.add (local.get $i) (i32.const 1))))
      (block $o1 (block $s1 (br_table $o1 $s1 $o1 $o1 $o1 $s1 $o1 $o1
          (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31))) (i32.const 7))))
        (i32.store offset=64 (local.get $p) (local.get $s))
        (local.set $j (i32.add (local.get $i) (i32.const 1))))
      (block $o2 (block $s2 (br_table $o2 $s2 $o2 $o2 $o2 $s2 $o2 $o2
          (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 2)) (i32.const 31))) (i32.const 7))))
        (i32.store offset=64 (local.get $p) (local.get $s))
        (local.set $j (i32.add (local.get $i) (i32.const 1))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (local.set $i (local.get $j))
      (br $l)))
    (local.get $s))
  (func $down5 (export "down5") (param $n i32) (param $p i32) (param $i i32) (result i32)
    (local $t i32) (local $j i32) (local $s i32) (local $m i32) (local $a (ref $A))
    (local.set $a (call $fill))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $t) (i32.const 300)))
      (local.set $t (i32.add (local.get $t) (i32.const 1)))
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $i))))
      (local.set $j (local.get $i))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 0)) (i32.const 31))) (i32.const 15)) (i32.const 0))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31))) (i32.const 15)) (i32.const 7))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 2)) (i32.const 31))) (i32.const 15)) (i32.const 14))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const -1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 3)) (i32.const 31))) (i32.const 15)) (i32.const 5))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (if (i32.eq (i32.and (i32.load8_u (i32.and (i32.add (local.get $p) (i32.const 4)) (i32.const 31))) (i32.const 15)) (i32.const 12))
        (then (i32.store offset=64 (local.get $p) (local.get $s))
              (local.set $j (i32.add (local.get $i) (i32.const 1)))))
      (local.set $p (i32.and (i32.add (local.get $p) (i32.const 1)) (i32.const 31)))
      (local.set $i (local.get $j))
      (br $l)))
    (local.get $s))
  (func $most5 (export "most5") (param $p i32) (param $q i32) (result i32)
    (local $x i32) (local $y i32) (local $a (ref $A))
    (local.set $a (array.new_default $A (i32.const 256)))
    (local.set $x (i32.load8_u (local.get $p)))
    (local.set $y (i32.load8_u offset=1 (local.get $p)))
    (block $o0 (block $s0
        (br_table $o0 $s0 $o0 $s0 (i32.and (i32.shr_u (local.get $q) (i32.const 0)) (i32.const 3))))
      (local.get $x) (local.set $x (local.get $y)) (local.set $y))
    (block $o1 (block $s1
        (br_table $o1 $s1 $o1 $s1 (i32.and (i32.shr_u (local.get $q) (i32.const 2)) (i32.const 3))))
      (local.get $x) (local.set $x (local.get $y)) (local.set $y))
    (block $o2 (block $s2
        (br_table $o2 $s2 $o2 $s2 (i32.and (i32.shr_u (local.get $q) (i32.const 4)) (i32.const 3))))
      (local.get $x) (local.set $x (local.get $y)) (local.set $y))
    (block $o3 (block $s3
        (br_table $o3 $s3 $o3 $s3 (i32.and (i32.shr_u (local.get $q) (i32.const 6)) (i32.const 3))))
      (local.get $x) (local.set $x (local.get $y)) (local.set $y))
    (block $o4 (block $s4
        (br_table $o4 $s4 $o4 $s4 (i32.and (i32.shr_u (local.get $q) (i32.const 8)) (i32.const 3))))
      (local.get $x) (local.set $x (local.get $y)) (local.set $y))
    (array.set $A (local.get $a) (local.get $x) (i32.const 9))
    (array.set $A (local.get $a) (local.get $y) (i32.const 7))
    (i32.add (i32.shl (local.get $x) (i32.const 8)) (array.get $A (local.get $a) (local.get $x))))
)

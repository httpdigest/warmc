;; Bytes read one by one and put together by shifts and ors, which one load
;; reads (opt.c pass_load_combine), in a loop that goes round $n times and
;; sums them where $c is not 0, tested in the loop: the loop is then made
;; twice (pass_unswitch).  With -fno-dce nothing takes away what is dead: the
;; whole tree goes where it is joined, for an or or a shift of it that stayed
;; would name a load that is gone, which ir.c ir_verify_ssa finds after a
;; pass that copies the loop's blocks.
;;
;;   two      two bytes, the lower first
;;   four     four, one or after another
;;   halves   two halves of a word
;;   eight    eight, their ors in pairs
;;   swapped  four, the highest first
;;   low      four of an i64, the highest first
;;   apart    two that are not next to each other, which stay two
;;
;; stats -O2: ldcomb=6
;; stats -O2 -fno-dce: ldcomb=6
;; shape: two \sldrb\s=0
;; shape: swapped \sldrb\s=0
;; flags: -O2 -fno-dce
;; flags: -O3 -fno-dce
;; flags: -O1 -fno-dce
;;
;; run: two 0 1 1 => i32:37505
;; run: two 3 3 1 => i32:151836
;; run: two 1 2 0 => i32:0
;; run: four 0 1 1 => i32:-1264348543
;; run: four 3 3 1 => i32:-1216065252
;; run: four 1 2 0 => i32:0
;; run: halves 0 1 1 => i32:-1264348543
;; run: halves 3 3 1 => i32:-1216065252
;; run: halves 1 2 0 => i32:0
;; run: eight 0 1 1 => i64:-511203888055741823
;; run: eight 3 3 1 => i64:-5656998411434176228
;; run: eight 1 2 0 => i64:0
;; run: swapped 0 1 1 => i32:-2121096268
;; run: swapped 3 3 1 => i32:508658869
;; run: swapped 1 2 0 => i32:0
;; run: low 0 1 1 => i64:2173871028
;; run: low 3 3 1 => i64:9098593461
;; run: low 1 2 0 => i64:0
;; run: apart 0 1 1 => i32:41857
;; run: apart 3 3 1 => i32:164892
;; run: apart 1 2 0 => i32:0

(module
  (memory 1)
  (data (i32.const 0) "\81\92\a3\b4\c5\d6\e7\f8\19\2a\3b\4c")

  (func $two (export "two") (param $p i32) (param $n i32) (param $c i32) (result i32) (local $s i32)
    (loop $l
      (if (local.get $c) (then (local.set $s (i32.add (local.get $s)
        (i32.or (i32.load8_u (local.get $p)) (i32.shl (i32.load8_u offset=1 (local.get $p)) (i32.const 8)))))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))

  (func (export "four") (param $p i32) (param $n i32) (param $c i32) (result i32) (local $s i32)
    (loop $l
      (if (local.get $c) (then (local.set $s (i32.add (local.get $s)
        (i32.or (i32.or (i32.or (i32.load8_u (local.get $p)) (i32.shl (i32.load8_u offset=1 (local.get $p)) (i32.const 8))) (i32.shl (i32.load8_u offset=2 (local.get $p)) (i32.const 16))) (i32.shl (i32.load8_u offset=3 (local.get $p)) (i32.const 24)))))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))

  (func (export "halves") (param $p i32) (param $n i32) (param $c i32) (result i32) (local $s i32)
    (loop $l
      (if (local.get $c) (then (local.set $s (i32.add (local.get $s)
        (i32.or (i32.load16_u (local.get $p)) (i32.shl (i32.load16_u offset=2 (local.get $p)) (i32.const 16)))))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))

  (func (export "eight") (param $p i32) (param $n i32) (param $c i32) (result i64) (local $s i64)
    (loop $l
      (if (local.get $c) (then (local.set $s (i64.add (local.get $s)
        (i64.or (i64.or (i64.or (i64.load8_u (local.get $p)) (i64.shl (i64.load8_u offset=1 (local.get $p)) (i64.const 8))) (i64.or (i64.shl (i64.load8_u offset=2 (local.get $p)) (i64.const 16)) (i64.shl (i64.load8_u offset=3 (local.get $p)) (i64.const 24)))) (i64.or (i64.or (i64.shl (i64.load8_u offset=4 (local.get $p)) (i64.const 32)) (i64.shl (i64.load8_u offset=5 (local.get $p)) (i64.const 40))) (i64.or (i64.shl (i64.load8_u offset=6 (local.get $p)) (i64.const 48)) (i64.shl (i64.load8_u offset=7 (local.get $p)) (i64.const 56)))))))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))

  (func $swapped (export "swapped") (param $p i32) (param $n i32) (param $c i32) (result i32) (local $s i32)
    (loop $l
      (if (local.get $c) (then (local.set $s (i32.add (local.get $s)
        (i32.or (i32.or (i32.or (i32.shl (i32.load8_u (local.get $p)) (i32.const 24)) (i32.shl (i32.load8_u offset=1 (local.get $p)) (i32.const 16))) (i32.shl (i32.load8_u offset=2 (local.get $p)) (i32.const 8))) (i32.load8_u offset=3 (local.get $p)))))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))

  (func (export "low") (param $p i32) (param $n i32) (param $c i32) (result i64) (local $s i64)
    (loop $l
      (if (local.get $c) (then (local.set $s (i64.add (local.get $s)
        (i64.or (i64.or (i64.shl (i64.load8_u (local.get $p)) (i64.const 24)) (i64.shl (i64.load8_u offset=1 (local.get $p)) (i64.const 16))) (i64.or (i64.shl (i64.load8_u offset=2 (local.get $p)) (i64.const 8)) (i64.load8_u offset=3 (local.get $p))))))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))

  (func (export "apart") (param $p i32) (param $n i32) (param $c i32) (result i32) (local $s i32)
    (loop $l
      (if (local.get $c) (then (local.set $s (i32.add (local.get $s)
        (i32.or (i32.load8_u (local.get $p)) (i32.shl (i32.load8_u offset=2 (local.get $p)) (i32.const 8)))))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))
)

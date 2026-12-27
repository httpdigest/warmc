;; A select of all ones or nothing is part of the and, or or xor that reads
;; it, a csel or csinv of the other operand (isel.c analyse_immediates) --
;; but not of one whose other operand is an immediate, which stays operand 1:
;; in a register, it would be no immediate to its other readers either once
;; the function is emitted again to place its loops, and they would fold in
;; what the allocation, kept from the first time, has a register for, and
;; read operands whose registers have long gone to something else.
;;
;; Each function has such an and, or or xor (the name's second part, 64 on
;; i64) and a loop small enough to be placed again.  Besides, 8 is read by
;;
;;   tested     an and a compare tests
;;   shifted scaled widened
;;              an add of a shifted value, of a product and of a widened i32,
;;              x's register taken by one of two values made in between
;;   inverted   an and of an inverted value, the same way
;;   reg        nothing: the mask's other operand is a value,
;;   held       or a constant that is in a register anyway, and no mask is
;;              made
;;
;; From test/gen_mask_imm.py, which works out every answer.
;;
;; shape: tested_xor \bcsetm\b=1
;; shape: shifted_xor \bcsetm\b=1
;; shape: inverted_xor \bcsetm\b=1
;; shape: tested_or \bcsetm\b=1
;; shape: shifted_or \bcsetm\b=1
;; shape: inverted_or \bcsetm\b=1
;; shape: tested_and \bcsetm\b=1
;; shape: shifted_and \bcsetm\b=1
;; shape: inverted_and \bcsetm\b=1
;; shape: tested_xor64 \bcsetm\b=1
;; shape: shifted_xor64 \bcsetm\b=1
;; shape: inverted_xor64 \bcsetm\b=1
;; shape: tested_or64 \bcsetm\b=1
;; shape: shifted_or64 \bcsetm\b=1
;; shape: inverted_or64 \bcsetm\b=1
;; shape: tested_and64 \bcsetm\b=1
;; shape: shifted_and64 \bcsetm\b=1
;; shape: inverted_and64 \bcsetm\b=1
;; shape: scaled_xor \bcsetm\b=1
;; shape: scaled_xor64 \bcsetm\b=1
;; shape: widened_xor64 \bcsetm\b=1
;; shape: reg_xor \bcsetm\b=0
;; shape: reg_or \bcsetm\b=0
;; shape: reg_and \bcsetm\b=0
;; shape: reg_xor64 \bcsetm\b=0
;; shape: reg_or64 \bcsetm\b=0
;; shape: reg_and64 \bcsetm\b=0
;; shape: held_xor \bcsetm\b=0
;; shape: held_or \bcsetm\b=0
;; shape: held_and \bcsetm\b=0
;; run: tested_xor 5 9 3 => i32:-178
;; run: tested_xor 13 2 4 => i32:728
;; run: tested_xor -7 100 1 => i32:73
;; run: tested_xor 1000 -4 2 => i32:56
;; run: shifted_xor 5 9 3 => i32:1029
;; run: shifted_xor 13 2 4 => i32:5140
;; run: shifted_xor -7 100 1 => i32:989925
;; run: shifted_xor 1000 -4 2 => i32:32056
;; run: inverted_xor 5 9 3 => i32:509
;; run: inverted_xor 13 2 4 => i32:660
;; run: inverted_xor -7 100 1 => i32:990005
;; run: inverted_xor 1000 -4 2 => i32:24
;; run: tested_or 5 9 3 => i32:38
;; run: tested_or 13 2 4 => i32:728
;; run: tested_or -7 100 1 => i32:97
;; run: tested_or 1000 -4 2 => i32:56
;; run: shifted_or 5 9 3 => i32:1245
;; run: shifted_or 13 2 4 => i32:5140
;; run: shifted_or -7 100 1 => i32:989981
;; run: shifted_or 1000 -4 2 => i32:32056
;; run: inverted_or 5 9 3 => i32:757
;; run: inverted_or 13 2 4 => i32:660
;; run: inverted_or -7 100 1 => i32:989997
;; run: inverted_or 1000 -4 2 => i32:24
;; run: tested_and 5 9 3 => i32:281
;; run: tested_and 13 2 4 => i32:80
;; run: tested_and -7 100 1 => i32:124
;; run: tested_and 1000 -4 2 => i32:-16
;; run: shifted_and 5 9 3 => i32:1522
;; run: shifted_and 13 2 4 => i32:4492
;; run: shifted_and -7 100 1 => i32:990008
;; run: shifted_and 1000 -4 2 => i32:31984
;; run: inverted_and 5 9 3 => i32:1002
;; run: inverted_and 13 2 4 => i32:12
;; run: inverted_and -7 100 1 => i32:1009992
;; run: inverted_and 1000 -4 2 => i32:-48
;; run: tested_xor64 5 9 3 => i64:-178
;; run: tested_xor64 13 2 4 => i64:728
;; run: tested_xor64 -7 100 1 => i64:73
;; run: tested_xor64 1000 -4 2 => i64:56
;; run: shifted_xor64 5 9 3 => i64:1029
;; run: shifted_xor64 13 2 4 => i64:5140
;; run: shifted_xor64 -7 100 1 => i64:989925
;; run: shifted_xor64 1000 -4 2 => i64:32056
;; run: inverted_xor64 5 9 3 => i64:509
;; run: inverted_xor64 13 2 4 => i64:660
;; run: inverted_xor64 -7 100 1 => i64:990005
;; run: inverted_xor64 1000 -4 2 => i64:24
;; run: tested_or64 5 9 3 => i64:38
;; run: tested_or64 13 2 4 => i64:728
;; run: tested_or64 -7 100 1 => i64:97
;; run: tested_or64 1000 -4 2 => i64:56
;; run: shifted_or64 5 9 3 => i64:1245
;; run: shifted_or64 13 2 4 => i64:5140
;; run: shifted_or64 -7 100 1 => i64:989981
;; run: shifted_or64 1000 -4 2 => i64:32056
;; run: inverted_or64 5 9 3 => i64:757
;; run: inverted_or64 13 2 4 => i64:660
;; run: inverted_or64 -7 100 1 => i64:989997
;; run: inverted_or64 1000 -4 2 => i64:24
;; run: tested_and64 5 9 3 => i64:281
;; run: tested_and64 13 2 4 => i64:80
;; run: tested_and64 -7 100 1 => i64:124
;; run: tested_and64 1000 -4 2 => i64:-16
;; run: shifted_and64 5 9 3 => i64:1522
;; run: shifted_and64 13 2 4 => i64:4492
;; run: shifted_and64 -7 100 1 => i64:990008
;; run: shifted_and64 1000 -4 2 => i64:31984
;; run: inverted_and64 5 9 3 => i64:1002
;; run: inverted_and64 13 2 4 => i64:12
;; run: inverted_and64 -7 100 1 => i64:1009992
;; run: inverted_and64 1000 -4 2 => i64:-48
;; run: scaled_xor 5 9 3 => i32:964
;; run: scaled_xor 13 2 4 => i32:7740
;; run: scaled_xor -7 100 1 => i32:1009998
;; run: scaled_xor 1000 -4 2 => i32:4000056
;; run: scaled_xor64 5 9 3 => i64:964
;; run: scaled_xor64 13 2 4 => i64:7740
;; run: scaled_xor64 -7 100 1 => i64:1009998
;; run: scaled_xor64 1000 -4 2 => i64:4000056
;; run: widened_xor64 5 9 3 => i64:704
;; run: widened_xor64 13 2 4 => i64:1500
;; run: widened_xor64 -7 100 1 => i64:4295957302
;; run: widened_xor64 1000 -4 2 => i64:4056
;; run: reg_xor 5 9 3 => i32:-1598
;; run: reg_xor 13 2 4 => i32:1854
;; run: reg_xor -7 100 1 => i32:-2105
;; run: reg_xor 1000 -4 2 => i32:3768
;; run: reg_or 5 9 3 => i32:103
;; run: reg_or 13 2 4 => i32:1854
;; run: reg_or -7 100 1 => i32:-5
;; run: reg_or 1000 -4 2 => i32:3768
;; run: reg_and 5 9 3 => i32:1831
;; run: reg_and 13 2 4 => i32:720
;; run: reg_and -7 100 1 => i32:2098
;; run: reg_and 1000 -4 2 => i32:4020
;; run: reg_xor64 5 9 3 => i64:-1598
;; run: reg_xor64 13 2 4 => i64:1854
;; run: reg_xor64 -7 100 1 => i64:-2105
;; run: reg_xor64 1000 -4 2 => i64:3768
;; run: reg_or64 5 9 3 => i64:103
;; run: reg_or64 13 2 4 => i64:1854
;; run: reg_or64 -7 100 1 => i64:-5
;; run: reg_or64 1000 -4 2 => i64:3768
;; run: reg_and64 5 9 3 => i64:1831
;; run: reg_and64 13 2 4 => i64:720
;; run: reg_and64 -7 100 1 => i64:2098
;; run: reg_and64 1000 -4 2 => i64:4020
;; run: held_xor 5 9 3 => i32:-260
;; run: held_xor 13 2 4 => i32:932
;; run: held_xor -7 100 1 => i32:-20
;; run: held_xor 1000 -4 2 => i32:-3844
;; run: held_or 5 9 3 => i32:64
;; run: held_or 13 2 4 => i32:932
;; run: held_or -7 100 1 => i32:16
;; run: held_or 1000 -4 2 => i32:-3844
;; run: held_and 5 9 3 => i32:415
;; run: held_and 13 2 4 => i32:-40
;; run: held_and -7 100 1 => i32:55
;; run: held_and 1000 -4 2 => i32:-3952
(module
  (func $tested_xor (export "tested_xor") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.xor (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (select (local.get $x) (local.get $c) (i32.eqz (i32.and (local.get $x) (i32.const 8)))))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $shifted_xor (export "shifted_xor") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.xor (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (i32.shl (local.get $x) (i32.const 3)))
    (local.set $u (i32.mul (local.get $c) (local.get $c)))
    (local.set $v (i32.mul (local.get $u) (local.get $c)))
    (local.set $t (i32.add (local.get $t) (i32.const 8)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $inverted_xor (export "inverted_xor") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.xor (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (i32.xor (local.get $x) (i32.const -1)))
    (local.set $u (i32.mul (local.get $c) (local.get $c)))
    (local.set $v (i32.mul (local.get $u) (local.get $c)))
    (local.set $t (i32.and (local.get $t) (i32.const 8)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $tested_or (export "tested_or") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.or (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (select (local.get $x) (local.get $c) (i32.eqz (i32.and (local.get $x) (i32.const 8)))))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $shifted_or (export "shifted_or") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.or (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (i32.shl (local.get $x) (i32.const 3)))
    (local.set $u (i32.mul (local.get $c) (local.get $c)))
    (local.set $v (i32.mul (local.get $u) (local.get $c)))
    (local.set $t (i32.add (local.get $t) (i32.const 8)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $inverted_or (export "inverted_or") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.or (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (i32.xor (local.get $x) (i32.const -1)))
    (local.set $u (i32.mul (local.get $c) (local.get $c)))
    (local.set $v (i32.mul (local.get $u) (local.get $c)))
    (local.set $t (i32.and (local.get $t) (i32.const 8)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $tested_and (export "tested_and") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.and (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (select (local.get $x) (local.get $c) (i32.eqz (i32.and (local.get $x) (i32.const 8)))))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $shifted_and (export "shifted_and") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.and (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (i32.shl (local.get $x) (i32.const 3)))
    (local.set $u (i32.mul (local.get $c) (local.get $c)))
    (local.set $v (i32.mul (local.get $u) (local.get $c)))
    (local.set $t (i32.add (local.get $t) (i32.const 8)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $inverted_and (export "inverted_and") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.and (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (i32.xor (local.get $x) (i32.const -1)))
    (local.set $u (i32.mul (local.get $c) (local.get $c)))
    (local.set $v (i32.mul (local.get $u) (local.get $c)))
    (local.set $t (i32.and (local.get $t) (i32.const 8)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $tested_xor64 (export "tested_xor64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.xor (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (select (local.get $x) (local.get $c) (i64.eqz (i64.and (local.get $x) (i64.const 8)))))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $shifted_xor64 (export "shifted_xor64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.xor (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (i64.shl (local.get $x) (i64.const 3)))
    (local.set $u (i64.mul (local.get $c) (local.get $c)))
    (local.set $v (i64.mul (local.get $u) (local.get $c)))
    (local.set $t (i64.add (local.get $t) (i64.const 8)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $inverted_xor64 (export "inverted_xor64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.xor (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (i64.xor (local.get $x) (i64.const -1)))
    (local.set $u (i64.mul (local.get $c) (local.get $c)))
    (local.set $v (i64.mul (local.get $u) (local.get $c)))
    (local.set $t (i64.and (local.get $t) (i64.const 8)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $tested_or64 (export "tested_or64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.or (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (select (local.get $x) (local.get $c) (i64.eqz (i64.and (local.get $x) (i64.const 8)))))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $shifted_or64 (export "shifted_or64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.or (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (i64.shl (local.get $x) (i64.const 3)))
    (local.set $u (i64.mul (local.get $c) (local.get $c)))
    (local.set $v (i64.mul (local.get $u) (local.get $c)))
    (local.set $t (i64.add (local.get $t) (i64.const 8)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $inverted_or64 (export "inverted_or64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.or (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (i64.xor (local.get $x) (i64.const -1)))
    (local.set $u (i64.mul (local.get $c) (local.get $c)))
    (local.set $v (i64.mul (local.get $u) (local.get $c)))
    (local.set $t (i64.and (local.get $t) (i64.const 8)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $tested_and64 (export "tested_and64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.and (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (select (local.get $x) (local.get $c) (i64.eqz (i64.and (local.get $x) (i64.const 8)))))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $shifted_and64 (export "shifted_and64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.and (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (i64.shl (local.get $x) (i64.const 3)))
    (local.set $u (i64.mul (local.get $c) (local.get $c)))
    (local.set $v (i64.mul (local.get $u) (local.get $c)))
    (local.set $t (i64.add (local.get $t) (i64.const 8)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $inverted_and64 (export "inverted_and64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.and (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (i64.xor (local.get $x) (i64.const -1)))
    (local.set $u (i64.mul (local.get $c) (local.get $c)))
    (local.set $v (i64.mul (local.get $u) (local.get $c)))
    (local.set $t (i64.and (local.get $t) (i64.const 8)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $scaled_xor (export "scaled_xor") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.xor (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 8)))
    (local.set $t (i32.mul (local.get $x) (local.get $x)))
    (local.set $u (i32.mul (local.get $c) (local.get $c)))
    (local.set $v (i32.mul (local.get $u) (local.get $c)))
    (local.set $t (i32.add (local.get $t) (i32.const 8)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $scaled_xor64 (export "scaled_xor64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.xor (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (i64.mul (local.get $x) (local.get $x)))
    (local.set $u (i64.mul (local.get $c) (local.get $c)))
    (local.set $v (i64.mul (local.get $u) (local.get $c)))
    (local.set $t (i64.add (local.get $t) (i64.const 8)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $widened_xor64 (export "widened_xor64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.xor (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.const 8)))
    (local.set $t (i64.extend_i32_u (i32.wrap_i64 (local.get $x))))
    (local.set $u (i64.mul (local.get $c) (local.get $c)))
    (local.set $v (i64.mul (local.get $u) (local.get $c)))
    (local.set $t (i64.add (local.get $t) (i64.const 8)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $reg_xor (export "reg_xor") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.xor (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.mul (local.get $c) (i32.const 7))))
    (local.set $t (i32.add (local.get $x) (i32.const 5)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $reg_or (export "reg_or") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.or (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.mul (local.get $c) (i32.const 7))))
    (local.set $t (i32.add (local.get $x) (i32.const 5)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $reg_and (export "reg_and") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.and (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.mul (local.get $c) (i32.const 7))))
    (local.set $t (i32.add (local.get $x) (i32.const 5)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $reg_xor64 (export "reg_xor64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.xor (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.mul (local.get $c) (i64.const 7))))
    (local.set $t (i64.add (local.get $x) (i64.const 5)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $reg_or64 (export "reg_or64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.or (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.mul (local.get $c) (i64.const 7))))
    (local.set $t (i64.add (local.get $x) (i64.const 5)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $reg_and64 (export "reg_and64") (param $x i64) (param $c i64) (param $n i32) (result i64)
    (local $m i64) (local $t i64) (local $u i64) (local $v i64)
    (local.set $m (i64.and (select (i64.const -1) (i64.const 0) (i64.gt_s (local.get $c) (local.get $x))) (i64.mul (local.get $c) (i64.const 7))))
    (local.set $t (i64.add (local.get $x) (i64.const 5)))
    (loop $l
      (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (i64.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $held_xor (export "held_xor") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.xor (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 12)))
    (local.set $t (i32.sub (i32.const 12) (local.get $x)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $held_or (export "held_or") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.or (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 12)))
    (local.set $t (i32.sub (i32.const 12) (local.get $x)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v)))
  (func $held_and (export "held_and") (param $x i32) (param $c i32) (param $n i32) (result i32)
    (local $m i32) (local $t i32) (local $u i32) (local $v i32)
    (local.set $m (i32.and (select (i32.const -1) (i32.const 0) (i32.gt_s (local.get $c) (local.get $x))) (i32.const 12)))
    (local.set $t (i32.sub (i32.const 12) (local.get $x)))
    (loop $l
      (local.set $m (i32.add (i32.mul (local.get $m) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.xor (local.get $m) (local.get $u)) (local.get $v))))

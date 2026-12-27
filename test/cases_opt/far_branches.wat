;; A conditional branch and the way past it may come to one place, where the
;; way past leads through a block no code is made for: tests that are ors of
;; each other, or the entries of a small br_table.  With far branches, which a
;; function gets whose code a short one does not reach across, the branch is
;; two instructions, one that goes over a jump.  That jump is to the next
;; instruction then, but not one to leave out (isel.c produce_body): what goes
;; over it would go over the first instruction of the place as well.
;;
;; Each function multiplies by 77 there.  $table's tests are of a br_table;
;; the others' last one is of the kind of the name, a compare, a value or a
;; bit of one.  $own's way round its loop ends in a jump of its own to the
;; block after it, which is left out, with far branches as without.
;;
;; From test/gen_far_branches.py, which works out every answer.
;;
;; flags: WARMC_FAR_BRANCH=1 -O0
;; flags: WARMC_FAR_BRANCH=1 -O1
;; flags: WARMC_FAR_BRANCH=1 -O2
;; flags: WARMC_FAR_BRANCH=1 -O3
;; stats -O2 a64: next_jumps=1
;; stats WARMC_FAR_BRANCH=1 -O2 a64: next_jumps=1
;;
;; run: eq 4 5 6 => i32:391
;; run: eq 4 5 5 => i32:390
;; run: eq 4 0 5 => i32:390
;; run: eq 4 9 5 => i32:390
;; run: eq 4 3 5 => i32:390
;; run: eq 0 8 5 => i32:2623
;; run: eq 0 42 5 => i32:3239
;; run: lt_u 4 5 6 => i32:391
;; run: lt_u 4 5 5 => i32:390
;; run: lt_u 4 0 5 => i32:390
;; run: lt_u 4 9 5 => i32:390
;; run: lt_u 4 3 5 => i32:390
;; run: lt_u 0 8 5 => i32:2623
;; run: lt_u 0 42 5 => i32:3239
;; run: f64_lt 4 5 6 => i32:391
;; run: f64_lt 4 5 5 => i32:390
;; run: f64_lt 4 0 5 => i32:390
;; run: f64_lt 4 9 5 => i32:390
;; run: f64_lt 4 3 5 => i32:390
;; run: f64_lt 0 8 5 => i32:2623
;; run: f64_lt 0 42 5 => i32:3239
;; run: any 4 5 6 => i32:391
;; run: any 4 5 5 => i32:390
;; run: any 4 0 5 => i32:390
;; run: any 4 9 5 => i32:390
;; run: any 4 3 5 => i32:390
;; run: any 0 8 5 => i32:2623
;; run: any 0 42 5 => i32:3239
;; run: none 4 5 6 => i32:391
;; run: none 4 5 5 => i32:390
;; run: none 4 0 5 => i32:390
;; run: none 4 9 5 => i32:390
;; run: none 4 3 5 => i32:390
;; run: none 0 8 5 => i32:2623
;; run: none 0 42 5 => i32:3239
;; run: any64 4 5 6 => i32:391
;; run: any64 4 5 5 => i32:390
;; run: any64 4 0 5 => i32:390
;; run: any64 4 9 5 => i32:390
;; run: any64 4 3 5 => i32:390
;; run: any64 0 8 5 => i32:2623
;; run: any64 0 42 5 => i32:3239
;; run: none64 4 5 6 => i32:391
;; run: none64 4 5 5 => i32:390
;; run: none64 4 0 5 => i32:390
;; run: none64 4 9 5 => i32:390
;; run: none64 4 3 5 => i32:390
;; run: none64 0 8 5 => i32:2623
;; run: none64 0 42 5 => i32:3239
;; run: bit 4 5 6 => i32:391
;; run: bit 4 5 5 => i32:390
;; run: bit 4 0 5 => i32:390
;; run: bit 4 9 5 => i32:390
;; run: bit 4 3 5 => i32:390
;; run: bit 0 8 5 => i32:2623
;; run: bit 0 42 5 => i32:3239
;; run: no_bit 4 5 6 => i32:391
;; run: no_bit 4 5 5 => i32:390
;; run: no_bit 4 0 5 => i32:390
;; run: no_bit 4 9 5 => i32:390
;; run: no_bit 4 3 5 => i32:390
;; run: no_bit 0 8 5 => i32:2623
;; run: no_bit 0 42 5 => i32:3239
;; run: table 0 3 => i32:231
;; run: table 1 3 => i32:232
;; run: table 2 3 => i32:233
;; run: table 3 3 => i32:234
;; run: table 4 3 => i32:235
;; run: table -1 3 => i32:230
;; run: own 0 => i32:1
;; run: own 1 => i32:78
;; run: own 2 => i32:79
;; run: own 10 => i32:4324
(module
  (memory 1)
  (data (i32.const 0) "\00\00\00\00\01\00\00\00\02\00\00\00\03\00\00\00\04\00\00\00\05\00\00\00\06\00\00\00\07\00\00\00\08\00\00\00\09\00\00\00\0a\00\00\00\0b\00\00\00\0c\00\00\00\0d\00\00\00\0e\00\00\00\0f\00\00\00\10\00\00\00\11\00\00\00\12\00\00\00\13\00\00\00\14\00\00\00\15\00\00\00\16\00\00\00\17\00\00\00\18\00\00\00\19\00\00\00\1a\00\00\00\1b\00\00\00\1c\00\00\00\1d\00\00\00\1e\00\00\00\1f\00\00\00\20\00\00\00\21\00\00\00\22\00\00\00\23\00\00\00\24\00\00\00\25\00\00\00\26\00\00\00\27\00\00\00\28\00\00\00\29\00\00\00\2a\00\00\00\2b\00\00\00\2c\00\00\00\2d\00\00\00\2e\00\00\00\2f\00\00\00\30\00\00\00\31\00\00\00\32\00\00\00\33\00\00\00\34\00\00\00\35\00\00\00\36\00\00\00\37\00\00\00\38\00\00\00\39\00\00\00\3a\00\00\00\3b\00\00\00\3c\00\00\00\3d\00\00\00\3e\00\00\00\3f\00\00\00")
  (func (export "eq") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (i32.eq (local.get $p) (local.get $q))))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "lt_u") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (i32.lt_u (local.get $p) (local.get $q))))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "f64_lt") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (f64.lt (f64.convert_i32_u (local.get $p)) (f64.convert_i32_u (local.get $q)))))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "any") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (local.get $p)))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "none") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (i32.eqz (local.get $p))))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "any64") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (i64.ne (local.get $w) (i64.const 0))))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "none64") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (i64.eqz (local.get $w))))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "bit") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (i32.and (local.get $p) (i32.const 4))))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "no_bit") (param $a i32) (param $p i32) (param $q i32) (result i32)
    (local $v i32) (local $w i64)
    (local.set $w (i64.extend_i32_u (local.get $p)))
    (local.set $v
      (block $x (result i32)
        (block $e (result i32)
          (if (local.get $a)
            (then
              (local.set $v (i32.load offset=16 (i32.and (local.get $a) (i32.const 60))))
              (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $q))))
              (drop (br_if $x (local.get $v) (i32.eqz (i32.and (local.get $p) (i32.const 4)))))
              (br $e (local.get $v))))
          (local.set $v (i32.load offset=128 (i32.and (local.get $p) (i32.const 60))))
          (drop (br_if $x (local.get $v) (i32.ne (local.get $v) (local.get $p))))
          (local.get $v))))
    (i32.add (i32.mul (local.get $v) (i32.const 77)) (local.get $q)))
  (func (export "table") (param $i i32) (param $x i32) (result i32)
    (local $t i32)
    (local.set $t (local.get $i))
    (block $out (block $one (block $two (block $zero
      (br_table $zero $two $out $one $one (local.get $i)))
      (if (local.get $i) (then) (else (local.set $t (i32.const 0)))))
      (br $out)))
    (i32.add (i32.mul (local.get $x) (i32.const 77)) (local.get $t)))
  (func (export "own") (param $n i32) (result i32)
    (local $a i32) (local $b i32) (local $t i32)
    (local.set $b (i32.const 1))
    (block $done
      (loop $l
        (br_if $done (i32.le_s (local.get $n) (i32.const 0)))
        (local.set $t (i32.add (local.get $a) (local.get $b)))
        (local.set $a (local.get $b))
        (local.set $b (local.get $t))
        (local.set $n (i32.sub (local.get $n) (i32.const 1)))
        (br $l)))
    (i32.add (i32.mul (local.get $a) (i32.const 77)) (local.get $b))))

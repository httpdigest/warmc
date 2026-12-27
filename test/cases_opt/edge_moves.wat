;; The moves two ways out of a branch both make are made once, ahead of it
;; (isel_core.inc take_shared_moves, shared_moves), and taken off the two
;; ways' lists: x2 from x0 is not s2 from s0, though the numbers are the
;; same.  The counter of an unrolled loop was not moved to where the loop
;; reads it once a float beside it had been, and the loop ran on from
;; whatever was there.  The functions up to down carry counters and floats
;; round a loop, with a float at zero before and after it, which is a move of
;; the same register to both ways; the ones after it are where a move must not
;; go ahead of the branch, or may though a register's number stands in its way.
;; Answers worked out in Python.
;;
;; stats -O2 a64: shared_moves=12
;; shape: regs \sfmov\s+s\d+, s\d+$=2
;;
;; run: two 1 => f32:0xbf800000
;; run: two 3 => f32:0xc0400000
;; run: two 7 => f32:0xc0e00000
;; run: two 8 => f32:0xc1000000
;; run: two 9 => f32:0xc1100000
;; run: two 40 => f32:0xc2200000
;; run: two64 1 => f64:0xbff0000000000000
;; run: two64 3 => f64:0xc008000000000000
;; run: two64 7 => f64:0xc01c000000000000
;; run: two64 8 => f64:0xc020000000000000
;; run: two64 9 => f64:0xc022000000000000
;; run: two64 40 => f64:0xc044000000000000
;; run: wide 1 => f32:0xbf800000
;; run: wide 3 => f32:0xc0400000
;; run: wide 7 => f32:0xc0e00000
;; run: wide 8 => f32:0xc1000000
;; run: wide 9 => f32:0xc1100000
;; run: wide 40 => f32:0xc2200000
;; run: narrow 1 => f64:0xbff0000000000000
;; run: narrow 3 => f64:0xc008000000000000
;; run: narrow 7 => f64:0xc01c000000000000
;; run: narrow 8 => f64:0xc020000000000000
;; run: narrow 9 => f64:0xc022000000000000
;; run: narrow 40 => f64:0xc044000000000000
;; run: ints 1 => f32:0x40000000
;; run: ints 3 => f32:0x40a00000
;; run: ints 7 => f32:0x41a80000
;; run: ints 8 => f32:0x41800000
;; run: ints 9 => f32:0x41200000
;; run: ints 40 => f32:0x43300000
;; run: floats 1 => f32:0x41f80000
;; run: floats 3 => f32:0x42ba0000
;; run: floats 7 => f32:0x43590000
;; run: floats 8 => f32:0x43780000
;; run: floats 9 => f32:0x438b8000
;; run: floats 40 => f32:0x449b0000
;; run: both 1 => f64:0x4043800000000000
;; run: both 3 => f64:0x40a6ca0000000000
;; run: both 7 => f64:0x40eb6c2000000000
;; run: both 8 => f64:0x40eb6c0000000000
;; run: both 9 => f64:0x40eb6be000000000
;; run: both 40 => f64:0x40d23d8000000000
;; run: down 1 => f32:0x3f800000
;; run: down 3 => f32:0x40c00000
;; run: down 7 => f32:0x41e00000
;; run: down 8 => f32:0x41e00000
;; run: down 9 => f32:0x41e80000
;; run: down 40 => f32:0x430c0000
;; run: old 5 0 => i32:9
;; run: old 5 1 => i32:30544427
;; run: old 9 3 => i32:2893573
;; run: old 60 1 => i32:712900904
;; run: old 101 7 => i32:7
;; run: chain 3 0 => i64:2
;; run: chain 3 1 => i64:2
;; run: chain 3 3 => i64:3
;; run: chain 5 5 => i64:7
;; run: chain 9 20 => i64:17
;; run: chain 1 9 => i64:2
;; run: chainf 8 9 => i64:7
;; run: chainf 8 0 => i64:0
;; run: chainf 2 1 => i64:1
;; run: chainf 5 3 => i64:4
;; run: apart 0 => i64:0
;; run: apart 1 => i64:3
;; run: apart 2 => i64:3
;; run: apart 9 => i64:3
;; run: regs 5 0x40000000 0x3e800000 0x00000000 => f32:0x41340000
;; run: regs 6 0x40000000 0x3e800000 0x3f800000 => f32:0x41820000
;; run: regs 14 0x40000000 0x3e800000 0x40400000 => f32:0x41340000
;; run: regs 60 0x40000000 0x3e800000 0x3fc00000 => f32:0x413c0000
;; run: regs 101 0x40000000 0x3e800000 0x40e00000 => f32:0x41140000
;; run: banks 5 0x40000000 0x3e800000 0xc1000000 0x00000000 => f32:0x40500000
;; run: banks 6 0x40000000 0x3e800000 0xc1000000 0x3f800000 => f32:0x41040000
;; run: banks 14 0x40000000 0x3e800000 0xc1000000 0x40400000 => f32:0x40500000
;; run: banks 101 0x40000000 0x3e800000 0xc1000000 0x40e00000 => f32:0x3fa00000
;; run: consts 1 => i32:1
;; run: consts 2 => i32:1
;; run: consts 21 => i32:1
(module
  (memory 1)
  (data (i32.const 1024) "\05\03\00\07\00\09\02\00\00\01\0b\00\04\06\00\08")
  (func (export "two") (param $n i32) (result f32) (local $i i32) (local $a f32) (local $b f32)
    (loop $l (local.set $a (f32.sub (local.get $a) (f32.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (f32.sub (local.get $a) (local.get $b)))
  (func (export "two64") (param $n i64) (result f64) (local $i i64) (local $a f64) (local $b f64)
    (loop $l (local.set $a (f64.sub (local.get $a) (f64.const 1)))
      (br_if $l (i64.lt_u (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (f64.sub (local.get $a) (local.get $b)))
  (func (export "wide") (param $n i64) (result f32) (local $i i64) (local $a f32) (local $b f32)
    (loop $l (local.set $a (f32.sub (local.get $a) (f32.const 1)))
      (br_if $l (i64.lt_u (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (f32.sub (local.get $a) (local.get $b)))
  (func (export "narrow") (param $n i32) (result f64) (local $i i32) (local $a f64) (local $b f64)
    (loop $l (local.set $a (f64.sub (local.get $a) (f64.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (f64.sub (local.get $a) (local.get $b)))
  (func (export "ints") (param $n i32) (result f32) (local $i i32) (local $j i32) (local $a f32) (local $b f32)
    (loop $l (local.set $a (f32.sub (local.get $a) (f32.const 1)))
      (local.set $j (i32.xor (local.get $i) (i32.add (local.get $j) (i32.const 3))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (f32.add (f32.convert_i32_u (i32.and (local.get $j) (i32.const 1023))) (f32.sub (local.get $a) (local.get $b))))
  (func (export "floats") (param $n i32) (result f32) (local $i i32) (local $a f32) (local $c f32) (local $b f32) (local $d f32)
    (loop $l (local.set $a (f32.sub (local.get $a) (f32.const 1)))
      (local.set $c (f32.add (local.get $c) (f32.const 0.5)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (f32.add (f32.mul (local.get $c) (f32.const 64)) (f32.add (f32.sub (local.get $a) (local.get $b)) (local.get $d))))
  (func (export "both") (param $n i32) (result f64) (local $i i32) (local $z i32) (local $k i64) (local $a f64) (local $b f64)
    (loop $l (local.set $a (f64.sub (local.get $a) (f64.const 1)))
      (local.set $k (i64.rotl (i64.add (local.get $k) (i64.const 5)) (i64.const 3)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (f64.add (f64.convert_i32_u (i32.add (local.get $z) (i32.wrap_i64 (i64.and (local.get $k) (i64.const 0xffff)))))
      (f64.sub (local.get $a) (local.get $b))))
  (func (export "down") (param $n i32) (result f32) (local $a f32) (local $b f32) (local $c f32)
    (loop $l (local.set $a (f32.add (local.get $a) (f32.convert_i32_u (i32.and (local.get $n) (i32.const 7)))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (f32.add (f32.sub (local.get $a) (local.get $b)) (local.get $c)))
  ;; the branch tests the register the shared move writes: x's, for what x was
  (func (export "old") (param $n i32) (param $x i32) (result i32) (local $s i32) (local $o i32)
    (block $out
      (br_if $out (i32.gt_s (local.get $n) (i32.const 100)))
      (loop $l
        (local.set $o (local.get $x))
        (local.set $x (i32.load8_u offset=1024 (i32.and (i32.add (local.get $x) (local.get $n)) (i32.const 15))))
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 31)) (local.get $o)))
        (br_if $out (i32.eqz (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
        (br_if $l (local.get $o))))
    (i32.add (i32.mul (local.get $s) (i32.const 31)) (local.get $x)))
  ;; another move of one of the ways reads the register it writes
  (func (export "chain") (param $n i32) (param $k i64) (result i64) (local $a i32) (local $b i32) (local $c i32) (local $t i32)
    (block $out
      (loop $l
        (local.set $c (i32.wrap_i64 (i64.extend_i32_u (local.get $n))))
        (local.set $a (i32.const 0))
        (br_if $out (local.get $t))
        (local.set $t (i64.lt_s (i64.extend_i32_u (local.get $n)) (local.get $k)))
        (local.set $b (local.get $c))
        (local.set $a (local.get $c))
        (local.set $n (i32.sub (local.get $n) (i32.const 1)))
        (br_if $l (i32.gt_s (local.get $n) (i32.const 0)))))
    (i64.add (i64.add (i64.extend_i32_u (local.get $a)) (i64.extend_i32_u (local.get $b)))
      (i64.extend_i32_u (local.get $n))))
  (func (export "chainf") (param $n i32) (param $k i64) (result i64) (local $a f64) (local $b f64) (local $c f32)
    (loop $o
      (loop $l
        (local.set $b (local.get $a))
        (if (i32.wrap_i64 (local.get $k)) (then (local.set $c (f32.add (f32.const 1) (local.get $c)))))
        (local.set $a (f64.promote_f32 (local.get $c)))
        (local.set $n (i32.sub (local.get $n) (i32.const 1)))
        (br_if $l (i32.gt_s (local.get $n) (i32.const 1))))
      (br_if $o (local.get $n)))
    (i64.trunc_sat_f64_s (local.get $b)))
  ;; two ways that write one register from two
  (func (export "apart") (param $n i32) (result i64) (local $i i32) (local $j i32)
    (block $d
      (br_if $d (i32.ge_s (local.get $j) (local.get $n)))
      (loop $o
        (local.set $i (i32.const 1))
        (loop $l
          (local.set $i (i32.add (local.get $i) (i32.const 2)))
          (br_if $l (i32.lt_s (local.get $i) (i32.const 1))))
        (f64.store (i32.add (local.get $j) (i32.const 1)) (f64.convert_i32_s (local.get $j)))
        (br_if $o (i32.lt_s (local.tee $j (i32.add (local.get $j) (i32.const 1))) (local.get $n)))))
    (i64.extend_i32_u (local.get $i)))
  ;; s0 written where w0 is read (regs), or tested (banks), is another register
  (func $regs (export "regs") (param $n i32) (param $f f32) (param $g f32) (param $x f32) (result f32) (local $s f32) (local $o f32)
    (block $out
      (br_if $out (i32.gt_s (local.get $n) (i32.const 100)))
      (loop $l
        (local.set $o (local.get $x))
        (local.set $x (f32.convert_i32_u (i32.load8_u offset=1024 (i32.and (local.get $n) (i32.const 15)))))
        (local.set $s (f32.add (f32.mul (local.get $s) (f32.const 0.5)) (local.get $o)))
        (br_if $out (i32.eqz (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
        (br_if $l (i32.load8_u offset=1024 (i32.and (local.get $n) (i32.const 7))))))
    (f32.add (f32.add (local.get $f) (local.get $g)) (f32.add (f32.mul (local.get $s) (f32.const 2)) (local.get $x))))
  (func (export "banks") (param $n i32) (param $f f32) (param $g f32) (param $h f32) (param $x f32) (result f32) (local $s f32) (local $o f32)
    (block $out
      (br_if $out (i32.gt_s (local.get $n) (i32.const 100)))
      (loop $l
        (local.set $o (local.get $x))
        (local.set $x (f32.convert_i32_u (i32.load8_u offset=1024 (i32.and (local.get $n) (i32.const 15)))))
        (local.set $s (f32.add (f32.mul (local.get $s) (f32.const 0.5)) (local.get $o)))
        (br_if $out (i32.eqz (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
        (br_if $l (i32.load8_u offset=1024 (i32.and (local.get $n) (i32.const 7))))))
    (f32.add (f32.add (f32.add (local.get $f) (local.get $g)) (local.get $h))
      (f32.add (f32.mul (local.get $s) (f32.const 2)) (local.get $x))))
  ;; a constant each, to one register (the memory is zero there)
  (func (export "consts") (param $n i32) (result i32) (local $x i32)
    (loop $l
      (local.set $x (i32.const 1))
      (if (i32.load8_u (i32.and (local.get $n) (i32.const 1))) (then (local.set $x (i32.const 0))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $x))
)

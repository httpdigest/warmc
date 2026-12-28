;; Loops over arrays that go on while a counter is not its bound, as those of
;; ne_loops.wat, in a program that tests each index itself and has its own way
;; out for a wrong one, as Kotlin's arrays do (opt.c bv_loop's BvTst), from
;; test/gen_index_tests.py; test/wateval.py works out every answer.  The tests
;; the copy is entered by answer those too: it has none, and is vectorised.
;;
;; NAME n i m is one loop over an array of n (-1: none) from i to m; NAME_all
;; is many of 1 to 40 rounds.  An index below 0 answers -9, one from the length
;; on -100 less the sum.
;;   up until down   goes on while i++ != m, while ++i != m, while i-- != m
;;   once            one test for both, unsigned: -7
;;   near near_down  a[i - 1] + a[i] + a[i + 1]
;;   ahead           a[i + 1] alone
;;   two             a[i] + b[i], b of five
;;   maybe           leaves where i xor m is 3, -3, ahead of a trap for no array
;;   wraps floor     have a test that stays: that i + 2^31 - 1 is not below 0, and
;;                   that i is not below 3
;; and loops with no such copy:
;;   limit           tests i against b's length less two, which is none
;;   leave           leaves by i == m ahead of its step, its first test of i at
;;                   the end by then (rotate_one)
;;   swaps           reads another array in every round
;; pinned: the sign is looked at in the loop of the original alone, the length
;; there and by the tests ahead of the copy.
;; shape: pinned \stbn?z\s+w\d+, #0x1f=1
;; shape: pinned \sldr\s+w\d+, \[x\d+, #0x4\]$=2
;; stats -O2 -fno-inline: bce_versioned=12 vectorised=12
;; run: up_all => i64:7600723212152824553
;; run: up 9 0 8 => i64:3498808068159579090
;; run: up 9 0 9 => i64:-1500655829114791834
;; run: up 9 3 3 => i64:1809489697637015538
;; run: up 9 4 3 => i64:7386325014242031918
;; run: up 9 -1 5 => i64:-4634481421631389359
;; run: up -1 0 3 => trap: null reference
;; run: until_all => i64:7600723212152824553
;; run: until 9 0 9 => i64:3498808068159579090
;; run: until 9 0 10 => i64:-1500655829114791834
;; run: until 9 3 3 => i64:-4461969110886649794
;; run: until 9 4 3 => i64:7386325014242031918
;; run: until 9 -1 5 => i64:-4634481421631389359
;; run: down_all => i64:3503490064482177695
;; run: down 9 8 0 => i64:3366554047307396544
;; run: down 9 9 0 => i64:-3624896656873725081
;; run: down 9 3 3 => i64:2544480544848076488
;; run: down 9 3 4 => i64:-4634481421631389359
;; run: down 9 5 -1 => i64:-4634481421631389359
;; run: down 9 2147483647 0 => i64:-3624896656873725081
;; run: once_all => i64:7600723212152824553
;; run: once 9 0 8 => i64:3498808068159579090
;; run: once 9 0 9 => i64:-7443752627820696267
;; run: once 9 3 3 => i64:1809489697637015538
;; run: once 9 4 3 => i64:-7443752627820696267
;; run: once 9 -1 5 => i64:-7443752627820696267
;; run: near 9 1 7 => i64:6183460148262446381
;; run: near 9 1 8 => i64:5570844884839326672
;; run: near 9 0 5 => i64:-4634481421631389359
;; run: near 9 3 2 => i64:-745443803561687285
;; run: near_down 9 7 1 => i64:-2475192881820500821
;; run: near_down 9 8 1 => i64:-3624896656873725081
;; run: near_down 9 5 0 => i64:-4634481421631389359
;; run: near_down 9 2 3 => i64:-4634481421631389359
;; run: ahead 9 0 7 => i64:5298830750625974923
;; run: ahead 9 0 8 => i64:-8734289426768478115
;; run: ahead 9 -1 4 => i64:-349184747988431272
;; run: ahead 9 -2 4 => i64:-4634481421631389359
;; run: two 9 0 4 => i64:4335179008870410921
;; run: two 9 0 5 => i64:4747809450791889410
;; run: two 9 2 4 => i64:-5608653184769400198
;; run: two 4 0 4 => i64:-2695290351072532671
;; run: two 4 0 3 => i64:-2965183167179990851
;; run: maybe 9 0 8 => i64:3498808068159579090
;; run: maybe 9 0 9 => i64:-1500655829114791834
;; run: maybe 9 0 5 => i64:-6588964324905150849
;; run: maybe -1 0 3 => i64:-3
;; run: maybe -1 0 4 => trap: null reference
;; run: wraps 9 0 0 => i64:6713513134996342660
;; run: wraps 9 0 5 => i64:-4634481421631389359
;; run: wraps 9 3 5 => i64:-4634481421631389359
;; run: floor 9 3 8 => i64:-1788714290987707946
;; run: floor 9 3 9 => i64:-4461969110886649794
;; run: floor 9 2 8 => i64:-7836332896424609738
;; run: floor 9 0 8 => i64:-7836332896424609738
;; run: limit 9 0 5 => i64:4029054872616346111
;; run: limit 9 0 8 => i64:2763921851038094562
;; run: limit 9 4 3 => i64:2763921851038094562
;; run: leave_all => i64:3956612820792494449
;; run: leave 9 0 8 => i64:-4535583012574664734
;; run: leave 9 0 9 => i64:-1500655829114791834
;; run: leave 9 3 3 => i64:8435673686705021406
;; run: leave 9 4 3 => i64:7386325014242031918
;; run: swaps 9 0 4 => i64:-3714881663749630036
;; run: swaps 9 0 5 => i64:7481257843332046582
;; run: swaps 9 2 4 => i64:-2606879273156409320
;; run: swaps 4 0 4 => i64:1733524883488056020
;; run: pinned 9 0 7 => i64:4115263180
;; run: pinned 9 0 8 => i64:179704016
;; run: pinned 9 -2 7 => i64:-9
(module
  (type $i32 (array (mut i32)))
  (func $mix (param $h i64) (param $v i64) (result i64)
    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const 1099511628211)))
    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
  (func $ints (param $n i32) (param $k i32) (result (ref null $i32)) (local $a (ref $i32)) (local $i i32)
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $i32))))
    (local.set $a (array.new_default $i32 (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.mul (i32.add (local.get $i) (local.get $k)) (i32.const 0x9E3779B1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $held (param $a (ref null $i32)) (param $h i64) (result i64) (local $i i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get $i32 (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $up (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "up") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $up (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "up_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $up (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $until (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (if (i32.lt_s (local.get $i) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $i) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "until") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $until (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "until_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $until (local.get $a) (local.get $b) (local.get $lo) (i32.add (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $down (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "down") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $down (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "down_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $down (local.get $a) (local.get $b) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (local.get $lo))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $once (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.ge_u (local.get $c) (array.len (local.get $o))) (then (return (i64.const -7)))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "once") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $once (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "once_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $once (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $near (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.lt_s (i32.add (local.get $c) (i32.const -1)) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (i32.add (local.get $c) (i32.const -1)) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (i32.add (local.get $c) (i32.const -1))))) (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c)))) (if (i32.lt_s (i32.add (local.get $c) (i32.const 1)) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (i32.add (local.get $c) (i32.const 1)) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (i32.add (local.get $c) (i32.const 1)))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "near") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $near (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $near_down (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (if (i32.lt_s (i32.add (local.get $c) (i32.const 1)) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (i32.add (local.get $c) (i32.const 1)) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (i32.add (local.get $c) (i32.const 1))))) (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c)))) (if (i32.lt_s (i32.add (local.get $c) (i32.const -1)) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (i32.add (local.get $c) (i32.const -1)) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (i32.add (local.get $c) (i32.const -1)))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "near_down") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $near_down (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $ahead (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.lt_s (i32.add (local.get $c) (i32.const 1)) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (i32.add (local.get $c) (i32.const 1)) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (i32.add (local.get $c) (i32.const 1)))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "ahead") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $ahead (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $two (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a))) (local.set $p (ref.as_non_null (call $ints (i32.const 5) (i32.const 9))))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c))))
      (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $p))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $p) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "two") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $two (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $maybe (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.eq (i32.xor (local.get $c) (local.get $m)) (i32.const 3)) (then (return (i64.const -3)))) (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $a))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "maybe") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $maybe (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $wraps (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.lt_s (i32.add (local.get $c) (i32.const 2147483647)) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "wraps") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $wraps (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $floor (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.lt_s (local.get $c) (i32.const 3)) (then (return (i64.const -4)))) (if (i32.ge_s (local.get $c) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "floor") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $floor (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $limit (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.ge_s (local.get $c) (i32.sub (array.len (local.get $b)) (i32.const 2))) (then (return (i64.const -5)))) (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (local.get $c)))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "limit") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $limit (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $leave (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a)))
      (block $x (loop $l
      (if (i32.lt_s (local.get $i) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $i) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $i))))
      (br_if $x (i32.eqz (i32.ne (local.get $i) (local.get $m))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "leave") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $leave (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "leave_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $leave (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $swaps (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32) (local $o (ref $i32)) (local $p (ref $i32))
    (local.set $o (ref.as_non_null (local.get $a))) (local.set $p (ref.as_non_null (call $ints (i32.const 5) (i32.const 9))))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.lt_s (local.get $c) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (local.get $c) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (local.get $c))))
      (local.set $a (local.get $o)) (local.set $o (local.get $p)) (local.set $p (ref.as_non_null (local.get $a)))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "swaps") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $swaps (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $pinned (export "pinned") (param $n i32) (param $i i32) (param $m i32) (result i64)
    (local $o (ref $i32)) (local $c i32) (local $s i32)
    (local.set $o (ref.as_non_null (call $ints (local.get $n) (i32.const 77))))
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.lt_s (i32.add (local.get $c) (i32.const 1)) (i32.const 0)) (then (return (i64.const -9)))) (if (i32.ge_s (i32.add (local.get $c) (i32.const 1)) (array.len (local.get $o))) (then (return (i64.extend_i32_s (i32.sub (i32.const -100) (local.get $s)))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $o) (i32.add (local.get $c) (i32.const 1)))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.extend_i32_u (local.get $s))))

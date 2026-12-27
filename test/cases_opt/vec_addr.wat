;; Where the accesses of a vectorised loop are (opt.c v_access_addr,
;; v_goes_with, v_group_rise and the bounds of vectorize_one's guard).  An
;; access's address is a sum that wraps in the memory's index type, and its
;; static offset on top of it, which does not wrap: i - 1 in front of an
;; offset traps for an i of 0, though the two taken for one sum lie inside
;; the memory, where the vector loop read and wrote.  Each function is n
;; rounds of a loop from i up or down; it adds up what it loads, and hashes
;; the memory where it stores.  From test/gen_vec_addr.py, which works out
;; every answer.  Those whose names start with b are of a 64-bit memory.
;;
;;   up* dn*     one access of 1 to 8 bytes, (i - 1) * w or (i - 3) * w and an
;;               offset, up from a sum below 0 or down to one, and not
;;   upst dnst   a store
;;   upp dnp dnp_far copy
;;               from a pointer: just below the end of the 32 bits, inside
;;               the memory, and past its end
;;   next_*      a store at an offset from p and a load from q, one place
;;               ahead of it: each round loads what the one before stored
;;   two_*       two places beside one another, each a sum and an offset of
;;               its own: the low one's sum the least, the high one's, down,
;;               stored; two_over, whose high one's offset is the 32 bits
;;               less 4, at which it traps wherever it is, and two_far, whose
;;               sum and offset come to 2^64 together; and pairs that are
;;               none, of two pointers and of two memories
;;   ways*       two and three ways interleaved, whose first element is the
;;               one that traps
;;   co*         a load at i and a store at i * (2^32 / s + 1), of a counter
;;               that steps by s, 2, 4 or 8: as far a round as one another,
;;               and how far apart is up to where i starts: the store one
;;               element ahead of the load, one behind it, or 1024 bytes on
;;   long* short_34 bshort_66
;;               the index an i64 shifted and wrapped: by 32 or more, which
;;               leaves nothing of it, by itself or beside a shift that does
;;               (*_two), and amounts past the type's width
;;   dead*       loads nothing reads, past the memory's end in the first
;;               rounds alone, which the vector loop runs: their trap stays,
;;               of one place, of three ways, and of one way of two
;;   pairs_* one_then_pairs threes_* fours_*
;;               accesses of one base that move at different speeds and lie
;;               beside one another where the loop starts: a[2i], a[2i + 1]
;;               and a[i + 2] are no three places of one vector
;;
;; stats -O2 a64: vectorised=65
;; stats -O2 -fno-fold a64: vectorised=65
;; flags: -O2 -fexact-trap
;; flags: -O2 -fno-dce
;; flags: -O2 -fno-fold
;;
;; run: up1 0 0 70 => trap: out of bounds memory access
;; run: up1 0 1 70 => i64:11000
;; run: dn1 0 70 69 => trap: out of bounds memory access
;; run: dn1 0 70 68 => i64:8466
;; run: up2 0 0 70 => trap: out of bounds memory access
;; run: up2 0 1 70 => i64:2239204
;; run: dn2 0 70 69 => trap: out of bounds memory access
;; run: dn2 0 70 68 => i64:2170062
;; run: up4 0 0 70 => trap: out of bounds memory access
;; run: up4 0 1 70 => i64:1675710760
;; run: dn4 0 70 69 => trap: out of bounds memory access
;; run: dn4 0 70 68 => i64:3165955400
;; run: up8 0 0 70 => trap: out of bounds memory access
;; run: up8 0 1 70 => i64:-1628367547486516347
;; run: dn8 0 70 69 => trap: out of bounds memory access
;; run: dn8 0 70 68 => i64:69782544689639866
;; run: upst 0 0 50 => trap: out of bounds memory access
;; run: upst 0 1 50 => i64:-4549007398865780364
;; run: dnst 0 60 61 => trap: out of bounds memory access
;; run: dnst 0 60 60 => i64:-730038276269660130
;; run: upp -8 0 40 => trap: out of bounds memory access
;; run: upp -8 2 40 => i64:4018214300
;; run: upp 800 0 40 => i64:514670446
;; run: upp 130896 0 40 => i64:346237814
;; run: upp 130900 0 40 => trap: out of bounds memory access
;; run: dnp -8 41 41 => trap: out of bounds memory access
;; run: dnp -8 41 40 => i64:4018213013
;; run: dnp -8 41 42 => trap: out of bounds memory access
;; run: dnp 800 41 41 => i64:4098069971
;; run: copy -20 0 64 => trap: out of bounds memory access
;; run: copy -20 20 64 => i64:5140294601918664545
;; run: copy 3 0 64 => i64:-942526312734525812
;; run: dnp_far -172 41 40 => trap: out of bounds memory access
;; run: dnp_far -168 41 40 => trap: out of bounds memory access
;; run: dnp_far -160 41 40 => trap: out of bounds memory access
;; run: dnp_far 0 41 40 => i64:3294029183
;; run: next_up 1024 0 48 1276 => i64:-3271683638109003425
;; run: next_up 1024 0 48 1280 => i64:-6379100121593807960
;; run: next_up 1024 0 48 8192 => i64:-887301421957363066
;; run: next_dn 1024 47 48 1284 => i64:-204239988547005301
;; run: next_dn 1024 47 48 1280 => i64:-6379099988449823303
;; run: next_dn 1024 47 48 8192 => i64:-887301288813378409
;; run: two_sums 0 0 33 => trap: out of bounds memory access
;; run: two_sums 0 1 33 => i64:799018570
;; run: two_high 0 0 33 => trap: out of bounds memory access
;; run: two_high 0 1 33 => i64:3611735266
;; run: two_low 0 0 33 => trap: out of bounds memory access
;; run: two_low 0 1 33 => i64:3611735266
;; run: two_down 0 33 34 => trap: out of bounds memory access
;; run: two_down 0 33 33 => i64:3578113274
;; run: two_st 0 0 21 => trap: out of bounds memory access
;; run: two_st 0 1 21 => i64:-5310066958687688298
;; run: two_over 0 1 20 => trap: out of bounds memory access
;; run: two_ptrs 4096 0 41 12288 => i64:1072008691
;; run: two_ptrs 4096 0 41 4096 => i64:2588274067
;; run: two_mems 4096 0 41 => i64:762310285
;; run: ways2 0 0 37 => trap: out of bounds memory access
;; run: ways2 0 1 37 => i64:2927447418
;; run: ways2dn 0 37 38 => trap: out of bounds memory access
;; run: ways2dn 0 37 37 => i64:2927446496
;; run: ways3 0 0 37 => trap: out of bounds memory access
;; run: ways3 0 1 37 => i64:3252019767
;; run: ways3dn 0 37 38 => trap: out of bounds memory access
;; run: ways3dn 0 37 37 => i64:3252020909
;; run: co2_ahead 4096 401 50 => i64:3974948885163053224
;; run: co2_ahead_dn 4096 401 50 => i64:3459903468389602285
;; run: co2_behind 4096 401 50 => i64:7376891098786355692
;; run: co2_behind_dn 4096 401 50 => i64:-2703497716027830761
;; run: co2_far 4096 401 50 => i64:-2044484288504635398
;; run: co2_far_dn 4096 401 50 => i64:6575207573857766624
;; run: co4_ahead 4096 401 50 => i64:-375623537327736309
;; run: co4_ahead_dn 4096 401 50 => i64:5284177707093679595
;; run: co4_behind 4096 401 50 => i64:2435136828694073637
;; run: co4_behind_dn 4096 401 50 => i64:1966436822140836597
;; run: co4_far 4096 401 50 => i64:8494709917299627791
;; run: co4_far_dn 4096 401 50 => i64:1661378990077457642
;; run: co8_ahead 4096 401 50 => i64:3841040020327512923
;; run: co8_ahead_dn 4096 401 50 => i64:-4358120152083952847
;; run: co8_behind 4096 401 50 => i64:-1768267417733453843
;; run: co8_behind_dn 4096 401 50 => i64:-7543937007649258903
;; run: co8_far 4096 401 50 => i64:2988817357900607792
;; run: co8_far_dn 4096 401 50 => i64:-6641020886368469147
;; run: dead 130912 41 41 => trap: out of bounds memory access
;; run: dead 130912 40 40 => trap: out of bounds memory access
;; run: dead 130912 39 39 => i64:0
;; run: dead3 130592 40 40 => trap: out of bounds memory access
;; run: dead3 130592 39 39 => i64:47093842
;; run: dead_half 130752 40 40 => trap: out of bounds memory access
;; run: dead_half 130752 39 39 => i64:2367993899
;; run: bup1 0 0 70 => trap: out of bounds memory access
;; run: bup1 0 1 70 => i64:11000
;; run: bdn1 0 70 69 => trap: out of bounds memory access
;; run: bdn1 0 70 68 => i64:8466
;; run: bup2 0 0 70 => trap: out of bounds memory access
;; run: bup2 0 1 70 => i64:2239204
;; run: bdn2 0 70 69 => trap: out of bounds memory access
;; run: bdn2 0 70 68 => i64:2170062
;; run: bup4 0 0 70 => trap: out of bounds memory access
;; run: bup4 0 1 70 => i64:1675710760
;; run: bdn4 0 70 69 => trap: out of bounds memory access
;; run: bdn4 0 70 68 => i64:3165955400
;; run: bup8 0 0 70 => trap: out of bounds memory access
;; run: bup8 0 1 70 => i64:-1628367547486516347
;; run: bdn8 0 70 69 => trap: out of bounds memory access
;; run: bdn8 0 70 68 => i64:69782544689639866
;; run: bupst 0 0 50 => trap: out of bounds memory access
;; run: bupst 0 1 50 => i64:-4549007398865780364
;; run: bdnst 0 60 61 => trap: out of bounds memory access
;; run: bdnst 0 60 60 => i64:-730038276269660130
;; run: bupp -8 0 40 => trap: out of bounds memory access
;; run: bupp -8 2 40 => i64:4018214300
;; run: bupp 800 0 40 => i64:514670446
;; run: bupp 130896 0 40 => i64:346237814
;; run: bupp 130900 0 40 => trap: out of bounds memory access
;; run: bdnp -8 41 41 => trap: out of bounds memory access
;; run: bdnp -8 41 40 => i64:4018213013
;; run: bdnp -8 41 42 => trap: out of bounds memory access
;; run: bdnp 800 41 41 => i64:4098069971
;; run: bcopy -20 0 64 => trap: out of bounds memory access
;; run: bcopy -20 20 64 => i64:5140294601918664545
;; run: bcopy 3 0 64 => i64:-942526312734525812
;; run: bdnp_far -172 41 40 => trap: out of bounds memory access
;; run: bdnp_far -168 41 40 => trap: out of bounds memory access
;; run: bdnp_far -160 41 40 => trap: out of bounds memory access
;; run: bdnp_far 0 41 40 => i64:3294029183
;; run: bnext_up 1024 0 48 1276 => i64:-3271683638109003425
;; run: bnext_up 1024 0 48 1280 => i64:-6379100121593807960
;; run: bnext_up 1024 0 48 8192 => i64:-887301421957363066
;; run: bnext_dn 1024 47 48 1284 => i64:-204240121690991477
;; run: bnext_dn 1024 47 48 1280 => i64:-6379100121593809479
;; run: bnext_dn 1024 47 48 8192 => i64:-887301421957364585
;; run: btwo_sums 0 0 33 => trap: out of bounds memory access
;; run: btwo_sums 0 1 33 => i64:799018570
;; run: btwo_high 0 0 33 => trap: out of bounds memory access
;; run: btwo_high 0 1 33 => i64:3611735266
;; run: btwo_low 0 0 33 => trap: out of bounds memory access
;; run: btwo_low 0 1 33 => i64:3611735266
;; run: btwo_down 0 33 34 => trap: out of bounds memory access
;; run: btwo_down 0 33 33 => i64:3578113274
;; run: btwo_st 0 0 21 => trap: out of bounds memory access
;; run: btwo_st 0 1 21 => i64:-5310066958687688298
;; run: btwo_over 0 1 20 => trap: out of bounds memory access
;; run: btwo_far 0 1 20 => trap: out of bounds memory access
;; run: btwo_ptrs 4096 0 41 12288 => i64:1072008691
;; run: btwo_ptrs 4096 0 41 4096 => i64:2588274067
;; run: bways2 0 0 37 => trap: out of bounds memory access
;; run: bways2 0 1 37 => i64:2927447418
;; run: bways2dn 0 37 38 => trap: out of bounds memory access
;; run: bways2dn 0 37 37 => i64:2927446496
;; run: bways3 0 0 37 => trap: out of bounds memory access
;; run: bways3 0 1 37 => i64:3252019767
;; run: bways3dn 0 37 38 => trap: out of bounds memory access
;; run: bways3dn 0 37 37 => i64:3252020909
;; run: bco4_ahead 4096 401 50 => i64:-375623537327736309
;; run: bco4_ahead_dn 4096 401 50 => i64:5284177707093679595
;; run: bco4_behind 4096 401 50 => i64:2435136828694073637
;; run: bco4_behind_dn 4096 401 50 => i64:1966436822140836597
;; run: bco4_far 4096 401 50 => i64:8494709917299627791
;; run: bco4_far_dn 4096 401 50 => i64:1661378990077457642
;; run: bdead 130912 41 41 => trap: out of bounds memory access
;; run: bdead 130912 40 40 => trap: out of bounds memory access
;; run: bdead 130912 39 39 => i64:0
;; run: bdead3 130592 40 40 => trap: out of bounds memory access
;; run: bdead3 130592 39 39 => i64:47093842
;; run: bdead_half 130752 40 40 => trap: out of bounds memory access
;; run: bdead_half 130752 39 39 => i64:2367993899
;; run: long1 4096 4294967296 50 => i64:133143996576
;; run: long1_two 4096 4294967296 50 => i64:133143990721
;; run: long2 4096 4294967296 50 => i64:133144548000
;; run: long2_two 4096 4294967296 50 => i64:133145552368
;; run: long4 4096 4294967296 50 => i64:133619552928
;; run: long4_two 4096 4294967296 50 => i64:136819328082
;; run: long8 4096 4294967296 50 => i64:6730583459797439136
;; run: long8_two 4096 4294967296 50 => i64:-3746090569176450282
;; run: long_st 4096 4294967296 50 => i64:-7164099892351339232
;; run: long_dn 4096 4294967296 50 => i64:131320966902
;; run: long_two_st 4096 4294967296 50 => i64:9066933025971544436
;; run: long_98 4096 4294967296 50 => i64:133619552928
;; run: long_66 4096 4294967296 50 => i64:136819328082
;; run: short_34 4096 3 50 => i64:2142626411
;; run: bshort_66 4096 3 50 => i64:2142626411
;; run: pairs_and_one 0 0 100 => i64:7510737690880372077
;; run: pairs_and_one_dn 0 100 100 => i64:-2348769200501769026
;; run: pairs_then_one 0 0 100 => i64:1232315680
;; run: pairs_then_one_dn 0 100 100 => i64:1805044830
;; run: one_then_pairs 0 0 100 => trap: out of bounds memory access
;; run: one_then_pairs_dn 0 100 100 => i64:625836822
;; run: threes_and_one 0 0 100 => i64:-4968153333832095353
;; run: threes_and_one_dn 0 100 100 => i64:6349028112288754668
;; run: threes_and_pairs 0 0 100 => i64:1858874180
;; run: threes_and_pairs_dn 0 100 100 => i64:1757815890
;; run: fours_and_one 0 0 100 => trap: out of bounds memory access
;; run: fours_and_one_dn 0 100 100 => i64:3440498721557838159
(module
  (memory $m 2)
  (memory $big i64 2)
  (memory $other 2)
  (func $fill (local $i i32) (local $x i32)
    (loop $l
      (local.set $x (i32.shr_u (i32.mul (local.get $i) (i32.const 0x9E3779B1)) (i32.const 23)))
      (i32.store8 $m (local.get $i) (local.get $x))
      (i32.store8 $big (i64.extend_i32_u (local.get $i)) (local.get $x))
      (i32.store8 $other (local.get $i) (i32.xor (local.get $x) (i32.const 0x5a)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 131072)))))
  (start $fill)
  (func $hash32 (result i64) (local $i i32) (local $h i64)
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load $m (local.get $i))) (i64.const 1099511628211)))
      (local.set $h (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const 131072))))
    (local.get $h))
  (func $hash64 (result i64) (local $i i32) (local $h i64)
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load $big (i64.extend_i32_u (local.get $i)))) (i64.const 1099511628211)))
      (local.set $h (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const 131072))))
    (local.get $h))
  (func (export "up1") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load8_u offset=4096 (i32.add (local.get $i) (i32.const -1)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "dn1") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load8_u offset=4096 (i32.add (local.get $i) (i32.const -3)))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "up2") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load16_u offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const -2)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "dn2") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load16_u offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const -6)))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "up4") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const -4)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "dn4") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const -12)))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "up8") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -8)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "dn8") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -24)))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "upst") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (i32.store offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const -4)) (i32.const 91))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "dnst") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (i32.store16 offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const -2)) (i32.const 91))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "upp") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load offset=16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "dnp") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load offset=16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "copy") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.load8_u offset=40 (i32.add (local.get $p) (local.get $i))))
      (i32.store8 offset=900 (i32.add (local.get $p) (local.get $i)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "dnp_far") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load offset=4096 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "next_up") (param $p i32) (param $i i32) (param $n i32) (param $q i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (i32.store offset=256 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "next_dn") (param $p i32) (param $i i32) (param $n i32) (param $q i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (i32.store offset=256 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "two_sums") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -4)))))
      (local.set $s (i32.add (local.get $s) (i32.load offset=4096 (i32.shl (local.get $i) (i32.const 3)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "two_high") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $s (i32.add (local.get $s) (i32.load offset=8 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -4)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "two_low") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load offset=4 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -4)))))
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 4)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "two_down") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load offset=4104 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -4)))))
      (local.set $s (i32.add (local.get $s) (i32.load offset=4104 (i32.shl (local.get $i) (i32.const 3)))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "two_st") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (i64.store offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 4)) (i32.const -8)) (i64.const 91))
      (i64.store offset=4104 (i32.add (i32.shl (local.get $i) (i32.const 4)) (i32.const -8)) (i64.const 91))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "two_over") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $s (i32.add (local.get $s) (i32.load offset=4294967292 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 8)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "two_ptrs") (param $p i32) (param $i i32) (param $n i32) (param $q i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))))))
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3))) (i32.const 4)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "two_mems") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))))))
      (local.set $s (i32.add (local.get $s) (i32.load $other (i32.add (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 4)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways2") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.load offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -8))) (i32.load offset=4100 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -8)))) (i32.load offset=9000 (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways2dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.load offset=4096 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -8))) (i32.load offset=4100 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const -8)))) (i32.load offset=9000 (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways3") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.add (i32.load offset=4096 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const -12))) (i32.load offset=4100 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const -12)))) (i32.load offset=4104 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const -12)))) (i32.load offset=9000 (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways3dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.add (i32.load offset=4096 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const -12))) (i32.load offset=4100 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const -12)))) (i32.load offset=4104 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const -12)))) (i32.load offset=9000 (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "co2_ahead") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_u (i32.add (local.get $p) (local.get $i))))
      (i32.store16 (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const -2147483647))) (i32.const -2147483646)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 2))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co2_ahead_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_u (i32.add (local.get $p) (local.get $i))))
      (i32.store16 (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const -2147483647))) (i32.const -2147483646)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 2))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co2_behind") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_u (i32.add (local.get $p) (local.get $i))))
      (i32.store16 (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const -2147483647))) (i32.const 2147483646)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 2))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co2_behind_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_u (i32.add (local.get $p) (local.get $i))))
      (i32.store16 (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const -2147483647))) (i32.const 2147483646)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 2))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co2_far") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_u (i32.add (local.get $p) (local.get $i))))
      (i32.store16 (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const -2147483647))) (i32.const -2147482624)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 2))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co2_far_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_u (i32.add (local.get $p) (local.get $i))))
      (i32.store16 (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const -2147483647))) (i32.const -2147482624)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 2))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co4_ahead") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (local.get $i))))
      (i32.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 1073741825))) (i32.const -1073741820)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co4_ahead_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (local.get $i))))
      (i32.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 1073741825))) (i32.const -1073741820)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co4_behind") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (local.get $i))))
      (i32.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 1073741825))) (i32.const -1073741828)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co4_behind_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (local.get $i))))
      (i32.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 1073741825))) (i32.const -1073741828)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co4_far") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (local.get $i))))
      (i32.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 1073741825))) (i32.const -1073740800)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co4_far_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (local.get $i))))
      (i32.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 1073741825))) (i32.const -1073740800)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co8_ahead") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $p) (local.get $i))))
      (i64.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 536870913))) (i32.const -536870904)) (i64.add (local.get $x) (i64.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 8))) (local.get $n))))
    (i64.add (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co8_ahead_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $p) (local.get $i))))
      (i64.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 536870913))) (i32.const -536870904)) (i64.add (local.get $x) (i64.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 8))) (local.get $n))))
    (i64.add (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co8_behind") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $p) (local.get $i))))
      (i64.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 536870913))) (i32.const -536870920)) (i64.add (local.get $x) (i64.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 8))) (local.get $n))))
    (i64.add (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co8_behind_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $p) (local.get $i))))
      (i64.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 536870913))) (i32.const -536870920)) (i64.add (local.get $x) (i64.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 8))) (local.get $n))))
    (i64.add (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co8_far") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $p) (local.get $i))))
      (i64.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 536870913))) (i32.const -536869888)) (i64.add (local.get $x) (i64.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 8))) (local.get $n))))
    (i64.add (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "co8_far_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i32.sub (local.get $i) (i32.mul (local.get $n) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $p) (local.get $i))))
      (i64.store (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 536870913))) (i32.const -536869888)) (i64.add (local.get $x) (i64.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 8))) (local.get $n))))
    (i64.add (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "dead") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (drop (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "dead3") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (drop (i32.load (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 12)))))
      (drop (i32.load (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 12))) (i32.const 4))))
      (drop (i32.load (i32.add (i32.add (local.get $p) (i32.mul (local.get $i) (i32.const 12))) (i32.const 8))))
      (local.set $s (i32.add (local.get $s) (i32.load offset=9000 (i32.shl (local.get $i) (i32.const 2)))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "dead_half") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (drop (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $s (i32.add (local.get $s) (i32.add (i32.load (i32.add (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 4))) (i32.load offset=9000 (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "bup1") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load8_u $big offset=4096 (i64.add (local.get $i) (i64.const -1)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bdn1") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load8_u $big offset=4096 (i64.add (local.get $i) (i64.const -3)))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bup2") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load16_u $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 1)) (i64.const -2)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bdn2") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load16_u $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 1)) (i64.const -6)))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bup4") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 2)) (i64.const -4)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bdn4") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 2)) (i64.const -12)))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bup8") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -8)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (local.get $s) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bdn8") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -24)))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (local.get $s) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bupst") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (i32.store $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 2)) (i64.const -4)) (i32.const 91))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bdnst") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (i32.store16 $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 1)) (i64.const -2)) (i32.const 91))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bupp") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=16 (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 2))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bdnp") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=16 (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 2))))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bcopy") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.load8_u $big offset=40 (i64.add (local.get $p) (local.get $i))))
      (i32.store8 $big offset=900 (i64.add (local.get $p) (local.get $i)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bdnp_far") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=4096 (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 2))))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bnext_up") (param $p i64) (param $i i64) (param $n i64) (param $q i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.load $big (i64.add (local.get $q) (i64.shl (local.get $i) (i64.const 2)))))
      (i32.store $big offset=256 (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 2))) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bnext_dn") (param $p i64) (param $i i64) (param $n i64) (param $q i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.load $big (i64.add (local.get $q) (i64.shl (local.get $i) (i64.const 2)))))
      (i32.store $big offset=256 (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 2))) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "btwo_sums") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -4)))))
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=4096 (i64.shl (local.get $i) (i64.const 3)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "btwo_high") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big (i64.shl (local.get $i) (i64.const 3)))))
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=8 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -4)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "btwo_low") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=4 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -4)))))
      (local.set $s (i32.add (local.get $s) (i32.load $big (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const 4)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "btwo_down") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=4104 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -4)))))
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=4104 (i64.shl (local.get $i) (i64.const 3)))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "btwo_st") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (i64.store $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 4)) (i64.const -8)) (i64.const 91))
      (i64.store $big offset=4104 (i64.add (i64.shl (local.get $i) (i64.const 4)) (i64.const -8)) (i64.const 91))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.add (i64.xor (local.get $s) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "btwo_over") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big (i64.shl (local.get $i) (i64.const 3)))))
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=18446744073709551612 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const 8)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "btwo_far") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big (i64.shl (local.get $i) (i64.const 3)))))
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=13835058055282163716 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const 4611686018427387904)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "btwo_ptrs") (param $p i64) (param $i i64) (param $n i64) (param $q i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 3))))))
      (local.set $s (i32.add (local.get $s) (i32.load $big (i64.add (i64.add (local.get $q) (i64.shl (local.get $i) (i64.const 3))) (i64.const 4)))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bways2") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.load $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -8))) (i32.load $big offset=4100 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -8)))) (i32.load $big offset=9000 (i64.shl (local.get $i) (i64.const 2))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bways2dn") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.load $big offset=4096 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -8))) (i32.load $big offset=4100 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.const -8)))) (i32.load $big offset=9000 (i64.shl (local.get $i) (i64.const 2))))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bways3") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.add (i32.load $big offset=4096 (i64.add (i64.mul (local.get $i) (i64.const 12)) (i64.const -12))) (i32.load $big offset=4100 (i64.add (i64.mul (local.get $i) (i64.const 12)) (i64.const -12)))) (i32.load $big offset=4104 (i64.add (i64.mul (local.get $i) (i64.const 12)) (i64.const -12)))) (i32.load $big offset=9000 (i64.shl (local.get $i) (i64.const 2))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bways3dn") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.add (i32.load $big offset=4096 (i64.add (i64.mul (local.get $i) (i64.const 12)) (i64.const -12))) (i32.load $big offset=4100 (i64.add (i64.mul (local.get $i) (i64.const 12)) (i64.const -12)))) (i32.load $big offset=4104 (i64.add (i64.mul (local.get $i) (i64.const 12)) (i64.const -12)))) (i32.load $big offset=9000 (i64.shl (local.get $i) (i64.const 2))))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bco4_ahead") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (i64.mul (local.get $n) (i64.const 4))))
    (loop $l
      (local.set $x (i32.load $big (i64.add (local.get $p) (local.get $i))))
      (i32.store $big (i64.add (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 4611686018427387905))) (i64.const -4611686018427387900)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bco4_ahead_dn") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (i64.mul (local.get $n) (i64.const 4))))
    (loop $l
      (local.set $x (i32.load $big (i64.add (local.get $p) (local.get $i))))
      (i32.store $big (i64.add (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 4611686018427387905))) (i64.const -4611686018427387900)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bco4_behind") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (i64.mul (local.get $n) (i64.const 4))))
    (loop $l
      (local.set $x (i32.load $big (i64.add (local.get $p) (local.get $i))))
      (i32.store $big (i64.add (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 4611686018427387905))) (i64.const -4611686018427387908)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bco4_behind_dn") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (i64.mul (local.get $n) (i64.const 4))))
    (loop $l
      (local.set $x (i32.load $big (i64.add (local.get $p) (local.get $i))))
      (i32.store $big (i64.add (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 4611686018427387905))) (i64.const -4611686018427387908)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bco4_far") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (i64.mul (local.get $n) (i64.const 4))))
    (loop $l
      (local.set $x (i32.load $big (i64.add (local.get $p) (local.get $i))))
      (i32.store $big (i64.add (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 4611686018427387905))) (i64.const -4611686018427386880)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bco4_far_dn") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (i64.mul (local.get $n) (i64.const 4))))
    (loop $l
      (local.set $x (i32.load $big (i64.add (local.get $p) (local.get $i))))
      (i32.store $big (i64.add (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 4611686018427387905))) (i64.const -4611686018427386880)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 4))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash64)))
  (func (export "bdead") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (drop (i32.load $big (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 2)))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bdead3") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (drop (i32.load $big (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 12)))))
      (drop (i32.load $big (i64.add (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 12))) (i64.const 4))))
      (drop (i32.load $big (i64.add (i64.add (local.get $p) (i64.mul (local.get $i) (i64.const 12))) (i64.const 8))))
      (local.set $s (i32.add (local.get $s) (i32.load $big offset=9000 (i64.shl (local.get $i) (i64.const 2)))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "bdead_half") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (drop (i32.load $big (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 3)))))
      (local.set $s (i32.add (local.get $s) (i32.add (i32.load $big (i64.add (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 3))) (i64.const 4))) (i32.load $big offset=9000 (i64.shl (local.get $i) (i64.const 2))))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long1") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load8_u (i32.add (local.get $p) (i32.wrap_i64 (i64.shl (local.get $i) (i64.const 32)))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long1_two") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load8_u (i32.add (local.get $p) (i32.wrap_i64 (i64.add (i64.shl (local.get $i) (i64.const 0)) (i64.shl (local.get $i) (i64.const 32))))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long2") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load16_u (i32.add (local.get $p) (i32.wrap_i64 (i64.shl (local.get $i) (i64.const 33)))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long2_two") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load16_u (i32.add (local.get $p) (i32.wrap_i64 (i64.add (i64.shl (local.get $i) (i64.const 1)) (i64.shl (local.get $i) (i64.const 33))))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long4") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (local.get $p) (i32.wrap_i64 (i64.shl (local.get $i) (i64.const 34)))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long4_two") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (local.get $p) (i32.wrap_i64 (i64.add (i64.shl (local.get $i) (i64.const 2)) (i64.shl (local.get $i) (i64.const 34))))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long8") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load (i32.add (local.get $p) (i32.wrap_i64 (i64.shl (local.get $i) (i64.const 35)))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (local.get $s) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long8_two") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i64) (local $x i64)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load (i32.add (local.get $p) (i32.wrap_i64 (i64.add (i64.shl (local.get $i) (i64.const 3)) (i64.shl (local.get $i) (i64.const 35))))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (local.get $s) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long_st") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (i32.store (i32.add (local.get $p) (i32.wrap_i64 (i64.shl (local.get $i) (i64.const 34)))) (i32.const 91))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash32)))
  (func (export "long_dn") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (i32.add (local.get $p) (i32.wrap_i64 (i64.shl (local.get $i) (i64.const 34)))) (i32.const 8)))))
      (br_if $l (i64.ne (local.tee $i (i64.sub (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long_two_st") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (i32.store16 offset=6 (i32.add (local.get $p) (i32.wrap_i64 (i64.add (i64.shl (local.get $i) (i64.const 33)) (i64.shl (local.get $i) (i64.const 1))))) (i32.const 91))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))) (call $hash32)))
  (func (export "long_98") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (local.get $p) (i32.wrap_i64 (i64.shl (local.get $i) (i64.const 98)))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "long_66") (param $p i32) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (local.get $p) (i32.wrap_i64 (i64.shl (local.get $i) (i64.const 66)))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "short_34") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 34))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "bshort_66") (param $p i64) (param $i i64) (param $n i64) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i64.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $big (i64.add (local.get $p) (i64.shl (local.get $i) (i64.const 66))))))
      (br_if $l (i64.ne (local.tee $i (i64.add (local.get $i) (i64.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "pairs_and_one") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.add (i32.add (i32.load8_u offset=10244 (i32.shl (local.get $i) (i32.const 1))) (i32.load8_u offset=10244 (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (i32.load8_u offset=10244 (i32.add (local.get $i) (i32.const 2)))))
      (i32.store8 offset=30000 (local.get $i) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "pairs_and_one_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.add (i32.add (i32.load8_u offset=10244 (i32.shl (local.get $i) (i32.const 1))) (i32.load8_u offset=10244 (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (i32.load8_u offset=10244 (i32.add (local.get $i) (i32.const 2)))))
      (i32.store8 offset=30000 (local.get $i) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "pairs_then_one") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.load offset=10240 (i32.shl (local.get $i) (i32.const 3))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 4)))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 8))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "pairs_then_one_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.load offset=10240 (i32.shl (local.get $i) (i32.const 3))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 4)))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 8))))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "one_then_pairs") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const -4))) (i32.load offset=10240 (i32.shl (local.get $i) (i32.const 3)))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 4))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "one_then_pairs_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const -4))) (i32.load offset=10240 (i32.shl (local.get $i) (i32.const 3)))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 4))))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "threes_and_one") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.add (i32.add (i32.add (i32.load16_u offset=10240 (i32.mul (local.get $i) (i32.const 6))) (i32.load16_u offset=10240 (i32.add (i32.mul (local.get $i) (i32.const 6)) (i32.const 2)))) (i32.load16_u offset=10240 (i32.add (i32.mul (local.get $i) (i32.const 6)) (i32.const 4)))) (i32.load16_u offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 6)))))
      (i32.store16 offset=30000 (i32.shl (local.get $i) (i32.const 1)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "threes_and_one_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.add (i32.add (i32.add (i32.load16_u offset=10240 (i32.mul (local.get $i) (i32.const 6))) (i32.load16_u offset=10240 (i32.add (i32.mul (local.get $i) (i32.const 6)) (i32.const 2)))) (i32.load16_u offset=10240 (i32.add (i32.mul (local.get $i) (i32.const 6)) (i32.const 4)))) (i32.load16_u offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 6)))))
      (i32.store16 offset=30000 (i32.shl (local.get $i) (i32.const 1)) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "threes_and_pairs") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.add (i32.add (i32.add (i32.load offset=10240 (i32.mul (local.get $i) (i32.const 12))) (i32.load offset=10240 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const 4)))) (i32.load offset=10240 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const 8)))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 12)))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 16)))) (i32.load offset=9000 (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "threes_and_pairs_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (i32.add (i32.add (i32.add (i32.load offset=10240 (i32.mul (local.get $i) (i32.const 12))) (i32.load offset=10240 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const 4)))) (i32.load offset=10240 (i32.add (i32.mul (local.get $i) (i32.const 12)) (i32.const 8)))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 12)))) (i32.load offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 3)) (i32.const 16)))) (i32.load offset=9000 (i32.shl (local.get $i) (i32.const 2))))))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "fours_and_one") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.add (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.add (i32.add (i32.add (i32.add (i32.add (i32.load8_u offset=10240 (i32.shl (local.get $i) (i32.const 2))) (i32.load8_u offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (i32.load8_u offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)))) (i32.load8_u offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)))) (i32.load8_u offset=10240 (i32.add (local.get $i) (i32.const 4)))) (i32.load8_u offset=10240 (i32.add (local.get $i) (i32.const -1)))))
      (i32.store8 offset=30000 (local.get $i) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32)))
  (func (export "fours_and_one_dn") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $s i32) (local $x i32)
    (local.set $n (i32.sub (local.get $i) (local.get $n)))
    (loop $l
      (local.set $x (i32.add (i32.add (i32.add (i32.add (i32.add (i32.load8_u offset=10240 (i32.shl (local.get $i) (i32.const 2))) (i32.load8_u offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (i32.load8_u offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)))) (i32.load8_u offset=10240 (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)))) (i32.load8_u offset=10240 (i32.add (local.get $i) (i32.const 4)))) (i32.load8_u offset=10240 (i32.add (local.get $i) (i32.const -1)))))
      (i32.store8 offset=30000 (local.get $i) (i32.add (local.get $x) (i32.const 91)))
      (br_if $l (i32.ne (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (local.get $n))))
    (i64.add (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))) (call $hash32))))

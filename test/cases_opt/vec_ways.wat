;; Vectorised loops over elements two by two, a[2i] and a[2i + 1], beside
;; arrays of one element a round (opt.c vectorize_one).  Each function is n
;; rounds with a at element p and b at element q of its type's numbers, and
;; answers with a hash of the memory.  From test/gen_vec_ways.py, which works
;; out every answer.
;;
;;   o*        a pair's two loads, 0 and 1, and its two stores, s and t, in
;;             every order.  The vectors are all loaded before any is
;;             stored, which is right only if each way is, not the first
;;             alone: o0st1 reads a[2i + 1] after it was stored
;;   late_*    o0st1 for each type of lane, and downwards
;;   two*      two pairs a round, one element of the four read late, and none
;;   if_* un_* a pair stored where an element of b is above 63, or is not: for
;;             some elements, and for none or all of them.  Where nothing is
;;             stored both ways keep what they had, each its own
;;   own*      each way on a condition of its own; half*, one of them on none
;;   sort_* turn
;;             the pair put in order, or changed over where b says
;;   if_two one one_two one_four
;;             two pairs a round; one element, two and four that are no pairs,
;;             the four in two vectors
;;
;; stats -O2: vectorised=35
;; flags: -O2 -fexact-trap
;;
;; run: o01st 0 0 45 => i64:-4122565424966424373
;; run: o01ts 0 0 45 => i64:-4122565424966424373
;; run: o0s1t 0 0 45 => i64:-4122565424966424373
;; run: o0st1 0 0 45 => i64:-3039221326362072604
;; run: o0t1s 0 0 45 => i64:-3039221326362072604
;; run: o0ts1 0 0 45 => i64:-3039221326362072604
;; run: o10st 0 0 45 => i64:-4122565424966424373
;; run: o10ts 0 0 45 => i64:-4122565424966424373
;; run: o1s0t 0 0 45 => i64:-4791202331026986075
;; run: o1st0 0 0 45 => i64:-4791202331026986075
;; run: o1t0s 0 0 45 => i64:-4122565424966424373
;; run: o1ts0 0 0 45 => i64:-4791202331026986075
;; run: os01t 0 0 45 => i64:-4791202331026986075
;; run: os0t1 0 0 45 => i64:9089271331778091089
;; run: os10t 0 0 45 => i64:-4791202331026986075
;; run: os1t0 0 0 45 => i64:-4791202331026986075
;; run: ost01 0 0 45 => i64:9089271331778091089
;; run: ost10 0 0 45 => i64:9089271331778091089
;; run: ot01s 0 0 45 => i64:-3039221326362072604
;; run: ot0s1 0 0 45 => i64:-3039221326362072604
;; run: ot10s 0 0 45 => i64:-3039221326362072604
;; run: ot1s0 0 0 45 => i64:9089271331778091089
;; run: ots01 0 0 45 => i64:9089271331778091089
;; run: ots10 0 0 45 => i64:9089271331778091089
;; run: late_b 0 0 45 => i64:-1614277637982057472
;; run: late_h 0 0 45 => i64:-5266268221154355637
;; run: late_l 0 0 45 => i64:9028677561470498803
;; run: late_f 0 0 45 => i64:6988738816716758547
;; run: late_d 0 0 45 => i64:3465676183725908527
;; run: late_dn 0 0 45 => i64:-4259099683584976501
;; run: late_dn_b 0 0 45 => i64:-1614277637982057472
;; run: two0 0 0 45 => i64:1828090041750972517
;; run: two1 0 0 45 => i64:-3077133304117983410
;; run: two2 0 0 45 => i64:4356753703771051700
;; run: two3 0 0 45 => i64:-787918528719169206
;; run: two 0 0 45 => i64:6316858193756865224
;; run: if_b 0 256 90 => i64:-2718633215746059046
;; run: if_b 0 600 90 => i64:-3663079644767118870
;; run: un_b 0 256 90 => i64:6328339107776420930
;; run: un_b 0 600 90 => i64:-4412836395453536840
;; run: if_h 0 256 90 => i64:-3518521189528026007
;; run: if_h 0 600 90 => i64:-3663079644767118870
;; run: un_h 0 256 90 => i64:180129550078794621
;; run: un_h 0 600 90 => i64:6536425182830870424
;; run: if_w 0 256 90 => i64:-6072417685610707237
;; run: if_w 0 600 90 => i64:-3663079644767118870
;; run: un_w 0 256 90 => i64:-1549404265171039035
;; run: un_w 0 600 90 => i64:-3368762873587101195
;; run: if_l 0 256 90 => i64:-4433514657135296826
;; run: if_l 0 600 90 => i64:-3663079644767118870
;; run: un_l 0 256 90 => i64:5626438034995537944
;; run: un_l 0 600 90 => i64:-6972882091303429040
;; run: if_f 0 256 90 => i64:975559238202905322
;; run: if_f 0 600 90 => i64:-3663079644767118870
;; run: un_f 0 256 90 => i64:-8007610143563112515
;; run: un_f 0 600 90 => i64:7063717883112404606
;; run: if_d 0 256 90 => i64:6226471705480534417
;; run: if_d 0 600 90 => i64:-3663079644767118870
;; run: un_d 0 256 90 => i64:-5894253157730546067
;; run: un_d 0 600 90 => i64:-3658245780590424016
;; run: if_dn_w 0 256 90 => i64:-6072417685610707237
;; run: if_dn_w 0 600 90 => i64:-3663079644767118870
;; run: if_dn_b 0 256 90 => i64:-2718633215746059046
;; run: if_dn_b 0 600 90 => i64:-3663079644767118870
;; run: if_swap 0 256 90 => i64:-2001662163341479838
;; run: if_swap 0 600 90 => i64:-3663079644767118870
;; run: own 0 256 90 => i64:5378152531040948362
;; run: own 0 600 90 => i64:7521245837855314383
;; run: own_un 0 256 90 => i64:5183586050136259142
;; run: own_un 0 600 90 => i64:-2263723937095352749
;; run: half0 0 256 90 => i64:-7966559763902701860
;; run: half0 0 600 90 => i64:-4687869826632968914
;; run: half1 0 256 90 => i64:1987795611414504732
;; run: half1 0 600 90 => i64:7599326537865981448
;; run: sort_b 0 256 90 => i64:-6654943523263397966
;; run: sort_h 0 256 90 => i64:-2641336977325362630
;; run: sort_w 0 256 90 => i64:1916768426777727796
;; run: sort_l 0 256 90 => i64:6376670685148897036
;; run: sort_f 0 256 90 => i64:-2039871768557912903
;; run: sort_d 0 256 90 => i64:8406013288958413031
;; run: turn 0 256 90 => i64:3177038157179097086
;; run: turn 0 600 90 => i64:1469912195982864814
;; run: if_two 0 256 45 => i64:-3687971308516681724
;; run: if_two 0 600 45 => i64:-3663079644767118870
;; run: one 0 256 90 => i64:-3663079644767118870
;; run: one 0 600 90 => i64:-3663079644767118870
;; run: one_two 0 256 45 => i64:-3663079644767118870
;; run: one_two 0 600 45 => i64:-3663079644767118870
;; run: one_four 0 256 22 => i64:-3663079644767118870
;; run: one_four 0 600 22 => i64:-3663079644767118870
(module
  (memory 1)
  (func $fill (local $j i32) (local $v i32)
    (loop $l
      (local.set $v (i32.and (i32.add (i32.mul (local.get $j) (i32.const 37)) (i32.const 11)) (i32.const 127)))
      (i32.store8 (i32.add (i32.const 1024) (i32.shl (local.get $j) (i32.const 0))) (local.get $v))
      (i32.store16 (i32.add (i32.const 2048) (i32.shl (local.get $j) (i32.const 1))) (local.get $v))
      (i32.store (i32.add (i32.const 4096) (i32.shl (local.get $j) (i32.const 2))) (local.get $v))
      (i64.store (i32.add (i32.const 8192) (i32.shl (local.get $j) (i32.const 3))) (i64.extend_i32_u (local.get $v)))
      (f32.store (i32.add (i32.const 16384) (i32.shl (local.get $j) (i32.const 2))) (f32.convert_i32_u (local.get $v)))
      (f64.store (i32.add (i32.const 24576) (i32.shl (local.get $j) (i32.const 3))) (f64.convert_i32_u (local.get $v)))
      (br_if $l (i32.lt_u (local.tee $j (i32.add (local.get $j) (i32.const 1))) (i32.const 512)))))
  (start $fill)
  (func $hash (result i64) (local $i i32) (local $h i64)
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (local.get $i))) (i64.const 1099511628211)))
      (local.set $h (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const 32768))))
    (local.get $h))
  (func (export "o01st") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o01ts") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o0s1t") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o0st1") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o0t1s") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o0ts1") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o10st") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o10ts") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o1s0t") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o1st0") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o1t0s") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "o1ts0") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "os01t") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "os0t1") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "os10t") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "os1t0") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "ost01") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "ost10") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "ot01s") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "ot0s1") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "ot10s") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "ot1s0") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "ots01") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "ots10") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "late_b") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 1024) (i32.mul (local.get $p) (i32.const 1))))
    (local.set $q (i32.add (i32.const 1024) (i32.mul (local.get $q) (i32.const 1))))
    (loop $l
      (local.set $x (i32.load8_u (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1)))))
      (i32.store8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (i32.const 5))
      (i32.store8 offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (i32.const 6))
      (i32.store8 (i32.add (i32.const 1280) (local.get $i)) (local.get $x))
      (local.set $y (i32.load8_u offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1)))))
      (i32.store8 (i32.add (i32.const 1376) (local.get $i)) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "late_h") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 2048) (i32.mul (local.get $p) (i32.const 2))))
    (local.set $q (i32.add (i32.const 2048) (i32.mul (local.get $q) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_s (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))))
      (i32.store16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (i32.const 5))
      (i32.store16 offset=2 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (i32.const 6))
      (i32.store16 (i32.add (i32.const 2560) (i32.shl (local.get $i) (i32.const 1))) (local.get $x))
      (local.set $y (i32.load16_s offset=2 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))))
      (i32.store16 (i32.add (i32.const 2752) (i32.shl (local.get $i) (i32.const 1))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "late_l") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i64) (local $y i64) (local $z i64) (local $w i64)
    (local.set $p (i32.add (i32.const 8192) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 8192) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i64.const 5))
      (i64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i64.const 6))
      (i64.store (i32.add (i32.const 10240) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (local.set $y (i64.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i64.store (i32.add (i32.const 11008) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "late_f") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x f32) (local $y f32) (local $z f32) (local $w f32)
    (local.set $p (i32.add (i32.const 16384) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 16384) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (f32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (f32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (f32.const 5))
      (f32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (f32.const 6))
      (f32.store (i32.add (i32.const 17408) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (local.set $y (f32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (f32.store (i32.add (i32.const 17792) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "late_d") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x f64) (local $y f64) (local $z f64) (local $w f64)
    (local.set $p (i32.add (i32.const 24576) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 24576) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (f64.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (f64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (f64.const 5))
      (f64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (f64.const 6))
      (f64.store (i32.add (i32.const 26624) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (local.set $y (f64.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (f64.store (i32.add (i32.const 27392) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "late_dn") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (local.set $i (i32.sub (local.get $n) (i32.const 1)))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
      (br_if $l (i32.ge_s (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (i32.const 0))))
    (call $hash))
  (func (export "late_dn_b") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 1024) (i32.mul (local.get $p) (i32.const 1))))
    (local.set $q (i32.add (i32.const 1024) (i32.mul (local.get $q) (i32.const 1))))
    (local.set $i (i32.sub (local.get $n) (i32.const 1)))
    (loop $l
      (local.set $x (i32.load8_u (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1)))))
      (i32.store8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (i32.const 5))
      (i32.store8 offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (i32.const 6))
      (i32.store8 (i32.add (i32.const 1280) (local.get $i)) (local.get $x))
      (local.set $y (i32.load8_u offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1)))))
      (i32.store8 (i32.add (i32.const 1376) (local.get $i)) (local.get $y))
      (br_if $l (i32.ge_s (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (i32.const 0))))
    (call $hash))
  (func (export "two0") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $z (i32.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $w (i32.load offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))
      (i32.store offset=4 (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (i32.store offset=4 (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $z))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
      (i32.store offset=4 (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $w))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "two1") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $z (i32.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $w (i32.load offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))
      (i32.store offset=4 (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (i32.store offset=4 (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $z))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
      (i32.store offset=4 (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $w))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "two2") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $w (i32.load offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))
      (i32.store offset=4 (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))
      (local.set $z (i32.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (i32.store offset=4 (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $z))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
      (i32.store offset=4 (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $w))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "two3") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $z (i32.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))
      (i32.store offset=4 (i32.add (i32.const 5888) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))
      (local.set $w (i32.load offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (i32.store offset=4 (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $z))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
      (i32.store offset=4 (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $w))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "two") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $z (i32.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $w (i32.load offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 5))
      (i32.store offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i32.const 6))
      (i32.store (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (i32.store offset=4 (i32.add (i32.const 5120) (i32.shl (local.get $i) (i32.const 3))) (local.get $z))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
      (i32.store offset=4 (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 3))) (local.get $w))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "if_b") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 1024) (i32.mul (local.get $p) (i32.const 1))))
    (local.set $q (i32.add (i32.const 1024) (i32.mul (local.get $q) (i32.const 1))))
    (loop $l
      (local.set $x (i32.load8_u (i32.add (local.get $q) (local.get $i))))
      (if (i32.gt_u (local.get $x) (i32.const 63)) (then
        (i32.store8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (local.get $x))
        (i32.store8 offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (i32.const 9))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "un_b") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 1024) (i32.mul (local.get $p) (i32.const 1))))
    (local.set $q (i32.add (i32.const 1024) (i32.mul (local.get $q) (i32.const 1))))
    (loop $l
      (local.set $x (i32.load8_u (i32.add (local.get $q) (local.get $i))))
      (block $no (br_if $no (i32.gt_u (local.get $x) (i32.const 63)))
        (i32.store8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (local.get $x))
        (i32.store8 offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (i32.const 9)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "if_h") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 2048) (i32.mul (local.get $p) (i32.const 2))))
    (local.set $q (i32.add (i32.const 2048) (i32.mul (local.get $q) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_s (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 1)))))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
        (i32.store16 offset=2 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "un_h") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 2048) (i32.mul (local.get $p) (i32.const 2))))
    (local.set $q (i32.add (i32.const 2048) (i32.mul (local.get $q) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_s (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 1)))))
      (block $no (br_if $no (i32.gt_s (local.get $x) (i32.const 63)))
        (i32.store16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))
        (i32.store16 offset=2 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "if_w") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
        (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "un_w") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (block $no (br_if $no (i32.gt_s (local.get $x) (i32.const 63)))
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
        (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "if_l") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i64) (local $y i64) (local $z i64) (local $w i64)
    (local.set $p (i32.add (i32.const 8192) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 8192) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (if (i64.gt_s (local.get $x) (i64.const 63)) (then
        (i64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $x))
        (i64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i64.const 9))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "un_l") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i64) (local $y i64) (local $z i64) (local $w i64)
    (local.set $p (i32.add (i32.const 8192) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 8192) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (block $no (br_if $no (i64.gt_s (local.get $x) (i64.const 63)))
        (i64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $x))
        (i64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (i64.const 9)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "if_f") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x f32) (local $y f32) (local $z f32) (local $w f32)
    (local.set $p (i32.add (i32.const 16384) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 16384) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (f32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (if (f32.gt (local.get $x) (f32.const 63)) (then
        (f32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
        (f32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (f32.const 9))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "un_f") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x f32) (local $y f32) (local $z f32) (local $w f32)
    (local.set $p (i32.add (i32.const 16384) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 16384) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (f32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (block $no (br_if $no (f32.gt (local.get $x) (f32.const 63)))
        (f32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
        (f32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (f32.const 9)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "if_d") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x f64) (local $y f64) (local $z f64) (local $w f64)
    (local.set $p (i32.add (i32.const 24576) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 24576) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (f64.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (if (f64.gt (local.get $x) (f64.const 63)) (then
        (f64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $x))
        (f64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (f64.const 9))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "un_d") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x f64) (local $y f64) (local $z f64) (local $w f64)
    (local.set $p (i32.add (i32.const 24576) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 24576) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (f64.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (block $no (br_if $no (f64.gt (local.get $x) (f64.const 63)))
        (f64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $x))
        (f64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (f64.const 9)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "if_dn_w") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (local.set $i (i32.sub (local.get $n) (i32.const 1)))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
        (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))))
      (br_if $l (i32.ge_s (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (i32.const 0))))
    (call $hash))
  (func (export "if_dn_b") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 1024) (i32.mul (local.get $p) (i32.const 1))))
    (local.set $q (i32.add (i32.const 1024) (i32.mul (local.get $q) (i32.const 1))))
    (local.set $i (i32.sub (local.get $n) (i32.const 1)))
    (loop $l
      (local.set $x (i32.load8_u (i32.add (local.get $q) (local.get $i))))
      (if (i32.gt_u (local.get $x) (i32.const 63)) (then
        (i32.store8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (local.get $x))
        (i32.store8 offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (i32.const 9))))
      (br_if $l (i32.ge_s (local.tee $i (i32.sub (local.get $i) (i32.const 1))) (i32.const 0))))
    (call $hash))
  (func (export "if_swap") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (i32.const 9))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "own") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (local.set $y (i32.load (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2)))))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))))
      (if (i32.lt_s (local.get $y) (i32.const 96)) (then
        (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "own_un") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 2048) (i32.mul (local.get $p) (i32.const 2))))
    (local.set $q (i32.add (i32.const 2048) (i32.mul (local.get $q) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_s (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 1)))))
      (local.set $y (i32.load16_s (i32.add (i32.const 2752) (i32.shl (local.get $i) (i32.const 1)))))
      (block $no (br_if $no (i32.gt_s (local.get $x) (i32.const 63)))
        (i32.store16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (local.get $x)))
      (block $no (br_if $no (i32.lt_s (local.get $y) (i32.const 32)))
        (i32.store16 offset=2 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (i32.const 9)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "half0") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "half1") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "sort_b") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 1024) (i32.mul (local.get $p) (i32.const 1))))
    (local.set $q (i32.add (i32.const 1024) (i32.mul (local.get $q) (i32.const 1))))
    (loop $l
      (local.set $x (i32.load8_u (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1)))))
      (local.set $y (i32.load8_u offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1)))))
      (local.set $z (i32.load8_u (i32.add (local.get $q) (local.get $i))))
      (i32.store8 (i32.add (i32.const 1376) (local.get $i)) (local.get $z))
      (if (i32.gt_u (local.get $x) (local.get $y)) (then
        (i32.store8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (local.get $y))
        (i32.store8 offset=1 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "sort_h") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 2048) (i32.mul (local.get $p) (i32.const 2))))
    (local.set $q (i32.add (i32.const 2048) (i32.mul (local.get $q) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_s (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))))
      (local.set $y (i32.load16_s offset=2 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))))
      (local.set $z (i32.load16_s (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 1)))))
      (i32.store16 (i32.add (i32.const 2752) (i32.shl (local.get $i) (i32.const 1))) (local.get $z))
      (if (i32.gt_s (local.get $x) (local.get $y)) (then
        (i32.store16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))
        (i32.store16 offset=2 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "sort_w") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $z (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (i32.store (i32.add (i32.const 5504) (i32.shl (local.get $i) (i32.const 2))) (local.get $z))
      (if (i32.gt_s (local.get $x) (local.get $y)) (then
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
        (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "sort_l") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i64) (local $y i64) (local $z i64) (local $w i64)
    (local.set $p (i32.add (i32.const 8192) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 8192) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $y (i64.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $z (i64.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (i64.store (i32.add (i32.const 11008) (i32.shl (local.get $i) (i32.const 3))) (local.get $z))
      (if (i64.gt_s (local.get $x) (local.get $y)) (then
        (i64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $y))
        (i64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "sort_f") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x f32) (local $y f32) (local $z f32) (local $w f32)
    (local.set $p (i32.add (i32.const 16384) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 16384) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (f32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (f32.load offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $z (f32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (f32.store (i32.add (i32.const 17792) (i32.shl (local.get $i) (i32.const 2))) (local.get $z))
      (if (f32.gt (local.get $x) (local.get $y)) (then
        (f32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $y))
        (f32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 3))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "sort_d") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x f64) (local $y f64) (local $z f64) (local $w f64)
    (local.set $p (i32.add (i32.const 24576) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 24576) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (f64.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $y (f64.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $z (f64.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (f64.store (i32.add (i32.const 27392) (i32.shl (local.get $i) (i32.const 3))) (local.get $z))
      (if (f64.gt (local.get $x) (local.get $y)) (then
        (f64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $y))
        (f64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "turn") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i64) (local $y i64) (local $z i64) (local $w i64)
    (local.set $p (i32.add (i32.const 8192) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 8192) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i64.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (local.set $z (i64.load offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4)))))
      (block $no (br_if $no (i64.gt_s (local.get $x) (i64.const 63)))
        (i64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $z))
        (i64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $y)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "if_two") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (local.set $y (i32.load offset=4 (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 3)))))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $x))
        (i32.store offset=4 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $x))))
      (if (i32.gt_s (local.get $y) (i32.const 63)) (then
        (i32.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $y))
        (i32.store offset=12 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 4))) (local.get $y))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "one") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 4096) (i32.mul (local.get $p) (i32.const 4))))
    (local.set $q (i32.add (i32.const 4096) (i32.mul (local.get $q) (i32.const 4))))
    (loop $l
      (local.set $x (i32.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "one_two") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i32) (local $y i32) (local $z i32) (local $w i32)
    (local.set $p (i32.add (i32.const 2048) (i32.mul (local.get $p) (i32.const 2))))
    (local.set $q (i32.add (i32.const 2048) (i32.mul (local.get $q) (i32.const 2))))
    (loop $l
      (local.set $x (i32.load16_s (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (local.set $y (i32.load16_s offset=2 (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 2)))))
      (if (i32.gt_s (local.get $x) (i32.const 63)) (then
        (i32.store16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (local.get $x))))
      (if (i32.gt_s (local.get $y) (i32.const 63)) (then
        (i32.store16 offset=2 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2))) (local.get $y))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash))
  (func (export "one_four") (param $p i32) (param $q i32) (param $n i32) (result i64)
    (local $i i32) (local $x i64) (local $y i64) (local $z i64) (local $w i64)
    (local.set $p (i32.add (i32.const 8192) (i32.mul (local.get $p) (i32.const 8))))
    (local.set $q (i32.add (i32.const 8192) (i32.mul (local.get $q) (i32.const 8))))
    (loop $l
      (local.set $x (i64.load (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 5)))))
      (local.set $y (i64.load offset=8 (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 5)))))
      (local.set $z (i64.load offset=16 (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 5)))))
      (local.set $w (i64.load offset=24 (i32.add (local.get $q) (i32.shl (local.get $i) (i32.const 5)))))
      (if (i64.gt_s (local.get $x) (i64.const 63)) (then
        (i64.store (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 5))) (local.get $x))))
      (if (i64.gt_s (local.get $y) (i64.const 63)) (then
        (i64.store offset=8 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 5))) (local.get $y))))
      (if (i64.gt_s (local.get $z) (i64.const 63)) (then
        (i64.store offset=16 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 5))) (local.get $z))))
      (if (i64.gt_s (local.get $w) (i64.const 63)) (then
        (i64.store offset=24 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 5))) (local.get $w))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $hash)))

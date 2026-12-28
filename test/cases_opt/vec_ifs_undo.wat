;; Loops that opt.c's v_shape writes without their ifs and vectorize_one turns
;; down, which get their own shape back.
;;
;;   row         a row of ifs of which none is one operation of what both its
;;               ways start from: each is asked once, though both ways of each
;;               lead to the one before it
;;   within      an if within an if within an if, the innermost a select: moved
;;               into the block around it, and an operation of the sum there
;;   multiplier  a constant of the loop that is read past it, which has gone
;;               ahead of the loop by the time that is turned down
;;   many        loops that are vectorised beside loops that are not: each is
;;               looked at once, and as no block goes with the ifs of either,
;;               the order after each is made from the last
;;
;; That each instruction is in one block, the one it says, is what
;; WARMC_VERIFY_SSA asks; WARMC_VERIFY_GATES makes each order anew and compares.
;;
;; stats -O2: vectorised=4 loops_shaped=8 spliced_orders=4 ways_asked=33
;; flags: WARMC_VERIFY_GATES=1 -O2
;;
;; run: row 1 0 => i32:0
;; run: row 7 -5 => i32:-714328110
;; run: row 40 536870912 => i32:136851735
;; run: row 101 -1073741824 => i32:364624086
;; run: within 1 0 => i32:0
;; run: within 7 -5 => i32:0
;; run: within 40 536870912 => i32:1487506932
;; run: within 101 -1073741824 => i32:-2125095696
;; run: multiplier 1 0 => i32:37
;; run: multiplier 7 -5 => i32:-1899426494
;; run: multiplier 40 536870912 => i32:198377827
;; run: multiplier 101 -1073741824 => i32:-149971746
;; run: many 1 0 => i32:-1005661646
;; run: many 7 -5 => i32:1291878766
;; run: many 40 536870912 => i32:1764390008
;; run: many 101 -1073741824 => i32:-2117266987
(module
  (memory 1)
  (func $fill (local $i i32)
    (loop $l
      (i32.store offset=1024 (local.get $i) (i32.mul (i32.add (local.get $i) (i32.const 77)) (i32.const 0x9E3779B1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 4))) (i32.const 6144)))))
  (start $fill)
  (func (export "row") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $v i32) (local $s i32)
    (loop $l
      (local.set $v (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 1))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const -939524096))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 4))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const -805306368))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 7))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const -671088640))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 10))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const -536870912))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 13))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const -402653184))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 16))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const -268435456))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 19))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const -134217728))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 22))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const 0))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 25))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const 134217728))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 28))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const 268435456))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 31))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const 402653184))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 34))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const 536870912))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 37))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const 671088640))))
      (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 40))) (i32.xor (local.get $s) (local.get $v)) (i32.gt_s (local.get $v) (i32.const 805306368))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s))
  (func (export "within") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $v i32) (local $w i32) (local $s i32)
    (loop $l
      (local.set $v (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))))
      (local.set $w (i32.load offset=4096 (i32.shl (local.get $i) (i32.const 2))))
      (if (i32.gt_s (local.get $v) (local.get $k)) (then
        (if (i32.lt_s (local.get $w) (local.get $k)) (then
          (local.set $s (select (i32.add (local.get $s) (i32.xor (local.get $v) (i32.const 5))) (local.get $s) (i32.lt_u (local.get $w) (local.get $v))))))))
      (i32.store offset=8192 (i32.shl (local.get $i) (i32.const 2)) (i32.rotl (local.get $v) (local.get $v)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s))
  (func (export "multiplier") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $v i32) (local $s i32)
    (loop $l
      (local.set $v (i32.mul (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))) (i32.const 37)))
      (if (i32.gt_s (local.get $v) (local.get $k)) (then (local.set $s (i32.add (local.get $s) (local.get $v)))))
      (i32.store offset=8192 (i32.shl (local.get $i) (i32.const 2)) (i32.rotl (local.get $v) (local.get $v)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.xor (local.get $s) (i32.const 37)))
  (func (export "many") (param $n i32) (param $k i32) (result i32) (local $i i32) (local $v i32) (local $w i32) (local $s i32)
    (local.set $i (i32.const 0))
    (loop $a
      (local.set $v (i32.add (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))) (i32.const 291)))
      (if (i32.gt_s (local.get $v) (local.get $k)) (then (local.set $s (i32.add (local.get $s) (i32.const 1)))))
      (local.set $w (i32.add (local.get $w) (i32.div_u (local.get $v) (local.get $n))))
      (br_if $a (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $b
      (local.set $v (i32.add (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))) (i32.const 490)))
      (if (i32.gt_s (local.get $v) (local.get $k)) (then (local.set $s (i32.add (local.get $s) (i32.const 1)))))
      
      (br_if $b (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $c
      (local.set $v (i32.add (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))) (i32.const 297)))
      (if (i32.gt_s (local.get $v) (local.get $k)) (then (local.set $s (i32.add (local.get $s) (i32.const 1)))))
      (local.set $w (i32.add (local.get $w) (i32.div_u (local.get $v) (local.get $n))))
      (br_if $c (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $d
      (local.set $v (i32.add (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))) (i32.const 500)))
      (if (i32.gt_s (local.get $v) (local.get $k)) (then (local.set $s (i32.add (local.get $s) (i32.const 1)))))
      
      (br_if $d (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $e
      (local.set $v (i32.add (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))) (i32.const 303)))
      (if (i32.gt_s (local.get $v) (local.get $k)) (then (local.set $s (i32.add (local.get $s) (i32.const 1)))))
      (local.set $w (i32.add (local.get $w) (i32.div_u (local.get $v) (local.get $n))))
      (br_if $e (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $f
      (local.set $v (i32.add (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))) (i32.const 510)))
      (if (i32.gt_s (local.get $v) (local.get $k)) (then (local.set $s (i32.add (local.get $s) (i32.const 1)))))
      
      (br_if $f (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.add (local.get $w) (local.get $s))))

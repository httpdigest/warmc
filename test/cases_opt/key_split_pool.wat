;; opt.c pass_key_split: the copy made for a value reads it as a constant,
;; made at the head of the copy when the first instruction that reads it is
;; come to.  That moves the instruction on by one place, and what is left to
;; look at are its own arguments, not as many as the instruction now in its
;; place has: here clz's one, and not the five of the array.copy ahead of it.
;; Behind clz's lie the next instruction's, or, where the array that holds
;; them all is full, what was made right after it: the list of the
;; function's own parameters, the first of them x, the value split on.
;;
;; The array starts out with an entry for each byte of the function, and f0
;; to f27 are the same but for as many nops: when the copy is made, in some
;; of them it is full to within three entries, and in the others there is
;; room left, or it has been made anew, twice as long.  Two copies each, for
;; 3 and for 4.
;;
;; stats -O2: key_splits=56
;;
;; Made by test/gen_keysplit_pool.py, answers included.
;;
;; run: f0 3 5 => i32:38
;; run: f0 4 9 => i32:1029
;; run: f0 0 1 => i32:-1
;; run: f0 5 1 => i32:-1
;; run: f1 3 6 => i32:37
;; run: f1 4 1009 => i32:1029
;; run: f2 3 7 => i32:37
;; run: f2 4 2009 => i32:1029
;; run: f3 3 8 => i32:37
;; run: f3 4 3009 => i32:1029
;; run: f4 3 9 => i32:37
;; run: f4 4 4009 => i32:1029
;; run: f5 3 10 => i32:38
;; run: f5 4 5009 => i32:1029
;; run: f6 3 11 => i32:38
;; run: f6 4 6009 => i32:1029
;; run: f7 3 12 => i32:38
;; run: f7 4 7009 => i32:1029
;; run: f8 3 13 => i32:37
;; run: f8 4 8009 => i32:1029
;; run: f9 3 14 => i32:37
;; run: f9 4 9009 => i32:1029
;; run: f10 3 15 => i32:38
;; run: f10 4 10009 => i32:1029
;; run: f11 3 16 => i32:37
;; run: f11 4 11009 => i32:1029
;; run: f12 3 17 => i32:37
;; run: f12 4 12009 => i32:1029
;; run: f13 3 18 => i32:38
;; run: f13 4 13009 => i32:1030
;; run: f14 3 19 => i32:38
;; run: f14 4 14009 => i32:1029
;; run: f15 3 20 => i32:38
;; run: f15 4 15009 => i32:1029
;; run: f16 3 21 => i32:38
;; run: f16 4 16009 => i32:1029
;; run: f17 3 22 => i32:37
;; run: f17 4 17009 => i32:1029
;; run: f18 3 23 => i32:37
;; run: f18 4 18009 => i32:1029
;; run: f19 3 24 => i32:38
;; run: f19 4 19009 => i32:1029
;; run: f20 3 25 => i32:37
;; run: f20 4 20009 => i32:1029
;; run: f21 3 26 => i32:37
;; run: f21 4 21009 => i32:1030
;; run: f22 3 27 => i32:38
;; run: f22 4 22009 => i32:1029
;; run: f23 3 28 => i32:38
;; run: f23 4 23009 => i32:1029
;; run: f24 3 29 => i32:38
;; run: f24 4 24009 => i32:1029
;; run: f25 3 30 => i32:38
;; run: f25 4 25009 => i32:1029
;; run: f26 3 31 => i32:38
;; run: f26 4 26009 => i32:1029
;; run: f27 3 32 => i32:38
;; run: f27 4 27009 => i32:1029
(module
  (type $a (array (mut i32)))
  (global $arr (mut (ref $a)) (array.new $a (i32.const 7) (i32.const 64)))
  (func $mix (param i32) (result i32)
    (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (i32.rotl (i32.xor (local.get 0) (i32.const 77)) (local.get 0)) (i32.const 78)) (local.get 0)) (i32.const 79)) (local.get 0)) (i32.const 80)) (local.get 0)) (i32.const 81)) (local.get 0)) (i32.const 82)) (local.get 0)) (i32.const 83)) (local.get 0)) (i32.const 84)) (local.get 0)) (i32.const 85)) (local.get 0)) (i32.const 86)) (local.get 0)) (i32.const 87)) (local.get 0)) (i32.const 88)) (local.get 0)))
  (func $count (param i32) (result i32)
    (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (i32.popcnt (i32.ctz (local.get 0))))))))))))))))))))))))
  (func (export "f0") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f1") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f2") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f3") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f4") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f5") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f6") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f7") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f8") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f9") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f10") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f11") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f12") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f13") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f14") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f15") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f16") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f17") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f18") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f19") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f20") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f21") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f22") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f23") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f24") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f25") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f26") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
  (func (export "f27") (param $x i32) (param $y i32) (result i32)
    (local $t i32) (local $u i32)
    (local.set $y (call $count (call $mix (call $mix (local.get $y)))))
    (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop) (nop)
    (block $s
      (block $four
        (block $other (br_table $other $other $other $s $four $other (local.get $x)))
        (return (i32.const -1)))
      (local.set $u (i32.const 4)))
    (array.copy $a $a (global.get $arr) (i32.const 0) (global.get $arr) (i32.const 8) (i32.const 5))
    (local.set $t (i32.clz (local.get $x)))
    (block $m0 (block $y0 (br_table $m0 $m0 $m0 $y0 $m0 $m0 (local.get $x))) (local.set $u (i32.const 100)))
    (block $m1 (block $y1 (br_table $m1 $m1 $m1 $m1 $y1 $m1 (local.get $x))) (local.set $u (i32.const 1000)))
    (block $m2 (block $y2 (br_table $m2 $m2 $m2 $y2 $m2 $m2 (local.get $x))) (local.set $u (i32.const 7)))
    (i32.add (local.get $y) (i32.add (local.get $t) (local.get $u))))
)

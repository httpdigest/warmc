;; A loop's guard moved before it (loop_hoist, opt.c) in a function that
;; catches: a throw is built as the throw and a trap, but where a handler of
;; the function's own catches it the way runs on, with what the loop has.
;; The handlers keep the exception: a throw to one that does not is a jump
;; before the pass looks (pass_local_throw).
;;
;;   caught   a guard that throws to a handler which reads the loop's counter
;;            after: there is none before the loop, and the guard stays
;;   caughtn  the same with the throw the branch's other side
;;   caught2  the handler entered from ahead of the loop too, the counter
;;            handed to it as a parameter
;;   caughti  the counter the exception's own value as well
;;   jumped   caught without the exception kept: a way out like any other
;;   leaves   the throw caught by the caller alone, in a function with a
;;            handler of another call's: nothing here runs on from it, and the
;;            guard goes, its compare with it
;;   leavesi  leaves with the counter thrown: before the loop it is what the
;;            loop starts with
;;   leavest  leavesi with a table of ways in the loop, of which unswitching
;;            makes no copy for either way of the guard (pass_unswitch)
;;   thrown   a guard that traps, and behind it a throw caught in the loop:
;;            the guard goes, and what is left of its block is one with the
;;            throw's, whose way to the handler goes with it
;;   called   the same with a call that throws what is odd
;;
;; loop: leaves \scmp\s+w\d+, #0x3\b=0
;; loop: leavesi \scmp\s+w\d+, #0x3\b=0
;; loop: leavest \scmp\s+w\d+, #0x4d\b=0
;; loop: thrown \scmp\s+w\d+, #0x3\b=0
;; loop: called \scmp\s+w\d+, #0x3\b=0
;;
;; run: caught 5 9 => i32:505
;; run: caught 5 4 => i32:505
;; run: caught 5 3 => i32:0
;; run: caught 1 4 => i32:105
;; run: caught -1 4 => i32:-95
;; run: caught -1 -9 => i32:-200
;; run: caught 0 3 => i32:-100
;; run: caught 0 2147483647 => i32:5
;; run: caught 2 -2147483648 => i32:0
;; run: caughtn 5 9 => i32:506
;; run: caughtn 5 4 => i32:506
;; run: caughtn 5 3 => i32:0
;; run: caughtn 1 4 => i32:106
;; run: caughtn -1 4 => i32:-94
;; run: caughtn -1 -9 => i32:-200
;; run: caughtn 0 3 => i32:-100
;; run: caughtn 0 2147483647 => i32:6
;; run: caughtn 2 -2147483648 => i32:0
;; run: caught2 5 9 => i32:505
;; run: caught2 5 4 => i32:505
;; run: caught2 5 3 => i32:0
;; run: caught2 1 4 => i32:105
;; run: caught2 -1 4 => i32:-95
;; run: caught2 -1 -9 => i32:-200
;; run: caught2 0 3 => i32:4007
;; run: caught2 0 2147483647 => i32:4007
;; run: caught2 2 -2147483648 => i32:0
;; run: caughti 5 9 => i32:505
;; run: caughti 5 4 => i32:505
;; run: caughti 5 3 => i32:0
;; run: caughti 1 4 => i32:101
;; run: caughti -1 4 => i32:-101
;; run: caughti -1 -9 => i32:-200
;; run: caughti 0 3 => i32:-100
;; run: caughti 0 2147483647 => i32:0
;; run: caughti 2 -2147483648 => i32:0
;; run: jumped 5 9 => i32:505
;; run: jumped 5 4 => i32:505
;; run: jumped 5 3 => i32:0
;; run: jumped 1 4 => i32:105
;; run: jumped -1 4 => i32:-95
;; run: jumped -1 -9 => i32:-200
;; run: jumped 0 3 => i32:-100
;; run: jumped 0 2147483647 => i32:5
;; run: jumped 2 -2147483648 => i32:0
;; run: leaves 5 9 => i32:-1005
;; run: leaves 5 4 => i32:-1005
;; run: leaves 5 3 => i32:8
;; run: leaves 1 4 => i32:-1005
;; run: leaves -1 4 => i32:-1005
;; run: leaves -1 -9 => i32:8
;; run: leaves 0 3 => i32:8
;; run: leaves 0 2147483647 => i32:-1005
;; run: leaves 2 -2147483648 => i32:8
;; run: leaves 9 3 => i32:18
;; run: leaves 12 3 => i32:12
;; run: leaves 15 -1 => i32:30
;; run: leavesi 5 9 => i32:-1007
;; run: leavesi 5 4 => i32:-1007
;; run: leavesi 5 3 => i32:8
;; run: leavesi 1 4 => i32:-1007
;; run: leavesi -1 4 => i32:-1007
;; run: leavesi -1 -9 => i32:8
;; run: leavesi 0 3 => i32:8
;; run: leavesi 0 2147483647 => i32:-1007
;; run: leavesi 2 -2147483648 => i32:8
;; run: leavesi 9 3 => i32:18
;; run: leavesi 12 3 => i32:12
;; run: leavesi 15 -1 => i32:30
;; run: leavest 5 99 => i32:-1007
;; run: leavest 5 78 => i32:-1007
;; run: leavest 5 77 => i32:8
;; run: leavest 14 77 => i32:572
;; run: leavest 15 -78 => i32:585
;; run: thrown 1 3 => i32:10
;; run: thrown 4 1 => i32:46
;; run: thrown 0 -5 => i32:10
;; run: thrown 7 3 => i32:91
;; run: thrown 2 4 => trap: unreachable
;; run: called 1 3 => i32:1001
;; run: called 2 0 => i32:1001
;; run: called 5 -7 => i32:3009
;; run: called 8 3 => i32:4016
;; run: called 3 4 => trap: unreachable
(module
  (type $t2 (func (param i32 i32) (result i32)))
  (type $t1 (func (param i32)))
  (tag $e (param i32))
  (memory 1)
  (data (i32.const 4) "\01\00\00\00\02\00\00\00\03")
  (table 9 funcref)
  (elem (i32.const 0) $leaves $leavesi $odd $leavest)
  ;; the four are called through the table at an index read from memory, which
  ;; keeps them out of line; this one throws what is odd
  (func $odd (type $t1)
    (if (i32.and (local.get 0) (i32.const 1)) (then (throw $e (local.get 0)))))
  (global $last (mut exnref) (ref.null exn))
  (func (export "caught") (param $n i32) (param $k i32) (result i32)
    (local $i i32) (local $r i32)
    (local.set $i (local.get $n))
    (block $out
      (block $h (result i32 exnref)
        (try_table (catch_ref $e $h)
          (loop $l
            (if (i32.gt_s (local.get $k) (i32.const 3)) (then (throw $e (i32.const 5))))
            (local.set $i (i32.sub (local.get $i) (i32.const 1)))
            (br_if $l (i32.gt_s (local.get $i) (i32.const 0)))))
        (br $out))
      (global.set $last)
      (local.set $r))
    (i32.add (i32.mul (local.get $i) (i32.const 100)) (local.get $r)))
  (func (export "caughtn") (param $n i32) (param $k i32) (result i32)
    (local $i i32) (local $r i32)
    (local.set $i (local.get $n))
    (block $out
      (block $h (result i32 exnref)
        (try_table (catch_ref $e $h)
          (loop $l
            (block $on
              (br_if $on (i32.le_s (local.get $k) (i32.const 3)))
              (throw $e (i32.const 6)))
            (local.set $i (i32.sub (local.get $i) (i32.const 1)))
            (br_if $l (i32.gt_s (local.get $i) (i32.const 0)))))
        (br $out))
      (global.set $last)
      (local.set $r))
    (i32.add (i32.mul (local.get $i) (i32.const 100)) (local.get $r)))
  (func (export "caught2") (param $n i32) (param $k i32) (result i32)
    (local $i i32) (local $r i32)
    (local.set $i (local.get $n))
    (block $out
      (block $h (result i32 exnref)
        (try_table (catch_ref $e $h)
          (if (i32.eqz (local.get $n)) (then (local.set $i (i32.const 40)) (throw $e (i32.const 7))))
          (loop $l
            (if (i32.gt_s (local.get $k) (i32.const 3)) (then (throw $e (i32.const 5))))
            (local.set $i (i32.sub (local.get $i) (i32.const 1)))
            (br_if $l (i32.gt_s (local.get $i) (i32.const 0)))))
        (br $out))
      (global.set $last)
      (local.set $r))
    (i32.add (i32.mul (local.get $i) (i32.const 100)) (local.get $r)))
  (func (export "caughti") (param $n i32) (param $k i32) (result i32)
    (local $i i32) (local $r i32)
    (local.set $i (local.get $n))
    (block $out
      (block $h (result i32 exnref)
        (try_table (catch_ref $e $h)
          (loop $l
            (if (i32.gt_s (local.get $k) (i32.const 3)) (then (throw $e (local.get $i))))
            (local.set $i (i32.sub (local.get $i) (i32.const 1)))
            (br_if $l (i32.gt_s (local.get $i) (i32.const 0)))))
        (br $out))
      (global.set $last)
      (local.set $r))
    (i32.add (i32.mul (local.get $i) (i32.const 100)) (local.get $r)))
  (func (export "jumped") (param $n i32) (param $k i32) (result i32)
    (local $i i32) (local $r i32)
    (local.set $i (local.get $n))
    (block $out
      (block $h (result i32)
        (try_table (catch $e $h)
          (loop $l
            (if (i32.gt_s (local.get $k) (i32.const 3)) (then (throw $e (i32.const 5))))
            (local.set $i (i32.sub (local.get $i) (i32.const 1)))
            (br_if $l (i32.gt_s (local.get $i) (i32.const 0)))))
        (br $out))
      (local.set $r))
    (i32.add (i32.mul (local.get $i) (i32.const 100)) (local.get $r)))
  (func $leaves (type $t2) (param $n i32) (param $k i32) (result i32) (local $i i32)
    (local.set $i (i32.const 7))
    (loop $l
      (if (i32.gt_s (local.get $k) (i32.const 3)) (then (throw $e (i32.const 5))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i32.add (local.get $i)
      (block $h (result i32)
        (try_table (catch $e $h)
          (call_indirect (type $t1) (local.get $i) (i32.load (i32.const 8))))
        (i32.const 0))))
  (func (export "leaves") (param $n i32) (param $k i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h)
        (return (call_indirect (type $t2) (local.get $n) (local.get $k) (i32.load (i32.const 0)))))
      (unreachable))
    (local.set $n) (i32.sub (i32.const -1000) (local.get $n)))
  (func $leavesi (type $t2) (param $n i32) (param $k i32) (result i32) (local $i i32)
    (local.set $i (i32.const 7))
    (loop $l
      (if (i32.gt_s (local.get $k) (i32.const 3)) (then (throw $e (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i32.add (local.get $i)
      (block $h (result i32)
        (try_table (catch $e $h)
          (call_indirect (type $t1) (local.get $i) (i32.load (i32.const 8))))
        (i32.const 0))))
  (func (export "leavesi") (param $n i32) (param $k i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h)
        (return (call_indirect (type $t2) (local.get $n) (local.get $k) (i32.load (i32.const 4)))))
      (unreachable))
    (local.set $n) (i32.sub (i32.const -1000) (local.get $n)))
  (func $leavest (type $t2) (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32)
    (local.set $i (i32.const 7))
    (loop $l
      (if (i32.gt_s (local.get $k) (i32.const 77)) (then (throw $e (local.get $i))))
      (block $c
        (block $b
          (block $a
            (br_table $a $b $c $a $b $c (i32.and (local.get $i) (i32.const 7))))
          (local.set $s (i32.add (local.get $s) (i32.const 100)))
          (br $c))
        (local.set $s (i32.sub (i32.shl (local.get $s) (i32.const 1)) (local.get $n))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i32.add (i32.add (local.get $i) (local.get $s))
      (block $h (result i32)
        (try_table (catch $e $h)
          (call_indirect (type $t1) (local.get $i) (i32.load (i32.const 8))))
        (i32.const 0))))
  (func (export "leavest") (param $n i32) (param $k i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h)
        (return (call_indirect (type $t2) (local.get $n) (local.get $k) (i32.load (i32.const 12)))))
      (unreachable))
    (local.set $n) (i32.sub (i32.const -1000) (local.get $n)))
  (func $thrown (export "thrown") (param $n i32) (param $k i32) (result i32)
    (local $i i32) (local $s i32) (local $r i32)
    (loop $l
      (if (i32.gt_s (local.get $k) (i32.const 3)) (then (unreachable)))
      (block $h (result i32 exnref)
        (try_table (catch_ref $e $h) (throw $e (local.get $i)))
        (unreachable))
      (global.set $last)
      (local.set $r)
      (local.set $s (i32.add (local.get $s) (i32.add (local.get $r) (i32.const 10))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (local.get $s))
  (func $called (export "called") (param $n i32) (param $k i32) (result i32)
    (local $s i32) (local $r i32)
    (loop $l
      (if (i32.gt_s (local.get $k) (i32.const 3)) (then (unreachable)))
      (block $next
        (block $h (result i32)
          (try_table (catch $e $h)
            (call_indirect (type $t1) (local.get $n) (i32.load (i32.const 8))))
          (br $next))
        (local.set $r)
        (local.set $s (i32.add (local.get $s) (i32.add (local.get $r) (i32.const 1000)))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))
)

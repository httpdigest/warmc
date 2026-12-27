;; The length of an array that a loop right behind a call reads, where the
;; call has a handler (opt.c pass_bound_lens, bl_place).  Such a call ends
;; its block, and is the loop's way in once the function of the two is
;; inlined into a try: the length goes ahead of the call where the array was
;; there before it, and is not made there where the call returns the array.
;;
;;   given   the call returns the array: the check loads its length
;;   nested  the same, in the inner of two loops: one length a round of the
;;           outer one
;;   kept    an array from before the call
;;   both    the same array read in the handler too, after a call that threw
;;   apart   the call and the loop both in the try: the loop has a block of
;;           its own ahead of it, where the length goes
;;
;; An array of n here holds 0 and, from 1 on, the index before; a loop goes
;; from i down that chain, which no pass can count the rounds of, and sums
;; it.  The call throws p where that is 1000 or more.  Reads past the end
;; trap, also with a handler about.  The counts are of the four functions
;; inlined too, compiled by themselves: with no handler the length goes
;; behind the call, one in each.
;;
;; stats -O2: bound_lens=11 bound_lens_hoisted=8
;;
;; run: given 0 6 5 => i32:10
;; run: given 0 6 1 => i32:0
;; run: given 0 6 6 => trap: out of bounds array access
;; run: given 0 0 0 => trap: out of bounds array access
;; run: given 0 6 -1 => trap: out of bounds array access
;; run: given 1000 6 5 => i32:-1000
;; run: given 1000 6 6 => i32:-1000
;; run: nested 0 6 5 => i32:20
;; run: nested 0 6 6 => trap: out of bounds array access
;; run: nested 1001 6 6 => i32:-1001
;; run: kept 0 6 5 => i32:10
;; run: kept 0 6 6 => trap: out of bounds array access
;; run: kept 1000 6 6 => i32:-1000
;; run: both 0 6 5 => i32:10
;; run: both 1000 6 5 => i32:-10
;; run: both 1000 7 6 => i32:-15
;; run: both 0 6 6 => trap: out of bounds array access
;; run: both 1000 6 6 => trap: out of bounds array access
;; run: apart 0 6 5 => i32:10
;; run: apart 0 6 6 => trap: out of bounds array access
;; run: apart 1000 6 6 => i32:-1000
(module
  (type $a (array (mut i32)))
  (type $make (func (param i32 i32) (result (ref $a))))
  (type $may (func (param i32)))
  (tag $e (param i32))
  (table $makes 2 2 funcref)
  (table $mays 2 2 funcref)
  (elem (table $makes) (i32.const 0) func $make $make)
  (elem (table $mays) (i32.const 0) func $may $may)
  (memory 1)
  (func $may (type $may)
    (if (i32.ge_s (local.get 0) (i32.const 1000)) (then (throw $e (local.get 0)))))
  (func $make (type $make)
    (local $x (ref $a)) (local $i i32)
    (call $may (local.get 0))
    (local.set $x (array.new $a (i32.const 0) (local.get 1)))
    (loop $l
      (if (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get 1))
        (then
          (array.set $a (local.get $x) (local.get $i) (i32.sub (local.get $i) (i32.const 1)))
          (br $l))))
    (local.get $x))

  (func $given (param $p i32) (param $n i32) (param $i i32) (result i32)
    (local $x (ref $a)) (local $s i32)
    (local.set $x (call_indirect $makes (type $make) (local.get $p) (local.get $n) (i32.load (i32.const 40))))
    (loop $l
      (local.set $s (i32.add (local.get $s)
        (local.tee $i (array.get $a (local.get $x) (local.get $i)))))
      (br_if $l (local.get $i)))
    (local.get $s))
  (func $nested (param $p i32) (param $n i32) (param $i i32) (result i32)
    (local $x (ref $a)) (local $s i32) (local $k i32)
    (local.set $x (call_indirect $makes (type $make) (local.get $p) (local.get $n) (i32.load (i32.const 40))))
    (loop $o
      (local.set $k (local.get $i))
      (loop $l
        (local.set $s (i32.add (local.get $s)
          (local.tee $k (array.get $a (local.get $x) (local.get $k)))))
        (br_if $l (local.get $k)))
      (br_if $o (local.tee $i (array.get $a (local.get $x) (local.get $i)))))
    (local.get $s))
  (func $kept (param $p i32) (param $x (ref $a)) (param $i i32) (result i32)
    (local $s i32)
    (call_indirect $mays (type $may) (local.get $p) (i32.load (i32.const 40)))
    (loop $l
      (local.set $s (i32.add (local.get $s)
        (local.tee $i (array.get $a (local.get $x) (local.get $i)))))
      (br_if $l (local.get $i)))
    (local.get $s))
  (func $kept2 (param $p i32) (param $x (ref $a)) (param $i i32) (result i32)
    (local $s i32)
    (call_indirect $mays (type $may) (local.get $p) (i32.load (i32.const 44)))
    (loop $l
      (local.set $s (i32.add (local.get $s)
        (local.tee $i (array.get $a (local.get $x) (local.get $i)))))
      (br_if $l (local.get $i)))
    (local.get $s))

  (func (export "given") (param $p i32) (param $n i32) (param $i i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $given (local.get $p) (local.get $n) (local.get $i))))
      (unreachable))
    (i32.mul (i32.const -1)))
  (func (export "nested") (param $p i32) (param $n i32) (param $i i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $nested (local.get $p) (local.get $n) (local.get $i))))
      (unreachable))
    (i32.mul (i32.const -1)))
  (func (export "kept") (param $p i32) (param $n i32) (param $i i32) (result i32)
    (local $x (ref $a))
    (local.set $x (call_indirect $makes (type $make) (i32.const 0) (local.get $n) (i32.load (i32.const 40))))
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $kept (local.get $p) (local.get $x) (local.get $i))))
      (unreachable))
    (i32.mul (i32.const -1)))
  (func (export "both") (param $p i32) (param $n i32) (param $i i32) (result i32)
    (local $x (ref $a)) (local $s i32)
    (local.set $x (call_indirect $makes (type $make) (i32.const 0) (local.get $n) (i32.load (i32.const 40))))
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $kept2 (local.get $p) (local.get $x) (local.get $i))))
      (unreachable))
    (drop)
    (loop $l
      (local.set $s (i32.sub (local.get $s)
        (local.tee $i (array.get $a (local.get $x) (local.get $i)))))
      (br_if $l (local.get $i)))
    (local.get $s))
  (func (export "apart") (param $p i32) (param $n i32) (param $i i32) (result i32)
    (local $x (ref $a)) (local $s i32)
    (block $h (result i32)
      (try_table (catch $e $h)
        (local.set $x (call_indirect $makes (type $make) (local.get $p) (local.get $n) (i32.load (i32.const 40))))
        (loop $l
          (local.set $s (i32.add (local.get $s)
            (local.tee $i (array.get $a (local.get $x) (local.get $i)))))
          (br_if $l (local.get $i)))
        (return (local.get $s)))
      (unreachable))
    (i32.mul (i32.const -1)))
)

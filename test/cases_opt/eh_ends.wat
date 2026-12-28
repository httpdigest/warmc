;; What a pass puts at the end of a block goes ahead of a call that ends it
;; and has a handler (ir.c ir_emit_at_end).  Such a call is the last of its
;; block: selection gives the handler to the last instruction, so behind
;; anything put there the call had none, and what it threw went uncaught; and
;; ir_verify, where it ran after the pass, refused the module.  In each case
;; here the block over a loop, or the function's entry, ends in such a call.
;;
;; The call goes through a table, so that no level knows it: it returns
;; where k is 0 and throws where k is 1.  A handler answers 7.  The answers
;; worked out by hand.
;;
;;   konst   a constant of two instructions the loop reads, copied over the
;;           loop (codegen.c loop_consts)
;;   once    a class set up at the first call of a loop, its first round
;;           taken out: the zero a local starts from, made at the entry
;;           (opt.c td_repair)
;;   lens    an array's length for the accesses of a loop (opt.c bl_place)
;;   made    the same, the array what the call itself makes: no length of it
;;           ahead of the call
;;   nest    that array read two loops deep: the length made in the outer
;;   fill    a constant that a loop of stores, which vectors replace, shares
;;           with the code behind it (opt.c v_hoist_out_consts)
;;
;; (stats: konst's constant and fill's, the lengths of lens and nest, and the
;; vectors of fill, in the function that has the loop and in the one it is
;; inlined into; made's length in the first alone, whose call has no handler.
;; A loop of once has vectors, too.)
;; stats -O2 a64: loop_consts=4
;; stats -O2: once_looped=1 bound_lens_hoisted=5 vectorised=3
;; run: konst 5 0 => i32:305419904
;; run: konst 5 1 => i32:7
;; run: konst 0 0 => i32:305419896
;; run: once 5 0 => i32:12
;; run: once 5 1 => i32:12
;; run: once 0 0 => i32:8
;; run: lens 9 0 => i32:200
;; run: lens 9 1 => i32:7
;; run: lens 64 0 => trap: out of bounds array access
;; run: made 9 0 => i32:360
;; run: made 9 1 => i32:7
;; run: made 64 0 => trap: out of bounds array access
;; run: nest 3 0 => i32:12
;; run: nest 3 1 => i32:7
;; run: nest 65 0 => trap: out of bounds array access
;; run: fill 100 0 => i32:124691267
;; run: fill 100 1 => i32:7
;; run: fill 3 0 => i32:4938268
;; run: fill 0 0 => i32:2469134
;; run: fill 4 1 => i32:7
(module
  (type $f (func (param i32) (result i32)))
  (type $I (array (mut i32)))
  (type $m (func (param i32) (result (ref $I))))
  (type $init (sub (func)))
  (type $box (struct (field (mut (ref null $f)))))
  (tag $e)
  (memory 1)
  (table $t 4 4 funcref)
  (elem (table $t) (i32.const 0) func $ok $throws $mk $mkthrows)
  (elem declare func $done $setup $add7)
  (global $setups (mut i32) (i32.const 0))
  (global $C (mut (ref null $init)) (ref.func $setup))
  (func $ok (type $f) (local.get 0))
  (func $throws (type $f) (throw $e))
  (func $mk (type $m) (array.new $I (local.get 0) (i32.const 64)))
  (func $mkthrows (type $m) (throw $e))

  ;; s = (s ^ 0x12345678) + i for i = n, n/2, ... to 0
  (func $konst (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32)
    (local.set $i (call_indirect $t (type $f) (local.get $n) (local.get $k)))
    (loop $l
      (local.set $s (i32.add (i32.xor (local.get $s) (i32.const 0x12345678)) (local.get $i)))
      (local.set $i (i32.shr_u (local.get $i) (i32.const 1)))
      (br_if $l (local.get $i)))
    (local.get $s))
  (func (export "konst") (param i32 i32) (result i32)
    (block $h (try_table (catch_all $h) (return (call $konst (local.get 0) (local.get 1)))))
    (i32.const 7))

  (func $done (type $init))
  (func $setup (type $init)
    (global.set $C (ref.func $done))
    (global.set $setups (i32.add (global.get $setups) (i32.const 1))))
  (func $add7 (type $f) (i32.add (local.get 0) (i32.const 7)))
  (func $not99 (param $i i32) (if (i32.eq (local.get $i) (i32.const 99)) (then (throw $e))))
  ;; the setups counted, n times over: one each; and 7
  (func (export "once") (param $n i32) (param $k i32) (result i32)
    (local $i i32) (local $s i32) (local $o (ref null $box))
    (block $h (try_table (catch_all $h) (drop (call_indirect $t (type $f) (i32.const 0) (local.get $k)))))
    (loop $l
      (call_ref $init (global.get $C))
      (block $h (try_table (catch_all $h) (call $not99 (local.get $i))))
      (local.set $s (i32.add (local.get $s) (global.get $setups)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    ;; what is called here is known once the object that holds it is taken
    ;; apart, and inlined then, which has the function verified again
    (local.set $o (struct.new $box (ref.null $f)))
    (struct.set $box 0 (local.get $o) (ref.func $add7))
    (call_ref $f (local.get $s) (struct.get $box 0 (local.get $o))))

  ;; s = 3 s + a[i] for i = n, n/2, ... to 0
  (func $lens (param $n i32) (param $k i32) (param $a (ref $I)) (result i32) (local $i i32) (local $s i32)
    (local.set $i (call_indirect $t (type $f) (local.get $n) (local.get $k)))
    (loop $l
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (array.get $I (local.get $a) (local.get $i))))
      (local.set $i (i32.shr_u (local.get $i) (i32.const 1)))
      (br_if $l (local.get $i)))
    (local.get $s))
  (func (export "lens") (param i32 i32) (result i32) (local $a (ref $I))
    ;; ($mk, which nobody knows: n is not negative)
    (local.set $a (call_indirect $t (type $m) (i32.const 5)
      (i32.add (i32.shr_u (local.get 0) (i32.const 31)) (i32.const 2))))
    (block $h (try_table (catch_all $h) (return (call $lens (local.get 0) (local.get 1) (local.get $a)))))
    (i32.const 7))

  (func $made (param $n i32) (param $k i32) (result i32) (local $i i32) (local $s i32) (local $a (ref $I))
    (local.set $i (local.get $n))
    (local.set $a (call_indirect $t (type $m) (local.get $n) (i32.add (local.get $k) (i32.const 2))))
    (loop $l
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (array.get $I (local.get $a) (local.get $i))))
      (local.set $i (i32.shr_u (local.get $i) (i32.const 1)))
      (br_if $l (local.get $i)))
    (local.get $s))
  (func (export "made") (param i32 i32) (result i32)
    (block $h (try_table (catch_all $h) (return (call $made (local.get 0) (local.get 1)))))
    (i32.const 7))

  ;; the sum of a[j] over j = i - 1 and its halves while they are not 0, over
  ;; i = n, ... to 1
  (func $nest (param $n i32) (param $k i32) (result i32) (local $i i32) (local $j i32) (local $s i32) (local $a (ref $I))
    (local.set $i (local.get $n))
    (local.set $a (call_indirect $t (type $m) (local.get $n) (i32.add (local.get $k) (i32.const 2))))
    (loop $o
      (local.set $j (i32.sub (local.get $i) (i32.const 1)))
      (loop $l
        (local.set $s (i32.add (local.get $s) (array.get $I (local.get $a) (local.get $j))))
        (local.set $j (i32.shr_u (local.get $j) (i32.const 1)))
        (br_if $l (local.get $j)))
      (br_if $o (local.tee $i (i32.sub (local.get $i) (i32.const 1)))))
    (local.get $s))
  (func (export "nest") (param i32 i32) (result i32)
    (block $h (try_table (catch_all $h) (return (call $nest (local.get 0) (local.get 1)))))
    (i32.const 7))

  (func $fill (param $n i32) (param $k i32) (result i32) (local $i i32)
    (drop (call_indirect $t (type $f) (local.get $n) (local.get $k)))
    (loop $l
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (i32.const 1234567))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.add (i32.load (i32.const 0)) (i32.mul (local.get $i) (i32.const 1234567))))
  (func (export "fill") (param i32 i32) (result i32)
    (block $h (try_table (catch_all $h) (return (call $fill (local.get 0) (local.get 1)))))
    (i32.const 7)))

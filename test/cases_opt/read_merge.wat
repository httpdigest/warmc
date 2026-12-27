;; A field read at a merge where one way has read it and the other, a slow one
;; that comes back from a call, has not: read at the end of the slow way too,
;; and the merge given the value (opt.c rle_pre).  Read there, it comes before
;; what stands ahead of it at the merge, so nothing there may trap, or write,
;; unless the object is no null on the slow way.  Of p, 5 and 6 in its fields
;; x and y or null (o = 0), each reads p.x on the way of c = 1 and at the
;; merge, and ahead of it there
;;
;;   first    nothing
;;   pure     a product
;;   typed    a division, p of a type that has no null
;;   known    a division, p.y read ahead of both ways, whose c it is less c
;;   own      a division, p.y read on the slow way itself
;;   both     p.y, which the fast way read too: both made on the slow one
;;
;; and there the read is made on the slow way.  Not where p may be a null and
;; the trap to be told of is another's:
;;
;;   div      a division by d
;;   trunc    a float's conversion, of the bits d
;;   mem      a load from d
;;   elem     an element, the d-th of two
;;   cast     a cast of p to a type without null
;;
;; nor where p.x is read without a check of its own, as what is ahead has told
;; p from null (a third way, which goes only once the compiler has seen that
;; two products are one, has the check gone by the time the merge is of two):
;;
;;   field    p.y
;;   nonnull  a test for null
;;
;; Answers worked out by hand: p.x as each way reads it, what is ahead added,
;; p.x again.  The state a write ahead leaves behind is
;; test/cases_trapstate/read_merge.wat's.
;;
;; stats -O2: gc_loads_pre=7
;;
;; run: first 0 0 => trap: null reference
;; run: first 0 1 => i32:5
;; run: first 1 1 => i32:10
;; run: pure 0 0 => trap: null reference
;; run: pure 1 1 => i32:15
;; run: typed 0 1 0 => trap: integer divide by zero
;; run: typed 0 1 4 => i32:30
;; run: known 6 0 0 => trap: null reference
;; run: known 6 1 0 => trap: integer divide by zero
;; run: known 6 1 4 => i32:30
;; run: known 5 1 4 => i32:35
;; run: own 0 0 0 => trap: null reference
;; run: own 0 1 0 => trap: integer divide by zero
;; run: own 0 1 4 => i32:36
;; run: own 1 1 4 => i32:35
;; run: both 0 0 => trap: null reference
;; run: both 0 1 => i32:11
;; run: both 1 1 => i32:41
;; run: div 0 0 0 => trap: integer divide by zero
;; run: div 1 0 0 => trap: null reference
;; run: div 0 0 4 => trap: null reference
;; run: div 0 1 4 => i32:30
;; run: trunc 0 0 0x7fc00000 => trap: invalid conversion to integer
;; run: trunc 0 0 0x41800000 => trap: null reference
;; run: trunc 1 1 0x41800000 => i32:26
;; run: mem 0 0 65533 => trap: out of bounds memory access
;; run: mem 0 0 65532 => trap: null reference
;; run: mem 0 1 65532 => i32:5
;; run: elem 0 0 2 => trap: out of bounds array access
;; run: elem 0 0 1 => trap: null reference
;; run: elem 0 1 1 => i32:25
;; run: cast 0 0 => trap: cast failure
;; run: cast 1 0 => trap: null reference
;; run: cast 0 1 => i32:5
;; run: field 0 0 => trap: null reference
;; run: field 0 1 => i32:11
;; run: field 1 1 => i32:16
;; run: nonnull 0 0 => trap: null reference
;; run: nonnull 0 1 => i32:5
;; run: nonnull 1 1 => i32:10
(module
  (type $S (struct (field $x (mut i32)) (field $y (mut i32))))
  (type $A (array (mut i32)))
  (memory 1)
  (global $a (ref $A) (array.new_fixed $A 2 (i32.const 10) (i32.const 20)))
  (global $h (mut i32) (i32.const 0))
  (global $p (mut (ref null $S)) (ref.null $S))
  (func $cold (global.set $h (i32.add (global.get $h) (i32.const 1))))
  (func $set (param $o i32)
    (global.set $p
      (if (result (ref null $S)) (local.get $o)
        (then (struct.new $S (i32.const 5) (i32.const 6))) (else (ref.null $S)))))

  (func (export "first") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "pure") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (local.set $s (i32.mul (local.get $s) (i32.add (local.get $c) (i32.const 1))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "typed") (param $c i32) (param $o i32) (param $d i32) (result i32)
    (local $p (ref $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (ref.as_non_null (global.get $p)))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (local.set $s (i32.add (local.get $s) (i32.div_u (i32.const 100) (local.get $d))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "known") (param $c i32) (param $o i32) (param $d i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (local.set $c (i32.sub (struct.get $S $y (local.get $p)) (local.get $c)))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (local.set $s (i32.add (local.get $s) (i32.div_u (i32.const 100) (local.get $d))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "own") (param $c i32) (param $o i32) (param $d i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold) (local.set $s (struct.get $S $y (local.get $p)))))
    (local.set $s (i32.add (local.get $s) (i32.div_u (i32.const 100) (local.get $d))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "both") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (i32.mul (struct.get $S $x (local.get $p)) (struct.get $S $y (local.get $p)))))
      (else (call $cold)))
    (local.set $s (i32.add (local.get $s) (struct.get $S $y (local.get $p))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "div") (param $c i32) (param $o i32) (param $d i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (local.set $s (i32.add (local.get $s) (i32.div_u (i32.const 100) (local.get $d))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "trunc") (param $c i32) (param $o i32) (param $d i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (local.set $s (i32.add (local.get $s) (i32.trunc_f32_s (f32.reinterpret_i32 (local.get $d)))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "mem") (param $c i32) (param $o i32) (param $d i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (local.set $s (i32.add (local.get $s) (i32.load (local.get $d))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "elem") (param $c i32) (param $o i32) (param $d i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (local.set $s (i32.add (local.get $s) (array.get $A (global.get $a) (local.get $d))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "cast") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (drop (ref.cast (ref $S) (local.get $p)))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "field") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (block $m
      (if (i32.ne (i32.mul (local.get $c) (i32.add (local.get $o) (i32.const 3)))
                  (i32.mul (local.get $c) (i32.add (local.get $o) (i32.const 3))))
        (then (local.set $s (i32.const 77)) (br $m)))
      (@metadata.code.branch_hint "\01")
      (if (local.get $c)
        (then (local.set $s (struct.get $S $x (local.get $p))) (br $m))
        (else (call $cold))))
    (local.set $s (i32.add (local.get $s) (struct.get $S $y (local.get $p))))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "nonnull") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (block $m
      (if (i32.ne (i32.mul (local.get $c) (i32.add (local.get $o) (i32.const 3)))
                  (i32.mul (local.get $c) (i32.add (local.get $o) (i32.const 3))))
        (then (local.set $s (i32.const 77)) (br $m)))
      (@metadata.code.branch_hint "\01")
      (if (local.get $c)
        (then (local.set $s (struct.get $S $x (local.get $p))) (br $m))
        (else (call $cold))))
    (drop (ref.as_non_null (local.get $p)))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))
)

;; A module with no tag of its own that catches what test/link/rethrow_a.wat
;; throws and throws it on, with throw_ref, from functions that have set a
;; global (test/link/rethrowdriver.c).  Whoever catches it reads the global
;; as memory has it, so it is kept in a register over a function (opt.c
;; pass_global_ssa) or over a loop with a call that does not touch it
;; (pass_global_loop) only in a module no exception can start in, and to have
;; no tag is not enough for that.
;;
;; straight n: the global set, then a throw_ref: 1000 + n.  loops n: set in
;; a loop, a call in its n-th round that throws: 1001 + n, or -1010 where
;; the loop ends first.
(module
  (type $again (func (param exnref i32)))
  (import "A" "thrower" (func $thrower (param i32)))
  (global $g (mut i32) (i32.const 0))
  (table 2 funcref)
  (elem (i32.const 0) $straight $loops)

  (func $straight (type $again)
    (global.set $g (i32.add (global.get $g) (local.get 1)))
    (throw_ref (local.get 0)))

  ;; (one with a handler of its own is not inlined)
  (func $maybe (param $x exnref) (param $now i32)
    (block $h (result exnref)
      (try_table (catch_all_ref $h)
        (if (local.get $now) (then (throw_ref (local.get $x)))))
      (return))
    (throw_ref))
  (func $loops (type $again) (local $i i32)
    (loop $l
      (global.set $g (i32.add (global.get $g) (i32.const 1)))
      (call $maybe (local.get 0) (i32.eq (local.get $i) (local.get 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 10)))))

  (func $run (param $n i32) (param $which i32) (result i32) (local $x exnref)
    (global.set $g (i32.const 1000))
    (block $first (result exnref)
      (try_table (catch_all_ref $first) (call $thrower (i32.const 1)))
      (return (i32.const -1)))
    (local.set $x)
    (block $again
      (try_table (catch_all $again)
        (call_indirect (type $again) (local.get $x) (local.get $n) (local.get $which)))
      (return (i32.sub (i32.const 0) (global.get $g))))
    (global.get $g))
  (func (export "straight") (param i32) (result i32) (call $run (local.get 0) (i32.const 0)))
  (func (export "loops") (param i32) (result i32) (call $run (local.get 0) (i32.const 1))))

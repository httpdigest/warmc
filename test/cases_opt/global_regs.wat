;; A global kept in a register over a function (opt.c pass_global_ssa) and
;; over a loop with a call that does not touch it (pass_global_loop): this
;; module has no tag and no throw_ref, so no exception starts in it for a
;; handler to read the global after.  (test/link/rethrow_b.wat has a
;; throw_ref and no tag: there it is as one with a tag.)
;;
;; stats -O1: gssa=1 gloop=1
;;
;; run: straight 7 => i32:2016
;; run: straight 6 => i32:1007
;; run: straight 0 => i32:1000
;; run: loops 4 => i32:1010
;; run: loops 40 => trap: unreachable
(module
  (type $again (func (param i32)))
  (global $g (mut i32) (i32.const 0))
  (table 2 funcref)
  (elem (i32.const 0) $straight $loops)

  (func $straight (type $again)
    (global.set $g (i32.add (global.get $g) (local.get 0)))
    (if (i32.gt_u (local.get 0) (i32.const 5))
      (then (global.set $g (i32.add (global.get $g) (i32.const 1)))))
    (if (i32.gt_u (local.get 0) (i32.const 6))
      (then (global.set $g (i32.mul (global.get $g) (i32.const 2))))))

  ;; (a loop, which keeps it out of line at -O1)
  (func $maybe (param $i i32) (param $d i32)
    (loop $w (br_if $w (local.tee $d (i32.sub (local.get $d) (i32.const 1)))))
    (if (i32.gt_u (local.get $i) (i32.const 30)) (then (unreachable))))
  (func $loops (type $again) (local $i i32)
    (loop $l
      (global.set $g (i32.add (global.get $g) (i32.const 1)))
      (call $maybe (i32.add (local.get $i) (local.get 0)) (i32.const 2))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 10)))))

  (func $run (param $n i32) (param $which i32) (result i32)
    (global.set $g (i32.const 1000))
    (call_indirect (type $again) (local.get $n) (local.get $which))
    (global.get $g))
  (func (export "straight") (param i32) (result i32) (call $run (local.get 0) (i32.const 0)))
  (func (export "loops") (param i32) (result i32) (call $run (local.get 0) (i32.const 1))))

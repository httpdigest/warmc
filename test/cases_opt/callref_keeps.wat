;; Effects of a call_ref (opt.c ref_effects) where no reference crosses the
;; module's boundary: it can do only what the functions can that the module
;; refers to, and the one here writes $y.  So $x is read once ahead of the
;; call in kept, and stays in a register through loop's calls -- in a
;; program as in an object that other modules can be linked with.
;; test/cases_link/callref.wast has the modules whose references cross.
;;
;; stats -O2: loads_fwd=2 gloop=1
;; stats -O2 -c: loads_fwd=2 gloop=1
;;
;; run: kept => i32:1001
;; run: loop 5 => i32:16005
;; run: loop 1 => i32:4001
(module
  (type $t (func))
  (global $x (mut i32) (i32.const 1))
  (global $y (mut i32) (i32.const 0))
  (global $r (mut (ref null $t)) (ref.func $w))
  (func $w (type $t) (global.set $y (i32.add (global.get $y) (i32.const 1))))
  (func (export "kept") (result i32) (local $a i32)
    (local.set $a (global.get $x))
    (call_ref $t (global.get $r))
    (i32.add (i32.mul (local.get $a) (i32.const 1000)) (global.get $x)))
  (func (export "loop") (param $n i32) (result i32)
    (loop $l
      (global.set $x (i32.add (global.get $x) (i32.const 3)))
      (call_ref $t (global.get $r))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (i32.mul (global.get $x) (i32.const 1000)) (global.get $y))))

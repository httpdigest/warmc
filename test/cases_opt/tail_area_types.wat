;; The room below a caller's frame for the stack arguments of the module's
;; tail calls (tail_area.wat), where the tail calls name a type and no
;; function: return_call_indirect and return_call_ref.  Functions left out
;; change no type's number: $nine's, 2, is a function's too, which with
;; $gone0 and $gone1 gone is 0, and type 0 has no arguments.
;;
;; run: over 0 100 5 => i32:490
;; run: over 0 -3 7 => i32:288
;; run: over 1 100 5 => i32:490
;; run: over 1 -3 7 => i32:288
(module
  (type $none (func))
  (type $two (func (param i32 i32) (result i32)))
  (type $nine (func (param i32 i32 i32 i32 i32 i32 i32 i32 i32) (result i32)))
  (table $tab (export "tab") 3 funcref)
  (elem (table $tab) (i32.const 0) func $slot $ref $sum)
  (func $gone0) (func $gone1)
  (func $sum (type $nine)
    (if (i32.eq (local.get 2) (i32.const 1000))
      (then (return (call $sum (local.get 0) (local.get 1) (i32.const 3) (local.get 3) (local.get 4)
                               (local.get 5) (local.get 6) (local.get 7) (local.get 8)))))
    (i32.add (local.get 0) (i32.add (i32.mul (local.get 1) (i32.const 2))
    (i32.add (i32.mul (local.get 2) (i32.const 3)) (i32.add (i32.mul (local.get 3) (i32.const 4))
    (i32.add (i32.mul (local.get 4) (i32.const 5)) (i32.add (i32.mul (local.get 5) (i32.const 6))
    (i32.add (i32.mul (local.get 6) (i32.const 7)) (i32.add (i32.mul (local.get 7) (i32.const 8))
      (i32.mul (local.get 8) (i32.const 9)))))))))))
  (func $slot (type $two)
    (return_call_indirect $tab (type $nine) (local.get 0) (local.get 1) (i32.const 3) (i32.const 4) (i32.const 5)
                               (i32.const 6) (i32.const 7) (i32.const 8) (i32.const 9) (i32.const 2)))
  (func $ref (type $two)
    (return_call_ref $nine (local.get 0) (local.get 1) (i32.const 3) (i32.const 4) (i32.const 5)
                           (i32.const 6) (i32.const 7) (i32.const 8) (i32.const 9) (ref.func $sum)))
  (func (export "over") (param $k i32) (param $x i32) (param $y i32) (result i32)
    (i32.add (call_indirect $tab (type $two) (local.get $x) (local.get $y) (local.get $k)) (local.get $x))))

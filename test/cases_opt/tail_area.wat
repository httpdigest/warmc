;; A function that calls another leaves room below its frame for the stack
;; arguments of any tail call the module makes (module_data.c
;; tail_scan_one): the callee's go where its caller's own arrived.  A
;; return_call names the callee by its number in the file, which is another
;; function's once those nothing reaches are left out: with $gone0 to $gone2
;; gone, $nine's 3 is $direct's, which has no stack arguments, so there was
;; no room, and $nine's eighth and ninth argument went over the registers
;; saved by whoever had called $tail.  tail_area_types.wat has the tail calls
;; that name a type, whose numbers stay as they are.
;;
;; over calls the function in the table's slot k, which is exported, so that
;; nobody knows what is in it: $tail makes the tail call, $hop a tail call of
;; $tail with one more.  $nine sums i times its i-th argument, the last seven
;; 3 to 9, which are 280, and each caller adds its x.
;;
;; run: over 0 100 5 => i32:490
;; run: over 0 -3 7 => i32:288
;; run: over 1 100 5 => i32:491
;; run: over 1 -3 7 => i32:289
;; run: direct 100 5 => i32:490
;; run: direct -3 7 => i32:288
(module
  (type $two (func (param i32 i32) (result i32)))
  (table $tab (export "tab") 2 funcref)
  (elem (table $tab) (i32.const 0) func $tail $hop)
  (func $gone0 (param $n i32) (result i32) (local.get $n))
  (func $gone1 (param $n i32) (result i32) (local.get $n))
  (func $gone2 (param $n i32) (result i32) (local.get $n))
  ;; (it calls itself, so that it stays a function of its own)
  (func $nine (param i32 i32 i32 i32 i32 i32 i32 i32 i32) (result i32)
    (if (i32.eq (local.get 2) (i32.const 1000))
      (then (return (call $nine (local.get 0) (local.get 1) (i32.const 3) (local.get 3) (local.get 4)
                                (local.get 5) (local.get 6) (local.get 7) (local.get 8)))))
    (i32.add (local.get 0) (i32.add (i32.mul (local.get 1) (i32.const 2))
    (i32.add (i32.mul (local.get 2) (i32.const 3)) (i32.add (i32.mul (local.get 3) (i32.const 4))
    (i32.add (i32.mul (local.get 4) (i32.const 5)) (i32.add (i32.mul (local.get 5) (i32.const 6))
    (i32.add (i32.mul (local.get 6) (i32.const 7)) (i32.add (i32.mul (local.get 7) (i32.const 8))
      (i32.mul (local.get 8) (i32.const 9)))))))))))
  (func $tail (type $two)
    (return_call $nine (local.get 0) (local.get 1) (i32.const 3) (i32.const 4) (i32.const 5)
                       (i32.const 6) (i32.const 7) (i32.const 8) (i32.const 9)))
  (func $hop (type $two) (return_call $tail (i32.add (local.get 0) (i32.const 1)) (local.get 1)))
  (func $direct (export "direct") (param $x i32) (param $y i32) (result i32)
    (i32.add (call $tail (local.get $x) (local.get $y)) (local.get $x)))
  (func (export "over") (param $k i32) (param $x i32) (param $y i32) (result i32)
    (i32.add (call_indirect $tab (type $two) (local.get $x) (local.get $y) (local.get $k)) (local.get $x))))

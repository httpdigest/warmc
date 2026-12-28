;; Loops that move references as one array.copy or array.fill (opt.c
;; vectorize_one), where it takes more than one module to see them.
;; $A moves what is in arrays that only $B makes: $A's program has nothing
;; that says what such an array is, which the runtime's copy asks.
(module $A
  (type $box (struct (field i32)))
  (type $refs (array (mut (ref null $box))))
  (func (export "shift") (param $a (ref null $refs)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "clear") (param $a (ref null $refs)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))))
(register "A" $A)
(module $B
  (type $box (struct (field i32)))
  (type $refs (array (mut (ref null $box))))
  (import "A" "shift" (func $shift (param (ref null $refs) i32)))
  (import "A" "clear" (func $clear (param (ref null $refs) i32)))
  (global $a (mut (ref null $refs)) (ref.null $refs))
  (func $new (param $n i32) (result (ref $refs)) (local $r (ref $refs)) (local $i i32)
    (local.set $r (array.new_default $refs (local.get $n)))
    (loop $l
      (array.set $refs (local.get $r) (local.get $i) (struct.new $box (local.get $i)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $r))
  (func (export "new") (global.set $a (call $new (i32.const 90))))
  (func (export "shift") (param $n i32) (call $shift (global.get $a) (local.get $n)))
  (func (export "clear") (param $n i32) (call $clear (global.get $a) (local.get $n)))
  ;; what $a holds at i, or -1
  (func (export "at") (param $i i32) (result i32) (local $o (ref null $box))
    (if (result i32) (ref.is_null (local.tee $o (array.get $refs (global.get $a) (local.get $i))))
      (then (i32.const -1)) (else (struct.get $box 0 (local.get $o))))))
(invoke "new")
(invoke "shift" (i32.const 60))
(assert_return (invoke "at" (i32.const 0)) (i32.const 1))
(assert_return (invoke "at" (i32.const 59)) (i32.const 60))
(assert_return (invoke "at" (i32.const 60)) (i32.const 60))
(assert_return (invoke "at" (i32.const 61)) (i32.const 61))
(invoke "clear" (i32.const 50))
(assert_return (invoke "at" (i32.const 49)) (i32.const -1))
(assert_return (invoke "at" (i32.const 50)) (i32.const 51))

;; Loops that move references as one array.copy or array.fill (opt.c
;; vectorize_one), where it takes more than one module or call to see them.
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
  (global $b (mut (ref null $refs)) (ref.null $refs))
  (func $new (param $n i32) (result (ref $refs)) (local $r (ref $refs)) (local $i i32)
    (local.set $r (array.new_default $refs (local.get $n)))
    (loop $l
      (array.set $refs (local.get $r) (local.get $i) (struct.new $box (local.get $i)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $r))
  (func (export "new") (global.set $a (call $new (i32.const 90))) (global.set $b (call $new (i32.const 60))))
  (func (export "shift") (param $n i32) (call $shift (global.get $a) (local.get $n)))
  (func (export "clear") (param $n i32) (call $clear (global.get $a) (local.get $n)))
  ;; what $a holds at i, or -1
  (func (export "at") (param $i i32) (result i32) (local $o (ref null $box))
    (if (result i32) (ref.is_null (local.tee $o (array.get $refs (global.get $a) (local.get $i))))
      (then (i32.const -1)) (else (struct.get $box 0 (local.get $o)))))
  ;; $a's from i on into $b, whose end ends it if n does not
  (func (export "copy") (param $i i32) (param $n i32) (local $a (ref null $refs)) (local $b (ref null $refs)) (local $k i32)
    (local.set $a (global.get $a))
    (local.set $b (global.get $b))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $k) (local.get $n)))
      (array.set $refs (local.get $b) (local.get $k) (array.get $refs (local.get $a) (i32.add (local.get $i) (local.get $k))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br $l))))
  ;; what the first n of $b hold in all
  (func (export "sum") (param $n i32) (result i32) (local $i i32) (local $s i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (struct.get $box 0 (array.get $refs (global.get $b) (local.get $i)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s)))
(invoke "new")
(invoke "shift" (i32.const 60))
(assert_return (invoke "at" (i32.const 0)) (i32.const 1))
(assert_return (invoke "at" (i32.const 59)) (i32.const 60))
(assert_return (invoke "at" (i32.const 60)) (i32.const 60))
(assert_return (invoke "at" (i32.const 61)) (i32.const 61))
(invoke "clear" (i32.const 50))
(assert_return (invoke "at" (i32.const 49)) (i32.const -1))
(assert_return (invoke "at" (i32.const 50)) (i32.const 51))
;; what the rounds ahead of a trap moved is there after it
(invoke "new")
(assert_return (invoke "sum" (i32.const 60)) (i32.const 1770))
(assert_trap (invoke "copy" (i32.const 40) (i32.const 55)) "out of bounds array access")   ;; past the end of $a: 40 to 89, then 50 to 59
(assert_return (invoke "sum" (i32.const 50)) (i32.const 3225))
(assert_return (invoke "sum" (i32.const 60)) (i32.const 3770))
(invoke "new")
(assert_trap (invoke "copy" (i32.const 0) (i32.const 70)) "out of bounds array access")    ;; past the end of $b
(assert_return (invoke "sum" (i32.const 60)) (i32.const 1770))
(assert_trap (invoke "copy" (i32.const 20) (i32.const 61)) "out of bounds array access")
(assert_return (invoke "sum" (i32.const 60)) (i32.const 2970))
(assert_trap (invoke "copy" (i32.const -1) (i32.const 30)) "out of bounds array access")   ;; and none before the first
(assert_return (invoke "sum" (i32.const 60)) (i32.const 2970))

;; What no other module does with a module's objects is known only of a module
;; that no other can share them with (compile.c module_is_closed): the types
;; of two modules are one where both write them alike.  $A here hands objects
;; of its own to $B, and is handed $B's.
(module $A
  (type $f (func (result i32)))
  (type $s (struct (field (ref $f)) (field i32)))
  (type $m (struct (field (mut (ref null $f))) (field i64)))
  (func $x (type $f) (i32.const 1234))
  (func $y (type $f) (i32.const 1))
  (func $z (type $f) (i32.const 3))
  ;; nothing here reads $o's function
  (global $o (export "o") (ref $s) (struct.new $s (ref.func $x) (i32.const 5)))
  (func (export "five") (result i32) (struct.get $s 1 (global.get $o)))
  ;; nor that of what a function gives out
  (type $t (struct (field (ref $f)) (field f32)))
  (global $p (ref $t) (struct.new $t (ref.func $z) (f32.const 0)))
  (func (export "give") (result (ref $t)) (global.get $p))
  ;; $y is the only function $A puts in a $u
  (type $u (struct (field (ref $f)) (field f64)))
  (global $q (ref $u) (struct.new $u (ref.func $y) (f64.const 0)))
  (func (export "own") (result i32) (call_ref $f (struct.get $u 0 (global.get $q))))
  (func (export "take") (param (ref $u)) (result i32) (call_ref $f (struct.get $u 0 (local.get 0))))
  ;; and as a reference to anything
  (func (export "take_any") (param anyref) (result i32)
    (call_ref $f (struct.get $u 0 (ref.cast (ref $u) (local.get 0)))))
  (func (export "take_extern") (param externref) (result i32)
    (call_ref $f (struct.get $u 0 (ref.cast (ref $u) (any.convert_extern (local.get 0)))))))
(register "A" $A)
(module $B
  (type $f (func (result i32)))
  (type $s (struct (field (ref $f)) (field i32)))
  (type $t (struct (field (ref $f)) (field f32)))
  (type $u (struct (field (ref $f)) (field f64)))
  (import "A" "o" (global $o (ref $s)))
  (import "A" "give" (func $give (result (ref $t))))
  (import "A" "take" (func $take (param (ref $u)) (result i32)))
  (import "A" "take_any" (func $take_any (param anyref) (result i32)))
  (import "A" "take_extern" (func $take_extern (param externref) (result i32)))
  (elem declare func $y)
  (func $y (type $f) (i32.const 2))
  (func (export "read") (result i32) (call_ref $f (struct.get $s 0 (global.get $o))))
  (func (export "read_given") (result i32) (call_ref $f (struct.get $t 0 (call $give))))
  (func $u (result (ref $u)) (struct.new $u (ref.func $y) (f64.const 0)))
  (func (export "make") (result i32) (call $take (call $u)))
  (func (export "make_any") (result i32) (call $take_any (call $u)))
  (func (export "make_extern") (result i32) (call $take_extern (extern.convert_any (call $u)))))
(assert_return (invoke $A "five") (i32.const 5))
(assert_return (invoke $A "own") (i32.const 1))
(assert_return (invoke $B "read") (i32.const 1234))
(assert_return (invoke $B "read_given") (i32.const 3))
(assert_return (invoke $B "make") (i32.const 2))
(assert_return (invoke $B "make_any") (i32.const 2))
(assert_return (invoke $B "make_extern") (i32.const 2))

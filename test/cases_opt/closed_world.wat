;; What is taken of a module that no other makes or reads the objects of
;; (compile.c module_is_closed) -- that a field its code does not read is
;; read by nobody (reach_dropped), and that one it always gives the same
;; function holds that (devirt_ref) -- is taken of a program's one module,
;; and of an object others can be linked with only at the user's word,
;; where a reference crosses its boundary: $o goes out here.
;; closed_sealed.wat is a module no reference leaves.
;;
;; stats -O2: reach_dropped=1 devirt_ref=1
;; stats -O2 -fno-closed-world: reach_dropped=0 devirt_ref=0
;; stats -O2 -c: reach_dropped=0 devirt_ref=0
;; stats -O2 -c -fclosed-world: reach_dropped=1 devirt_ref=1
;;
;; run: five => i32:5
;; run: call => i32:1
(module
  (type $f (func (result i32)))
  (type $s (struct (field (ref $f)) (field i32)))
  (type $t (struct (field (ref $f)) (field (mut i64))))
  (func $unread (type $f) (i32.const 1234))
  (func $only (type $f) (i32.const 1))
  (global $o (export "o") (ref $s) (struct.new $s (ref.func $unread) (i32.const 5)))
  (global $p (mut (ref $t)) (struct.new $t (ref.func $only) (i64.const 0)))
  (func (export "five") (result i32) (struct.get $s 1 (global.get $o)))
  (func (export "call") (result i32) (call_ref $f (struct.get $t 0 (global.get $p)))))

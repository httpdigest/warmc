;; closed_world.wat's module with nothing of it handed out: no reference
;; crosses its boundary, so no other module can make or read its objects, and
;; what is taken of them holds in an object as in a program.
;;
;; stats -O2: reach_dropped=1 devirt_ref=1
;; stats -O2 -fno-closed-world: reach_dropped=0 devirt_ref=0
;; stats -O2 -c: reach_dropped=1 devirt_ref=1
;; stats -O2 -c -fno-sealed: reach_dropped=1 devirt_ref=1
;;
;; run: five => i32:5
;; run: call => i32:1
(module
  (type $f (func (result i32)))
  (type $s (struct (field (ref $f)) (field i32)))
  (type $t (struct (field (ref $f)) (field (mut i64))))
  (func $unread (type $f) (i32.const 1234))
  (func $only (type $f) (i32.const 1))
  (global $o (ref $s) (struct.new $s (ref.func $unread) (i32.const 5)))
  (global $p (mut (ref $t)) (struct.new $t (ref.func $only) (i64.const 0)))
  (func (export "five") (result i32) (struct.get $s 1 (global.get $o)))
  (func (export "call") (result i32) (call_ref $f (struct.get $t 0 (global.get $p)))))

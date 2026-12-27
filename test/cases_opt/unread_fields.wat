;; A function that only a global's initializer refers to, in a field that no
;; reached code reads, is left out of the program and the field is null
;; (compile.c module_reach).  A field is read where any type that is the
;; object's reads it: the one it was made as, that type's supertypes, and
;; every type equal to one of those, whatever its index.  Each case has a
;; struct type of its own, told from the others by its number fields.
;;
;;   later    made as $a1, read as $b1, equal and declared after it
;;   former   made as $b2, read as $a2, equal and declared before it
;;   up       made as a subtype of $a3, read as $b3, which equals $a3
;;   down     made as a subtype of $a4, read as an equal subtype of $b4,
;;              which equals $a4
;;   group    the second types of two equal recursion groups
;;   other    the second of two fields read: the first's function is left out
;;   unread   none read: left out
;;   unlike   the field read through a type with the same fields that is
;;              another type, being final: left out
;;
;; stats -O0: reach_dropped=3
;; stats -O2: reach_dropped=3
;;
;; run: later => i32:101
;; run: former => i32:102
;; run: up => i32:103
;; run: down => i32:104
;; run: group => i32:105
;; run: other => i32:116
;; run: unread => i32:7
;; run: unlike 0 => i32:7
;; run: unlike 1 => i32:108
(module
  (type $f (func (result i32)))
  (type $a1 (struct (field (ref $f)) (field i32)))
  (type $b1 (struct (field (ref $f)) (field i32)))
  (type $a2 (struct (field (ref $f)) (field i64)))
  (type $b2 (struct (field (ref $f)) (field i64)))
  (type $a3 (sub (struct (field (ref $f)) (field f32))))
  (type $b3 (sub (struct (field (ref $f)) (field f32))))
  (type $c3 (sub $a3 (struct (field (ref $f)) (field f32) (field i32))))
  (type $a4 (sub (struct (field f64))))
  (type $b4 (sub (struct (field f64))))
  (type $c4 (sub $a4 (struct (field f64) (field (ref $f)))))
  (type $d4 (sub $b4 (struct (field f64) (field (ref $f)))))
  (rec (type $a5 (struct (field i32))) (type $c5 (struct (field (ref $f)))))
  (rec (type $b5 (struct (field i32))) (type $d5 (struct (field (ref $f)))))
  (type $a6 (struct (field (ref $f)) (field (ref $f))))
  (type $a7 (struct (field (ref $f)) (field i32) (field i32)))
  (type $a8 (sub (struct (field (ref $f)) (field i32) (field i64))))
  (type $b8 (struct (field (ref $f)) (field i32) (field i64)))

  (func $f1 (type $f) (i32.const 101))
  (func $f2 (type $f) (i32.const 102))
  (func $f3 (type $f) (i32.const 103))
  (func $f4 (type $f) (i32.const 104))
  (func $f5 (type $f) (i32.const 105))
  (func $f6 (type $f) (i32.const 106))
  (func $g6 (type $f) (i32.const 116))
  (func $f7 (type $f) (i32.const 107))
  (func $f8 (type $f) (i32.const 118))
  (func $g8 (type $f) (i32.const 108))

  (global $o1 (ref $a1) (struct.new $a1 (ref.func $f1) (i32.const 0)))
  (global $o2 (ref $b2) (struct.new $b2 (ref.func $f2) (i64.const 0)))
  (global $o3 (ref $c3) (struct.new $c3 (ref.func $f3) (f32.const 0) (i32.const 0)))
  (global $o4 (ref $c4) (struct.new $c4 (f64.const 0) (ref.func $f4)))
  (global $o5 (ref $c5) (struct.new $c5 (ref.func $f5)))
  (global $o6 (ref $a6) (struct.new $a6 (ref.func $f6) (ref.func $g6)))
  (global $o7 (ref $a7) (struct.new $a7 (ref.func $f7) (i32.const 7) (i32.const 0)))
  (global $o8 (ref $a8) (struct.new $a8 (ref.func $f8) (i32.const 7) (i64.const 0)))
  (global $p8 (ref $b8) (struct.new $b8 (ref.func $g8) (i32.const 7) (i64.const 0)))

  (func (export "later") (result i32) (call_ref $f (struct.get $b1 0 (global.get $o1))))
  (func (export "former") (result i32) (call_ref $f (struct.get $a2 0 (global.get $o2))))
  (func (export "up") (result i32) (call_ref $f (struct.get $b3 0 (global.get $o3))))
  (func (export "down") (result i32) (call_ref $f (struct.get $d4 1 (global.get $o4))))
  (func (export "group") (result i32) (call_ref $f (struct.get $d5 0 (global.get $o5))))
  (func (export "other") (result i32) (call_ref $f (struct.get $a6 1 (global.get $o6))))
  (func (export "unread") (result i32) (struct.get $a7 1 (global.get $o7)))
  (func (export "unlike") (param i32) (result i32)
    (if (result i32) (local.get 0)
      (then (call_ref $f (struct.get $b8 0 (global.get $p8))))
      (else (struct.get $a8 1 (global.get $o8))))))

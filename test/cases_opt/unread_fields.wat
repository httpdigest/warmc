;; A function that only a global's initializer refers to, or a table's or a
;; segment's, in a field that no reached code reads, is left out of the
;; program and the field is null (compile.c module_reach).  A field is read
;; where any type that is the object's reads it: the one it was made as, that
;; type's supertypes, and every type equal to one of those, whatever its
;; index.  Each case has a struct type of its own, told from the others by
;; its number fields.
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
;;   initial  of an object that is a table's initial value
;;   segment  of an active segment's element, in an object of its own
;;   passive  of a passive segment's, which a table and an array are given
;;   lone     of a table's initial value, not read: left out
;;
;; stats -O0: reach_dropped=4
;; stats -O2: reach_dropped=4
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
;; run: initial => i32:109
;; run: segment => i32:110
;; run: passive => i32:222
;; run: lone => i32:7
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
  (type $a9 (struct (field (ref $f)) (field f32) (field i32)))
  (type $a10 (struct (field (ref $f)) (field f32) (field i64)))
  (type $c10 (struct (field (ref $a10)) (field f32)))
  (type $a11 (struct (field (ref $f)) (field f32) (field f32)))
  (type $s11 (array (mut (ref null $a11))))
  (type $a12 (struct (field (ref $f)) (field f32) (field f64)))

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
  (func $f9 (type $f) (i32.const 109))
  (func $f10 (type $f) (i32.const 110))
  (func $f11 (type $f) (i32.const 111))
  (func $f12 (type $f) (i32.const 112))

  (global $o1 (ref $a1) (struct.new $a1 (ref.func $f1) (i32.const 0)))
  (global $o2 (ref $b2) (struct.new $b2 (ref.func $f2) (i64.const 0)))
  (global $o3 (ref $c3) (struct.new $c3 (ref.func $f3) (f32.const 0) (i32.const 0)))
  (global $o4 (ref $c4) (struct.new $c4 (f64.const 0) (ref.func $f4)))
  (global $o5 (ref $c5) (struct.new $c5 (ref.func $f5)))
  (global $o6 (ref $a6) (struct.new $a6 (ref.func $f6) (ref.func $g6)))
  (global $o7 (ref $a7) (struct.new $a7 (ref.func $f7) (i32.const 7) (i32.const 0)))
  (global $o8 (ref $a8) (struct.new $a8 (ref.func $f8) (i32.const 7) (i64.const 0)))
  (global $p8 (ref $b8) (struct.new $b8 (ref.func $g8) (i32.const 7) (i64.const 0)))

  (table $t9 1 (ref $a9) (struct.new $a9 (ref.func $f9) (f32.const 0) (i32.const 0)))
  (table $t10 1 (ref null $c10))
  (elem (table $t10) (i32.const 0) (ref $c10)
    (struct.new $c10 (struct.new $a10 (ref.func $f10) (f32.const 0) (i64.const 0)) (f32.const 0)))
  (table $t11 1 (ref null $a11))
  (elem $e11 (ref $a11) (struct.new $a11 (ref.func $f11) (f32.const 0) (f32.const 0)))
  (table $t12 1 (ref $a12) (struct.new $a12 (ref.func $f12) (f32.const 7) (f64.const 0)))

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
      (else (struct.get $a8 1 (global.get $o8)))))
  (func (export "initial") (result i32) (call_ref $f (struct.get $a9 0 (table.get $t9 (i32.const 0)))))
  (func (export "segment") (result i32)
    (call_ref $f (struct.get $a10 0 (struct.get $c10 0 (table.get $t10 (i32.const 0))))))
  (func (export "passive") (result i32)
    (table.init $t11 $e11 (i32.const 0) (i32.const 0) (i32.const 1))
    (i32.add (call_ref $f (struct.get $a11 0 (table.get $t11 (i32.const 0))))
             (call_ref $f (struct.get $a11 0 (array.get $s11 (array.new_elem $s11 $e11 (i32.const 0) (i32.const 1))
                                                             (i32.const 0))))))
  (func (export "lone") (result i32)
    (i32.trunc_f32_s (struct.get $a12 1 (table.get $t12 (i32.const 0))))))

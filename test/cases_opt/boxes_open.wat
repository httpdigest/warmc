;; Box functions (src/boxfn.c) in a module others can reach: it exports the
;; cache of one, and gives an object away.
;;
;;   shown   its cache is exported, so it is none
;;   fixed   its fields are not mutable, so it is one, whoever has the object
;;   loose   one field is mutable: anyone may have written it, and it is read
;;           for real, the other is not
;;
;; Answers worked out by the model that made the module (test/gen_boxes.py).
;;
;; stats -O2: box_fns=2
;;
;; run: shown 5 => i32:5
;; run: shown 300 => trap: out of bounds array access
;; run: fixed 5 => i32:5
;; run: fixed 300 => trap: out of bounds array access
;; run: loose 5 => i32:55
;; run: loose -1 => trap: out of bounds array access
(module
  (type $bi (struct (field $v i32)))
  (type $bm (struct (field $v (mut i32)) (field $w i32)))
  (type $ai (array (mut (ref null $bi))))
  (type $am (array (mut (ref null $bm))))

  (global $c_shown (export "cache") (mut (ref null $ai)) (ref.null $ai))
  (func $f_shown (param $x i32) (result (ref null $bi)) (local $b (ref null $bi))
    
    (if (ref.is_null (global.get $c_shown))
      (then (global.set $c_shown (array.new_default $ai (i32.const 256)))))
    (local.set $b (array.get $ai (global.get $c_shown) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bi (local.get $x)))
      (array.set $ai (global.get $c_shown) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (global $c_fixed (mut (ref null $ai)) (ref.null $ai))
  (func $f_fixed (param $x i32) (result (ref null $bi)) (local $b (ref null $bi))
    
    (if (ref.is_null (global.get $c_fixed))
      (then (global.set $c_fixed (array.new_default $ai (i32.const 256)))))
    (local.set $b (array.get $ai (global.get $c_fixed) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bi (local.get $x)))
      (array.set $ai (global.get $c_fixed) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (global $c_loose (mut (ref null $am)) (ref.null $am))
  (func $f_loose (param $x i32) (result (ref null $bm)) (local $b (ref null $bm))
    
    (if (ref.is_null (global.get $c_loose))
      (then (global.set $c_loose (array.new_default $am (i32.const 256)))))
    (local.set $b (array.get $am (global.get $c_loose) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bm (local.get $x) (local.get $x)))
      (array.set $am (global.get $c_loose) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "shown") (param i32) (result i32) (struct.get $bi $v (call $f_shown (local.get 0))))
  (func (export "fixed") (param i32) (result i32) (struct.get $bi $v (call $f_fixed (local.get 0))))
  (func (export "loose") (param i32) (result i32)
    (i32.add (i32.mul (struct.get $bm $v (call $f_loose (local.get 0))) (i32.const 10))
      (struct.get $bm $w (call $f_loose (local.get 0)))))
  (func (export "give") (param i32) (result (ref null $bm)) (call $f_loose (local.get 0))))

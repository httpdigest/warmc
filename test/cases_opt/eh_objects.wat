;; An object that reaches a handler through a local.  Where the calls a
;; handler is for see different values of a local, the exception edges hand
;; the handler the one each had, as a branch hands a block its params; the
;; escape analysis took them to hand on nothing (opt.c pass_escape).  A
;; reference from elsewhere that reached a merge by such an edge was not
;; seen, and the merge taken for only ever holding the function's own object
;; or none: `foreign` read a null where the global's object was.  And an
;; object of the function's own handed to a handler, made a value, left the
;; edge passing what was no longer there: warmc gave up on the module.
;;
;; $raise(p) throws where p is not 0, through a table, so that no level
;; knows; the handler is entered from the first call with $o set and from
;; the second with $o null.  Answers worked out by hand.
;;
;;   foreign  the global's object, 9, through the handler, merged with one
;;            of the function's own, 5, where r is 0
;;   own      the function's own object, 7, through the handler
;;   two      either of two own objects: the first call's 7, the second's 8
;;   field    an own object's field, changed between the calls: what it held
;;            at the one that threw
;;   array    an own array in place of the object
;;   only     all the function does with its object is hand it to the
;;            handler, which asks whether it is null
;;   loop     round a loop, the object of the round that throws
;;
;; run: foreign 0 0 0 => i32:5
;; run: foreign 0 0 1 => i32:-1
;; run: foreign 1 0 0 => i32:5
;; run: foreign 1 0 1 => i32:9
;; run: foreign 0 1 0 => i32:5
;; run: foreign 0 1 1 => i32:-1
;; run: own 0 0 => i32:-1
;; run: own 1 0 => i32:7
;; run: own 0 1 => i32:-1
;; run: two 0 0 => i32:8
;; run: two 1 0 => i32:7
;; run: two 0 1 => i32:8
;; run: field 0 0 => i32:3
;; run: field 1 0 => i32:101
;; run: field 0 1 => i32:102
;; run: array 0 0 => i32:-1
;; run: array 1 0 => i32:24
;; run: array 0 1 => i32:-1
;; run: only 0 0 => i32:1
;; run: only 1 0 => i32:0
;; run: only 0 1 => i32:1
;; run: loop 0 => i32:-1
;; run: loop 1 => i32:1
;; run: loop 3 => i32:3
(module
  (type $A (sub (struct (field $n (mut i32)))))
  (type $I (array (mut i32)))
  (type $may (func (param i32)))
  (tag $e)
  (global $g (mut (ref null $A)) (ref.null $A))
  (table $t 2 2 funcref)
  (elem (table $t) (i32.const 0) func $quiet $throws)
  (func $quiet (type $may))
  (func $throws (type $may) (throw $e))
  (func $raise (param $p i32)
    (call_indirect $t (type $may) (i32.const 0) (local.get $p)))
  (func $setg (export "setg") (global.set $g (struct.new $A (i32.const 9))))
  (func $n (param $o (ref null $A)) (result i32)
    (if (result i32) (ref.is_null (local.get $o))
      (then (i32.const -1))
      (else (struct.get $A $n (local.get $o)))))

  (func $foreign (export "foreign") (param $p i32) (param $q i32) (param $r i32) (result i32)
    (local $o (ref null $A)) (local $m (ref null $A))
    (call $setg)
    (block $done
      (try_table (catch_all $done)
        (local.set $o (global.get $g))
        (call $raise (local.get $p))
        (local.set $o (ref.null $A))
        (call $raise (local.get $q))))
    (if (local.get $r)
      (then (local.set $m (local.get $o)))
      (else (local.set $m (struct.new $A (i32.const 5)))))
    (call $n (local.get $m)))
  (func $own (export "own") (param $p i32) (param $q i32) (result i32)
    (local $o (ref null $A))
    (block $done
      (try_table (catch_all $done)
        (local.set $o (struct.new $A (i32.const 7)))
        (call $raise (local.get $p))
        (local.set $o (ref.null $A))
        (call $raise (local.get $q))))
    (call $n (local.get $o)))
  (func $two (export "two") (param $p i32) (param $q i32) (result i32)
    (local $o (ref null $A))
    (block $done
      (try_table (catch_all $done)
        (local.set $o (struct.new $A (i32.const 7)))
        (call $raise (local.get $p))
        (local.set $o (struct.new $A (i32.const 8)))
        (call $raise (local.get $q))))
    (call $n (local.get $o)))
  (func $field (export "field") (param $p i32) (param $q i32) (result i32)
    (local $o (ref null $A)) (local $at i32)
    (local.set $o (struct.new $A (i32.const 0)))
    (local.set $at (i32.const 100))
    (block $done
      (try_table (catch_all $done)
        (struct.set $A $n (local.get $o) (i32.const 1))
        (call $raise (local.get $p))
        (struct.set $A $n (local.get $o) (i32.const 2))
        (call $raise (local.get $q))
        (struct.set $A $n (local.get $o) (i32.const 3))
        (local.set $at (i32.const 0))))
    (i32.add (local.get $at) (struct.get $A $n (local.get $o))))
  (func $array (export "array") (param $p i32) (param $q i32) (result i32)
    (local $o (ref null $I))
    (block $done
      (try_table (catch_all $done)
        (local.set $o (array.new_fixed $I 3 (i32.const 4) (i32.const 8) (i32.const 12)))
        (call $raise (local.get $p))
        (local.set $o (ref.null $I))
        (call $raise (local.get $q))))
    (if (result i32) (ref.is_null (local.get $o))
      (then (i32.const -1))
      (else (i32.add (array.get $I (local.get $o) (i32.const 0))
        (i32.add (array.get $I (local.get $o) (i32.const 1)) (array.get $I (local.get $o) (i32.const 2)))))))
  (func $only (export "only") (param $p i32) (param $q i32) (result i32)
    (local $o (ref null $A))
    (block $done
      (try_table (catch_all $done)
        (local.set $o (struct.new $A (i32.const 7)))
        (call $raise (local.get $p))
        (local.set $o (ref.null $A))
        (call $raise (local.get $q))))
    (ref.is_null (local.get $o)))
  (func $loop (export "loop") (param $k i32) (result i32)
    (local $o (ref null $A)) (local $i i32)
    (block $done
      (try_table (catch_all $done)
        (loop $L
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (local.set $o (struct.new $A (local.get $i)))
          (call $raise (i32.eq (local.get $i) (local.get $k)))
          (local.set $o (ref.null $A))
          (br_if $L (i32.lt_s (local.get $i) (i32.const 5))))))
    (call $n (local.get $o)))
)

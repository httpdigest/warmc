;; A read whose null or bounds check is still on it leaves a loop, past the
;; writes before it, where the same was read ahead of the loop (LICM, opt.c
;; inst_hoistable, gc_checks_hold_at).  Rotation leaves such reads: what a loop
;; ends by is read at its end then, behind the body, and in a copy ahead of it.
;; shift ends by an array's length less one, count by a field, table by an
;; element; the three are exported, compiled for any object, and what they do
;; is looked at where they were inlined.  Of a null each traps as it did.
;; field and elem end by what the loop itself counts down, through an object
;; that may be the same: 1 is, 0 is not.
;; run: shift 0 => i32:0
;; run: shift 1 => i32:1
;; run: shift 2 => i32:12
;; run: shift 9 => i32:873
;; run: shift 100 => i32:1019800
;; run: shift -1 => trap: null reference
;; run: count 0 => i32:0
;; run: count 1 => i32:7
;; run: count 40 => i32:69700
;; run: count 101 => trap: out of bounds array access
;; run: count -1 => trap: null reference
;; run: table 0 => i32:1000
;; run: table 1 => i32:1003
;; run: table 50 => i32:3600
;; run: table -1 => trap: null reference
;; run: field 0 10 => i32:10
;; run: field 1 10 => i32:5
;; run: field 1 11 => i32:6
;; run: field 1 0 => i32:0
;; run: elem 0 10 => i32:10
;; run: elem 1 10 => i32:5
;; run: elem 1 11 => i32:6
;; run: elem 1 0 => i32:0
;; loop: shift_in ldr\s+w\d+, \[x1, #0x4\]=0
;; loop: count_in ldr\s+w\d+, \[x1, #0x10\]=0
;; loop: table_in ldr\s+w\d+, \[x1, #0x8\]=0
(module
  (type $ints (array (mut i32)))
  (type $obj (struct (field $pad (mut i64)) (field $n (mut i32))))
  (func $made (param $n i32) (result (ref null $ints)) (local $a (ref null $ints)) (local $i i32)
    (if (i32.lt_s (local.get $n) (i32.const 0)) (then (return (ref.null $ints))))
    (local.set $a (array.new_default $ints (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $ints (local.get $a) (local.get $i) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $sum (param $a (ref null $ints)) (result i32) (local $i i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s)
        (i32.mul (i32.add (local.get $i) (i32.const 1)) (array.get $ints (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  ;; the elements from the second on, one place down each
  (func $shift_in (export "shift_in") (param $a (ref null $ints)) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (i32.sub (array.len (local.get $a)) (i32.const 1))))
      (array.set $ints (local.get $a) (local.get $i)
        (array.get $ints (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func $shift (export "shift") (param $n i32) (result i32) (local $a (ref null $ints))
    (local.set $a (call $made (local.get $n)))
    (call $shift_in (local.get $a))
    (call $sum (local.get $a)))
  ;; elements of b, as many as a field says
  (func $count_in (export "count_in") (param $o (ref null $obj)) (param $b (ref null $ints)) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (struct.get $obj $n (local.get $o))))
      (array.set $ints (local.get $b) (local.get $i) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 7)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  ;; a sum in a field, of as many as an array's first element says
  (func $table_in (export "table_in") (param $a (ref null $ints)) (param $o (ref null $obj)) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (array.get $ints (local.get $a) (i32.const 0))))
      (struct.set $obj $n (local.get $o)
        (i32.add (struct.get $obj $n (local.get $o)) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func $count (export "count") (param $n i32) (result i32) (local $b (ref null $ints))
    (local.set $b (array.new_default $ints (i32.const 100)))
    (call $count_in (if (result (ref null $obj)) (i32.lt_s (local.get $n) (i32.const 0))
      (then (ref.null $obj)) (else (struct.new $obj (i64.const 0) (local.get $n)))) (local.get $b))
    (call $sum (local.get $b)))
  (func $table (export "table") (param $n i32) (result i32) (local $o (ref null $obj))
    (local.set $o (struct.new $obj (i64.const 0) (i32.const 1000)))
    (call $table_in (if (result (ref null $ints)) (i32.lt_s (local.get $n) (i32.const 0))
      (then (ref.null $ints)) (else (array.new $ints (local.get $n) (i32.const 2)))) (local.get $o))
    (struct.get $obj $n (local.get $o)))
  (func $field_in (export "field_in") (param $o (ref null $obj)) (param $q (ref null $obj)) (result i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (struct.get $obj $n (local.get $o))))
      (struct.set $obj $n (local.get $q) (i32.sub (struct.get $obj $n (local.get $q)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $i))
  (func $field (export "field") (param $one i32) (param $n i32) (result i32) (local $o (ref null $obj)) (local $q (ref null $obj))
    (local.set $o (struct.new $obj (i64.const 0) (local.get $n)))
    (local.set $q (struct.new $obj (i64.const 0) (local.get $n)))
    (call $field_in (local.get $o)
      (select (result (ref null $obj)) (local.get $o) (local.get $q) (local.get $one))))
  (func $elem_in (export "elem_in") (param $a (ref null $ints)) (param $b (ref null $ints)) (result i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (array.get $ints (local.get $a) (i32.const 1))))
      (array.set $ints (local.get $b) (i32.const 1) (i32.sub (array.get $ints (local.get $b) (i32.const 1)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $i))
  (func $elem (export "elem") (param $one i32) (param $n i32) (result i32) (local $a (ref null $ints)) (local $b (ref null $ints))
    (local.set $a (array.new $ints (local.get $n) (i32.const 2)))
    (local.set $b (array.new $ints (local.get $n) (i32.const 2)))
    (call $elem_in (local.get $a)
      (select (result (ref null $ints)) (local.get $a) (local.get $b) (local.get $one)))))

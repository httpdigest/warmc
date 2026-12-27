;; An object its fields stand in for, made only where it leaves them (opt.c
;; pass_escape), and calls with a handler.  Such a call ends its block, which
;; goes on to the handler as well as past the call: an object the way past
;; it hands on is made on that way, neither behind the call in its block nor
;; for the handler, which has no use for it.
;;
;;   passed  handed on past the call, to where the thrown object arrives too
;;   array   an array of three so
;;   twice   to two places at once: one object still
;;   always  its fields set and read ahead of the call as well, and no way
;;           round the call
;;   whole   the handler traps, so that every way out of the function past
;;           the object needs it: it stays where it was
;;   plain   no handler: made at the end of the block, which goes one way
;;   ahead   the same with no way round it: made there for what is read of its
;;           fields before
;;
;; stats -O1: escape_made=6
;; stats -O2: escape_made=6
;;
;; run: passed 5 0 => i32:36
;; run: passed 5 1 => i32:42
;; run: passed 0 1 => i32:0
;; run: array 5 0 => i32:512
;; run: array 5 1 => i32:9
;; run: array 0 0 => i32:0
;; run: twice 5 0 => i32:1132
;; run: twice 5 1 => i32:-1
;; run: twice 0 1 => i32:30
;; run: always 5 0 => i32:37
;; run: always 5 1 => i32:29
;; run: always 4 0 => i32:15
;; run: whole 5 0 => i32:37
;; run: whole 4 0 => i32:15
;; run: whole 5 1 => trap: unreachable
;; run: whole 0 1 => i32:3
;; run: plain 5 0 => i32:12
;; run: plain 0 0 => i32:0
;; run: ahead 5 0 => i32:37
;; run: ahead 4 0 => i32:15
;; run: ahead 0 0 => i32:3
(module
  (type $B (struct (field $b (mut i32)) (field $c i32)))
  (type $I (array (mut i32)))
  (type $may (func (param i32)))
  (tag $e (param (ref $B)))
  (global $g (ref $B) (struct.new $B (i32.const 1) (i32.const 2)))
  (table $t 2 2 funcref)
  (elem (table $t) (i32.const 0) func $quiet $throws)
  (func $quiet (type $may))
  (func $throws (type $may) (throw $e (struct.new $B (local.get 0) (i32.const 9))))
  ;; o's fields added d times, and an array's elements as digits: 0 for null
  (func $sum (param $o (ref null $B)) (param $d i32) (result i32)
    (if (i32.or (ref.is_null (local.get $o)) (i32.eqz (local.get $d))) (then (return (i32.const 0))))
    (i32.add (i32.add (struct.get $B $b (local.get $o)) (struct.get $B $c (local.get $o)))
             (call $sum (local.get $o) (i32.sub (local.get $d) (i32.const 1)))))
  (func $digits (param $o (ref null $I)) (param $k i32) (param $n i32) (result i32)
    (if (ref.is_null (local.get $o)) (then (return (i32.const 0))))
    (if (i32.eq (local.get $k) (array.len (local.get $o))) (then (return (local.get $n))))
    (call $digits (local.get $o) (i32.add (local.get $k) (i32.const 1))
      (i32.add (i32.mul (local.get $n) (i32.const 10)) (array.get $I (local.get $o) (local.get $k)))))

  (func (export "passed") (param $p i32) (param $i i32) (result i32)
    (local $o (ref $B)) (local $q (ref null $B))
    (local.set $o (struct.new $B (local.get $p) (i32.const 7)))
    (block $end
      (local.set $q
        (block $h (result (ref $B))
          (br_if $end (i32.eqz (local.get $p)))
          (try_table (catch $e $h)
            (call_indirect $t (type $may) (local.get $p) (local.get $i))
            (br $h (local.get $o)))
          (unreachable))))
    (call $sum (local.get $q) (i32.const 3)))

  (func (export "array") (param $p i32) (param $i i32) (result i32)
    (local $o (ref $I)) (local $q (ref null $I))
    (local.set $o (array.new_fixed $I 3 (local.get $p) (i32.const 1) (i32.const 2)))
    (block $end
      (br_if $end (i32.eqz (local.get $p)))
      (block $h
        (try_table (catch_all $h)
          (call_indirect $t (type $may) (local.get $p) (local.get $i))
          (local.set $q (local.get $o))
          (br $end)))
      (return (i32.const 9)))
    (call $digits (local.get $q) (i32.const 0) (i32.const 0)))

  (func (export "twice") (param $p i32) (param $i i32) (result i32)
    (local $o (ref $B)) (local $q (ref null $B)) (local $r (ref null $B))
    (local.set $o (struct.new $B (local.get $p) (i32.const 7)))
    (local.set $r (global.get $g))
    (block $end
      (br_if $end (i32.eqz (local.get $p)))
      (block $h
        (try_table (catch_all $h)
          (call_indirect $t (type $may) (local.get $p) (local.get $i))
          (local.set $q (local.get $o))
          (local.set $r (local.get $o))
          (br $end)))
      (return (i32.const -1)))
    (i32.add (i32.mul (ref.eq (local.get $q) (local.get $r)) (i32.const 1000))
      (i32.add (call $sum (local.get $q) (i32.const 1))
        (i32.mul (call $sum (local.get $r) (i32.const 1)) (i32.const 10)))))

  (func (export "always") (param $p i32) (param $i i32) (result i32)
    (local $o (ref $B)) (local $s i32)
    (local.set $o (struct.new $B (local.get $p) (i32.const 7)))
    (if (i32.and (local.get $p) (i32.const 1))
      (then (struct.set $B $b (local.get $o) (i32.add (local.get $p) (i32.const 10)))))
    (local.set $s (struct.get $B $b (local.get $o)))
    (i32.add (local.get $s)
      (call $sum
        (block $h (result (ref $B))
          (try_table (catch $e $h)
            (call_indirect $t (type $may) (local.get $p) (local.get $i))
            (br $h (local.get $o)))
          (unreachable))
        (i32.const 1))))

  (func (export "whole") (param $p i32) (param $i i32) (result i32)
    (local $o (ref $B)) (local $s i32) (local $q (ref $B))
    (local.set $q (global.get $g))
    (block $end
      (br_if $end (i32.eqz (local.get $p)))
      (local.set $o (struct.new $B (local.get $p) (i32.const 7)))
      (if (i32.and (local.get $p) (i32.const 1))
        (then (struct.set $B $b (local.get $o) (i32.add (local.get $p) (i32.const 10)))))
      (local.set $s (struct.get $B $b (local.get $o)))
      (block $h
        (try_table (catch_all $h)
          (call_indirect $t (type $may) (local.get $p) (local.get $i))
          (local.set $q (local.get $o))
          (br $end)))
      (unreachable))
    (i32.add (local.get $s) (call $sum (local.get $q) (i32.const 1))))

  (func (export "plain") (param $p i32) (param $i i32) (result i32)
    (local $o (ref $B)) (local $q (ref null $B))
    (local.set $o (struct.new $B (local.get $p) (i32.const 7)))
    (if (local.get $p)
      (then
        (call_indirect $t (type $may) (local.get $p) (local.get $i))
        (local.set $q (local.get $o))))
    (call $sum (local.get $q) (i32.const 1)))

  (func (export "ahead") (param $p i32) (param $i i32) (result i32)
    (local $o (ref $B)) (local $s i32) (local $q (ref $B))
    (local.set $q (global.get $g))
    (if (local.get $p)
      (then
        (local.set $o (struct.new $B (local.get $p) (i32.const 7)))
        (if (i32.and (local.get $p) (i32.const 1))
          (then (struct.set $B $b (local.get $o) (i32.add (local.get $p) (i32.const 10)))))
        (local.set $s (struct.get $B $b (local.get $o)))
        (call_indirect $t (type $may) (local.get $p) (local.get $i))
        (local.set $q (local.get $o))))
    (i32.add (local.get $s) (call $sum (local.get $q) (i32.const 1))))
)

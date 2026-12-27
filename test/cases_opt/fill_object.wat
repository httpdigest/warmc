;; Escape analysis, opt.c pass_escape: an array filled with an object, both
;; the function's own.  The array goes, its elements values from there on,
;; and the object, which only some ways need, is made at the array.new, its
;; last use: every element is the object made there, and one for them all
;; (same writes through one and reads through the others).  It is so past a
;; merge (arm, same, merged), in an array that may be null (maybe) or goes
;; round a loop (rounds), under a cast (cast) and where the array itself is
;; made after all, from its elements, by the one way it leaves by (leaves).
;; Neighbours: an object used after the fill, which stays where it is made
;; (later); an array only asked its length (unread); and arrays of numbers,
;; whose fill is the number and not the two words the runtime takes for it.
;;
;; stats -O1: escape_made=10 escape_removed=31
;; stats -O2: escape_made=10 escape_removed=31
;; run: arm 0 0 => i32:0
;; run: arm 1 0 => i32:14
;; run: arm 1 5 => i32:14
;; run: same 0 1 => i32:0
;; run: same 1 0 => i32:1050
;; run: same 1 1 => i32:1050
;; run: merged 0 1 0 => i32:0
;; run: merged 1 0 0 => i32:22
;; run: merged 1 0 1 => i32:22
;; run: merged 1 1 0 => i32:11
;; run: merged 1 1 1 => i32:11
;; run: maybe 0 0 => i32:-1
;; run: maybe 1 0 => i32:-1
;; run: maybe 0 1 => trap: null reference
;; run: maybe 1 1 => i32:9
;; run: cast 0 => i32:0
;; run: cast 5 => i32:15
;; run: rounds 0 => i32:0
;; run: rounds 1 => i32:0
;; run: rounds 10 => i32:36
;; run: leaves 0 => i32:0
;; run: leaves 1 => i32:6
;; run: leaves 2 => i32:106
;; run: later 0 => i32:4
;; run: later 1 => i32:12
;; run: unread 0 => i32:3
;; run: unread 1 => i32:4
;; run: floats 0 0x3ff8000000000000 => i64:0
;; run: floats 1 0x3ff8000000000000 => i64:4613937818241073152
;; run: floats 1 0x8000000000000000 => i64:-9223372036854775808
;; run: singles 1 0x3fc00000 => i32:1077936128
;; run: longs 1 -3 => i64:-6
;; run: vecs 1 5 => i32:10
(module
  (rec
    (type $P (sub (struct (field $x (mut i32)))))
    (type $Q (sub $P (struct (field $x (mut i32)) (field $y (mut i32))))))
  (type $O (array (mut (ref null $P))))
  (type $F (array (mut f64)))
  (type $S (array (mut f32)))
  (type $L (array (mut i64)))
  (type $V (array (mut v128)))
  (global $kept (mut (ref null $O)) (ref.null $O))
  (global $n (mut i32) (i32.const 0))

  (func (export "arm") (param $c i32) (param $d i32) (result i32)
    (local $p (ref null $P)) (local $a (ref null $O))
    (local.set $p (struct.new $P (i32.const 7)))
    (if (i32.eqz (local.get $c)) (then (return (i32.const 0))))
    (local.set $a (array.new $O (local.get $p) (i32.const 3)))
    (if (local.get $d) (then (global.set $n (local.get $d))))
    (i32.add (struct.get $P $x (array.get $O (local.get $a) (i32.const 0)))
             (struct.get $P $x (array.get $O (local.get $a) (i32.const 2)))))

  (func (export "same") (param $c i32) (param $d i32) (result i32)
    (local $p (ref null $P)) (local $a (ref null $O))
    (local.set $p (struct.new $P (i32.const 7)))
    (if (i32.eqz (local.get $c)) (then (return (i32.const 0))))
    (local.set $a (array.new $O (local.get $p) (i32.const 3)))
    (if (local.get $d) (then (global.set $n (local.get $d))))
    (struct.set $P $x (array.get $O (local.get $a) (i32.const 1)) (i32.const 25))
    (i32.add
      (i32.add (struct.get $P $x (array.get $O (local.get $a) (i32.const 0)))
               (struct.get $P $x (array.get $O (local.get $a) (i32.const 2))))
      (i32.mul (i32.const 1000)
        (ref.eq (array.get $O (local.get $a) (i32.const 0)) (array.get $O (local.get $a) (i32.const 2))))))

  ;; the object a merge of two
  (func (export "merged") (param $c i32) (param $e i32) (param $d i32) (result i32)
    (local $p (ref null $P)) (local $a (ref null $O))
    (if (local.get $e)
      (then (local.set $p (struct.new $P (i32.const 5))))
      (else (local.set $p (struct.new $P (i32.const 10)))))
    (struct.set $P $x (local.get $p) (i32.add (struct.get $P $x (local.get $p)) (i32.const 1)))
    (if (i32.eqz (local.get $c)) (then (return (i32.const 0))))
    (local.set $a (array.new $O (local.get $p) (i32.const 2)))
    (if (local.get $d) (then (global.set $n (local.get $d))))
    (i32.sub
      (i32.mul (i32.const 2) (struct.get $P $x (array.get $O (local.get $a) (i32.const 1))))
      (i32.ne (local.get $e) (i32.const 0))))

  (func (export "maybe") (param $c i32) (param $d i32) (result i32)
    (local $p (ref null $P)) (local $a (ref null $O))
    (local.set $p (struct.new $P (i32.const 9)))
    (if (local.get $c) (then (local.set $a (array.new $O (local.get $p) (i32.const 3)))))
    (if (i32.eqz (local.get $d)) (then (return (i32.const -1))))
    (struct.get $P $x (array.get $O (local.get $a) (i32.const 1))))

  (func (export "cast") (param $c i32) (result i32)
    (local $q (ref null $Q)) (local $a (ref null $O))
    (local.set $q (struct.new $Q (i32.const 5) (i32.const 6)))
    (if (i32.eqz (local.get $c)) (then (return (i32.const 0))))
    (struct.set $Q $y (local.get $q) (i32.const 10))
    (local.set $a (array.new $O (ref.cast (ref $P) (local.get $q)) (i32.const 2)))
    (i32.add
      (struct.get $P $x (array.get $O (local.get $a) (i32.const 0)))
      (struct.get $Q $y (ref.cast (ref $Q) (array.get $O (local.get $a) (i32.const 1))))))

  ;; an object every round, and every third an array of it, read until the next
  (func (export "rounds") (param $n i32) (result i32)
    (local $p (ref null $P)) (local $a (ref null $O)) (local $i i32) (local $s i32)
    (block $out
      (loop $l
        (br_if $out (i32.ge_u (local.get $i) (local.get $n)))
        (local.set $p (struct.new $P (local.get $i)))
        (if (i32.eqz (i32.rem_u (local.get $i) (i32.const 3)))
          (then (local.set $a (array.new $O (local.get $p) (i32.const 4)))))
        (local.set $s (i32.add (local.get $s)
          (struct.get $P $x (array.get $O (local.get $a) (i32.const 3)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (local.get $s))

  (func (export "leaves") (param $c i32) (result i32)
    (local $p (ref null $P)) (local $a (ref null $O))
    (local.set $p (struct.new $P (i32.const 3)))
    (if (i32.eqz (local.get $c)) (then (return (i32.const 0))))
    (local.set $a (array.new $O (local.get $p) (i32.const 2)))
    (if (i32.eq (local.get $c) (i32.const 2))
      (then
        (array.set $O (local.get $a) (i32.const 0) (struct.new $P (i32.const 103)))
        (global.set $kept (local.get $a))
        (return (i32.add (struct.get $P $x (array.get $O (global.get $kept) (i32.const 0)))
                         (struct.get $P $x (array.get $O (global.get $kept) (i32.const 1)))))))
    (i32.add (struct.get $P $x (array.get $O (local.get $a) (i32.const 0)))
             (struct.get $P $x (array.get $O (local.get $a) (i32.const 1)))))

  (func (export "later") (param $c i32) (result i32)
    (local $p (ref null $P)) (local $a (ref null $O))
    (local.set $p (struct.new $P (i32.const 4)))
    (if (i32.eqz (local.get $c)) (then (return (struct.get $P $x (local.get $p)))))
    (local.set $a (array.new $O (local.get $p) (i32.const 2)))
    (struct.set $P $x (local.get $p) (i32.const 6))
    (i32.add (struct.get $P $x (array.get $O (local.get $a) (i32.const 0)))
             (struct.get $P $x (array.get $O (local.get $a) (i32.const 1)))))

  (func (export "unread") (param $c i32) (result i32)
    (local $p (ref null $P)) (local $a (ref null $O))
    (local.set $p (struct.new $P (i32.const 3)))
    (if (local.get $c)
      (then
        (local.set $a (array.new $O (local.get $p) (i32.const 3)))
        (return (i32.add (array.len (local.get $a)) (i32.const 1)))))
    (struct.get $P $x (local.get $p)))

  (func (export "floats") (param $c i32) (param $v f64) (result i64) (local $a (ref null $F))
    (local.set $a (array.new $F (local.get $v) (i32.const 3)))
    (if (i32.eqz (local.get $c)) (then (return (i64.const 0))))
    (i64.reinterpret_f64
      (f64.add (array.get $F (local.get $a) (i32.const 0)) (array.get $F (local.get $a) (i32.const 2)))))
  (func (export "singles") (param $c i32) (param $v f32) (result i32) (local $a (ref null $S))
    (local.set $a (array.new $S (local.get $v) (i32.const 3)))
    (if (i32.eqz (local.get $c)) (then (return (i32.const 0))))
    (i32.reinterpret_f32
      (f32.add (array.get $S (local.get $a) (i32.const 0)) (array.get $S (local.get $a) (i32.const 2)))))
  (func (export "longs") (param $c i32) (param $v i64) (result i64) (local $a (ref null $L))
    (local.set $a (array.new $L (local.get $v) (i32.const 3)))
    (if (i32.eqz (local.get $c)) (then (return (i64.const 0))))
    (i64.add (array.get $L (local.get $a) (i32.const 0)) (array.get $L (local.get $a) (i32.const 2))))
  (func (export "vecs") (param $c i32) (param $v i32) (result i32) (local $a (ref null $V))
    (local.set $a (array.new $V (i32x4.splat (local.get $v)) (i32.const 3)))
    (if (i32.eqz (local.get $c)) (then (return (i32.const 0))))
    (i32x4.extract_lane 3
      (i32x4.add (array.get $V (local.get $a) (i32.const 0)) (array.get $V (local.get $a) (i32.const 2))))))

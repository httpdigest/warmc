;; Where what a test or an access says of an index holds (opt.c rp_facts,
;; rp_index): in the blocks behind it, and in its own block after it.
;;
;; arms: x < len is tested in one arm, whose read needs no check; the other
;; arm's does, though the test comes before it in the dominator tree's walk.
;; past: the same test in an arm that is over, and x < 100 after it, which
;; says nothing of the array: the read there is checked.  order: a[x - 1]
;; is read before a[x] is, and keeps its check: that x is below the length
;; is known only from the second read on, and the third needs none.  deep:
;; the read's own block has no fact, and the last ones walked before it are
;; two tests down in arms that are over; the test ahead of the arms has.
;; Answers from test/wateval.py.
;;
;; stats -O2: bce_ranges=7
;;
;; run: arms 8 3 0 => i32:50
;; run: arms 8 8 0 => i32:0
;; run: arms 8 7 1 => i32:154
;; run: arms 8 8 1 => trap: out of bounds array access
;; run: arms 8 -1 1 => trap: out of bounds array access
;; run: past 8 3 0 => i32:60
;; run: past 8 3 1 => i32:10
;; run: past 8 8 0 => trap: out of bounds array access
;; run: past 8 8 1 => trap: out of bounds array access
;; run: past 8 100 0 => i32:0
;; run: order 8 1 => i32:6
;; run: order 8 7 => i32:60
;; run: order 8 8 => trap: out of bounds array access
;; run: order 8 9 => trap: out of bounds array access
;; run: order 8 0 => i32:0
;; run: deep 12 3 0 => i32:2010
;; run: deep 12 8 1 => i32:1028
;; run: deep 12 2 1 => i32:1007
;; run: deep 12 11 0 => i32:2037
;; run: deep 12 12 0 => i32:0
(module
  (type $A (array (mut i32)))
  (func $made (param $n i32) (result (ref $A)) (local $a (ref $A)) (local $i i32)
    (local.set $a (array.new_default $A (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $A (local.get $a) (local.get $i) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))

  (func $arms_ (param $a (ref $A)) (param $x i32) (param $c i32) (result i32) (local $s i32)
    (if (i32.eqz (local.get $c))
      (then
        (if (i32.lt_u (local.get $x) (array.len (local.get $a)))
          (then (local.set $s (i32.mul (array.get $A (local.get $a) (local.get $x)) (i32.const 5))))))
      (else
        (local.set $s (i32.mul (array.get $A (local.get $a) (local.get $x)) (i32.const 7)))))
    (local.get $s))
  (func (export "arms") (param $n i32) (param $x i32) (param $c i32) (result i32)
    (call $arms_ (call $made (local.get $n)) (local.get $x) (local.get $c)))

  (func $past_ (param $a (ref $A)) (param $x i32) (param $c i32) (result i32) (local $s i32)
    (if (i32.eqz (local.get $c))
      (then
        (if (i32.lt_u (local.get $x) (array.len (local.get $a)))
          (then (local.set $s (i32.mul (array.get $A (local.get $a) (local.get $x)) (i32.const 5)))))))
    (if (i32.lt_u (local.get $x) (i32.const 100))
      (then
        (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $x))))))
    (local.get $s))
  (func (export "past") (param $n i32) (param $x i32) (param $c i32) (result i32)
    (call $past_ (call $made (local.get $n)) (local.get $x) (local.get $c)))

  (func $order_ (param $a (ref $A)) (param $b (ref $A)) (param $x i32) (result i32) (local $s i32)
    (if (i32.gt_s (local.get $x) (i32.const 0))
      (then
        (local.set $s (array.get $A (local.get $a) (i32.sub (local.get $x) (i32.const 1))))
        (array.set $A (local.get $b) (i32.const 0) (local.get $s))
        (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (local.get $x))))
        (local.set $s (i32.add (local.get $s) (array.get $A (local.get $a) (i32.sub (local.get $x) (i32.const 1)))))))
    (local.get $s))
  (func (export "order") (param $n i32) (param $x i32) (result i32)
    (call $order_ (call $made (local.get $n)) (call $made (i32.const 1)) (local.get $x)))

  (func $deep_ (param $a (ref $A)) (param $b (ref $A)) (param $x i32) (param $c i32) (result i32) (local $s i32)
    (if (i32.lt_u (local.get $x) (array.len (local.get $a)))
      (then
        (if (local.get $c)
          (then
          (if (i32.lt_s (local.get $x) (i32.const 5))
            (then (if (i32.lt_s (local.get $x) (i32.const 3))
              (then (array.set $A (local.get $b) (i32.const 0) (i32.const 1000)))
              (else (array.set $A (local.get $b) (i32.const 0) (i32.const 1001)))))
            (else (if (i32.lt_s (local.get $x) (i32.const 7))
              (then (array.set $A (local.get $b) (i32.const 0) (i32.const 1002)))
              (else (array.set $A (local.get $b) (i32.const 0) (i32.const 1003)))))))
          (else
          (if (i32.lt_s (local.get $x) (i32.const 8))
            (then (if (i32.lt_s (local.get $x) (i32.const 5))
              (then (array.set $A (local.get $b) (i32.const 0) (i32.const 2000)))
              (else (array.set $A (local.get $b) (i32.const 0) (i32.const 2001)))))
            (else (if (i32.lt_s (local.get $x) (i32.const 11))
              (then (array.set $A (local.get $b) (i32.const 0) (i32.const 2002)))
              (else (array.set $A (local.get $b) (i32.const 0) (i32.const 2003))))))))
        (local.set $s (i32.add (array.get $A (local.get $b) (i32.const 0)) (array.get $A (local.get $a) (local.get $x))))))
    (local.get $s))
  (func (export "deep") (param $n i32) (param $x i32) (param $c i32) (result i32)
    (call $deep_ (call $made (local.get $n)) (call $made (i32.const 1)) (local.get $x) (local.get $c)))
)

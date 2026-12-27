;; What a loop carries round for no one: a param that feeds only itself, or
;; other such params, by whatever arithmetic, is gone, and what computes
;; only it (opt.c pass_dead_params).  An unread instruction is pass_dce's
;; and a param nothing reads prune_params', but the instruction is read, by
;; the param, and the param by the instruction.
;;
;;   counter  one that adds up and an i64 one beside the loop's own: 2 go
;;   swap     two that change places every round: 2
;;   nested   one carried through two loops and past the inner one: the
;;            param of each loop, 2
;;   ways     set differently on the two ways through the loop's body and by
;;            the arms of a br_table: the loop's, and the merges', 3
;;   caught   handed to a handler that jumps back into the loop, 2
;;   vec      one no vector lane could hold, by the sum of a table: 1.  The
;;            loop is vectorised only without it, and what is ahead of it
;;            makes the sum's first vector, no vector of counters, which
;;            nothing reads: one dup
;;   both     a param the dead one reads, which the answer needs, stays: 1
;;
;; and what looks like one and is not:
;;
;;   load     the dead one's next value is loaded: it goes, 1, but the load
;;            may trap, and its address, a param, is read by it
;;   divide   it is divided by a param that gets to 0
;;   out      read past the loop on the one way out that is seldom taken
;;   store    what is stored in the loop
;;
;; Answers worked out by hand, or with Python from the formulas in the
;; comments.
;;
;; stats -O2 -fno-unroll -fno-vectorize: dead_params=14
;; stats -O2 -fno-dce: dead_params=0
;; shape: ways eor=0
;; shape: vec addv.4s=1
;; shape: vec dup.4s=1
;;
;; run: counter 0 => i32:0
;; run: counter 1 => i32:0
;; run: counter 10 => i32:745908745
;; run: swap 0 => i32:1
;; run: swap 7 => i32:28
;; run: nested 3 => i32:18
;; run: nested 5 => i32:75
;; run: ways 0 => i32:0
;; run: ways 9 => i32:36
;; run: caught 6 => i32:21
;; run: caught 0 => i32:1
;; run: vec 9 => i32:45
;; run: vec 1 => i32:1
;; run: both 5 => i32:32
;; run: load 4 => i32:4
;; run: load 16383 => i32:16383
;; run: load 16385 => trap: out of bounds memory access
;; run: divide 3 => trap: integer divide by zero
;; run: divide -3 => i32:0
;; run: out 5 => i32:5
;; run: out 20 => i32:1023
;; run: store 5 => i32:10
(module
  (type $may (func (param i32)))
  (tag $e)
  (memory 1 1)
  (table $t 2 2 funcref)
  (elem (table $t) (i32.const 0) func $quiet $throws)
  (func $quiet (type $may))
  (func $throws (type $may) (throw $e))

  ;; s = s * 31 ^ i
  (func $counter (export "counter") (param $n i32) (result i32)
    (local $i i32) (local $dead i32) (local $s i32) (local $x i64)
    (loop $L
      (local.set $s (i32.xor (i32.mul (local.get $s) (i32.const 31)) (local.get $i)))
      (local.set $dead (i32.add (i32.mul (local.get $dead) (i32.const 7)) (local.get $s)))
      (local.set $x (i64.add (local.get $x) (i64.const 5)))
      (br_if $L (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s))
  ;; 1 + 2 + ... + n, or 1
  (func $swap (export "swap") (param $n i32) (result i32)
    (local $a i32) (local $b i32) (local $x i32) (local $s i32) (local $i i32)
    (local.set $a (local.get $n))
    (loop $L
      (local.set $x (local.get $a))
      (local.set $a (i32.add (local.get $b) (local.get $n)))
      (local.set $b (i32.mul (local.get $x) (i32.const 3)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (local.get $i)))
      (br_if $L (i32.lt_s (local.get $i) (local.get $n))))
    (local.get $s))
  ;; n rounds of the sum of 1..n
  (func $nested (export "nested") (param $n i32) (result i32)
    (local $i i32) (local $j i32) (local $s i32) (local $dead i32)
    (loop $L
      (local.set $j (i32.const 0))
      (loop $M
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (local.set $s (i32.add (local.get $s) (local.get $j)))
        (local.set $dead (i32.xor (i32.mul (local.get $dead) (i32.const 5)) (local.get $s)))
        (br_if $M (i32.lt_s (local.get $j) (local.get $n))))
      (local.set $dead (i32.sub (local.get $dead) (local.get $i)))
      (br_if $L (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s))
  ;; 0 + 1 + ... + n-1
  (func $ways (export "ways") (param $n i32) (result i32)
    (local $i i32) (local $s i32) (local $dead i32)
    (block $out
      (loop $L
        (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
        (if (i32.and (local.get $i) (i32.const 1))
          (then (call $eat (local.get $i)) (local.set $dead (i32.add (local.get $dead) (local.get $s))))
          (else (local.set $dead (i32.mul (local.get $dead) (i32.const 3)))))
        (block $z (block $y (block $x
              (br_table $x $y $z (i32.rem_u (local.get $i) (i32.const 3))))
            (call $eat (i32.const 1))
            (local.set $dead (i32.xor (local.get $dead) (i32.const 77)))
            (br $z))
          (call $eat (i32.const 2))
          (local.set $dead (i32.sub (local.get $dead) (i32.const 9))))
        (local.set $s (i32.add (local.get $s) (local.get $i)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $L)))
    (local.get $s))
  (func $eat (param $x i32) (i32.store (i32.const 64) (local.get $x)))
  ;; 1 + 2 + ... + n, or 1; every odd round throws
  (func $caught (export "caught") (param $n i32) (result i32)
    (local $i i32) (local $s i32) (local $dead i32)
    (loop $L
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (local.get $i)))
      (block $h
        (try_table (catch_all $h)
          (local.set $dead (i32.add (local.get $dead) (i32.const 3)))
          (call_indirect $t (type $may) (i32.const 0) (i32.and (local.get $i) (i32.const 1)))
          (local.set $dead (i32.mul (local.get $dead) (i32.const 5)))
          (call_indirect $t (type $may) (i32.const 0) (i32.const 0))))
      (br_if $L (i32.lt_s (local.get $i) (local.get $n))))
    (local.get $s))
  ;; 2^n; the dead one adds up every power
  ;; 1 + 2 + ... + n, up to 9
  (data (i32.const 1024) "\01\00\00\00\02\00\00\00\03\00\00\00\04\00\00\00\05\00\00\00\06\00\00\00\07\00\00\00\08\00\00\00\09")
  (func $vec (export "vec") (param $n i32) (result i32)
    (local $s i32) (local $dead i32) (local $i i32) (local $v i32)
    (loop $L
      (local.set $v (i32.load offset=1024 (i32.shl (local.get $i) (i32.const 2))))
      (local.set $dead (i32.xor (i32.mul (local.get $dead) (i32.const 3)) (local.get $v)))
      (local.set $s (i32.add (local.get $s) (local.get $v)))
      (br_if $L (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s))
  (func $both (export "both") (param $n i32) (result i32)
    (local $p i32) (local $dead i32)
    (local.set $p (i32.const 1))
    (loop $L
      (local.set $dead (i32.add (local.get $dead) (local.get $p)))
      (local.set $p (i32.shl (local.get $p) (i32.const 1)))
      (br_if $L (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $p))

  ;; the last word is at 65532, the 16384th
  (func $load (export "load") (param $n i32) (result i32)
    (local $i i32) (local $at i32) (local $dead i32)
    (loop $L
      (local.set $dead (i32.add (local.get $dead) (i32.load (local.get $at))))
      (local.set $at (i32.add (local.get $at) (i32.const 4)))
      (br_if $L (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $i))
  ;; divides by d, d - 1, ...; counts up from a negative d
  (func $divide (export "divide") (param $d i32) (result i32)
    (local $dead i32) (local $i i32)
    (local.set $dead (i32.const 1000))
    (loop $L
      (local.set $dead (i32.div_u (local.get $dead) (local.get $d)))
      (local.set $d (i32.sub (local.get $d) (i32.const 1)))
      (br_if $L (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 6))))
    (i32.const 0))
  ;; i where n is under 10, else 2^10 - 1
  (func $out (export "out") (param $n i32) (result i32)
    (local $i i32) (local $x i32)
    (loop $L
      (local.set $x (i32.add (i32.shl (local.get $x) (i32.const 1)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.eq (local.get $i) (i32.const 10)) (then (return (local.get $x))))
      (br_if $L (i32.lt_s (local.get $i) (local.get $n))))
    (local.get $i))
  ;; 0 + 1 + ... + n-1, from memory
  (func $store (export "store") (param $n i32) (result i32)
    (local $i i32) (local $x i32)
    (loop $L
      (i32.store (i32.const 32) (local.tee $x (i32.add (local.get $x) (local.get $i))))
      (br_if $L (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.load (i32.const 32)))
)

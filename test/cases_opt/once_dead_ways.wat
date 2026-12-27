;; A loop split for its calls of a class initializer (opt.c pass_once) in a
;; function whose first block ends in a call with a handler.  Where the two
;; loops' values meet, a way in that nothing takes any more is handed a
;; zero (td_repair), which is made in that first block: ahead of the call,
;; which has to stay the block's last.
;;
;; The next cleanup drops the zeros.  The inliner comes before it, and takes
;; a call's handler along only where the call ends its block: here a call
;; whose target is known from the same round on.
;;
;;   once    the loop's product and sum, read behind an if that is never
;;           taken: the block in it still leads to where they are read
;;   wide    the same in i64
;;   plain   a function that makes no such call
;;
;; $zero is 0 to a compiler that looks: the first round of the pass, which
;; does not, leaves the loop for the reference read in that if.  The loops
;; go from i down a chain of bytes in memory, each the address before, with
;; the sum of 3 i.  The call throws p where that is 1000 or more.
;;
;; stats -O2: once_looped=3
;;
;; run: once 0 5 => i32:48
;; run: once 0 0 => i32:0
;; run: once 0 1 => i32:6
;; run: once 1000 5 => i32:-1000
;; run: wide 0 5 => i64:48
;; run: wide 1001 5 => i64:-1001
;; run: plain 5 => i32:48
(module
  (type $vf (func))
  (type $t (func (param i32)))
  (tag $e (param i32))
  (table $refs 2 2 funcref)
  (elem (table $refs) (i32.const 0) func $may $may)
  (memory 1)
  (data (i32.const 0) "\00\00\01\02\03\04\05\06\07\08\09")
  (global $count (mut i32) (i32.const 0))
  (elem declare func $dummy $init $may $other)
  (global $once (mut (ref null $vf)) (ref.func $init))
  (func $dummy (type $vf))
  (func $init (type $vf)
    (global.set $once (ref.func $dummy))
    (global.set $count (i32.add (global.get $count) (i32.const 1))))
  (func $may (type $t)
    (if (i32.ge_s (local.get 0) (i32.const 1000)) (then (throw $e (local.get 0)))))
  (func $other (type $t) (global.set $count (local.get 0)))

  (func (export "once") (param $p i32) (param $i i32) (result i32)
    (local $s i32) (local $zero i32) (local $v i32) (local $r funcref)
    (block $on
      (block $h (result i32)
        (try_table (catch $e $h)
          (call_ref $t (local.get $p)
            (select (result (ref $t)) (ref.func $may) (ref.func $other) (i32.eqz (local.get $zero)))))
        (br $on))
      (return (i32.mul (i32.const -1))))
    (loop $l
      (call_ref $vf (global.get $once))
      (local.set $v (i32.mul (local.get $i) (i32.const 3)))
      (local.set $r (table.get $refs (i32.and (local.get $i) (i32.const 1))))
      (local.set $s (i32.add (local.get $s) (local.get $v)))
      (br_if $l (local.tee $i (i32.load8_u (local.get $i)))))
    (if (local.get $zero) (then (table.set $refs (i32.const 1) (local.get $r))))
    (i32.add (local.get $v) (local.get $s)))
  (func (export "wide") (param $p i32) (param $i i32) (result i64)
    (local $s i64) (local $zero i32) (local $v i64) (local $r funcref)
    (block $on
      (block $h (result i32)
        (try_table (catch $e $h)
          (call_ref $t (local.get $p)
            (select (result (ref $t)) (ref.func $may) (ref.func $other) (i32.eqz (local.get $zero)))))
        (br $on))
      (local.set $i)
      (return (i64.sub (i64.const 0) (i64.extend_i32_u (local.get $i)))))
    (loop $l
      (call_ref $vf (global.get $once))
      (local.set $v (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 3)))
      (local.set $r (table.get $refs (i32.and (local.get $i) (i32.const 1))))
      (local.set $s (i64.add (local.get $s) (local.get $v)))
      (br_if $l (local.tee $i (i32.load8_u (local.get $i)))))
    (if (local.get $zero) (then (table.set $refs (i32.const 1) (local.get $r))))
    (i64.add (local.get $v) (local.get $s)))
  (func (export "plain") (param $i i32) (result i32)
    (local $s i32) (local $zero i32) (local $v i32) (local $r funcref)
    (loop $l
      (call_ref $vf (global.get $once))
      (local.set $v (i32.mul (local.get $i) (i32.const 3)))
      (local.set $r (table.get $refs (i32.and (local.get $i) (i32.const 1))))
      (local.set $s (i32.add (local.get $s) (local.get $v)))
      (br_if $l (local.tee $i (i32.load8_u (local.get $i)))))
    (if (local.get $zero) (then (table.set $refs (i32.const 1) (local.get $r))))
    (i32.add (local.get $v) (local.get $s)))
)

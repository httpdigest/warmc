;; A loop right behind a call with a handler reads a constant of two
;; instructions, which is copied into the block over the loop (codegen.c
;; loop_consts): the block of the call, once the function of the two is
;; inlined into a try.  The copy goes ahead of the call, which has to stay
;; its block's last: only there is it given its handler.
;;
;;   caught   the function's one call, with its one handler
;;   nearest  the same in a function called from another try: what is thrown
;;            goes to the handler nearest the call, not to the next one out
;;   edge     the constant handed to the loop's merge along an edge
;;   states   two calls in the try: the handler reads a local the second
;;            finds changed
;;   apart    the call and the loop both in the try: the loop has a block of
;;            its own ahead of it
;;
;; Each loop goes from i down a chain of bytes in memory, each the address
;; before, so that no pass can count its rounds.  The call throws p where
;; that is 1000 or more.  One copy for each loop, those of the four functions
;; inlined too, compiled by themselves, among them.
;;
;; stats -O2 a64: loop_consts=9
;;
;; run: caught 0 3 => i32:-1565531488
;; run: caught 1000 3 => i32:-1000
;; run: caught 1001 0 => i32:-1001
;; run: nearest 0 3 => i32:-1783143162
;; run: nearest 1000 3 => i32:-1000
;; run: edge 0 6 => i32:35785775
;; run: edge 1000 6 => i32:-1000
;; run: states 0 0 4 => i32:1742871474
;; run: states 0 1000 4 => i32:10051000
;; run: states 1000 0 4 => i32:121000
;; run: apart 0 3 => i32:-1565531488
;; run: apart 1000 3 => i32:-1000
(module
  (type $t (func (param i32)))
  (type $r (func (param i32 i32) (result i32)))
  (tag $e (param i32))
  (table $tab 2 2 funcref)
  (table $rs 2 2 funcref)
  (elem (table $tab) (i32.const 0) func $may $may)
  (elem (table $rs) (i32.const 0) func $inner $inner)
  (memory 1)
  (data (i32.const 0) "\00\00\01\02\03\04\05\06\07\08\09")
  (func $may (type $t)
    (if (i32.ge_s (local.get 0) (i32.const 1000)) (then (throw $e (local.get 0)))))

  (func $mix (param $p i32) (param $i i32) (result i32) (local $s i32)
    (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40)))
    (loop $l
      (local.set $s (i32.xor (i32.mul (local.get $s) (i32.const 0x12345679)) (local.get $i)))
      (br_if $l (local.tee $i (i32.load8_u (local.get $i)))))
    (local.get $s))
  (func $mix2 (param $p i32) (param $i i32) (result i32) (local $s i32)
    (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40)))
    (loop $l
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 0x23456789)) (local.get $i)))
      (br_if $l (local.tee $i (i32.load8_u (local.get $i)))))
    (local.get $s))
  (func $mix3 (param $p i32) (param $i i32) (result i32) (local $s i32) (local $t i32)
    (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40)))
    (loop $l
      (local.set $t (local.get $i))
      (if (i32.and (local.get $i) (i32.const 1))
        (then (local.set $t (i32.const 0x60011)) (i32.store (i32.const 64) (local.get $i))))
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (local.get $t)))
      (br_if $l (local.tee $i (i32.load8_u (local.get $i)))))
    (local.get $s))
  (func $mix4 (param $p i32) (param $i i32) (result i32) (local $s i32)
    (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40)))
    (loop $l
      (local.set $s (i32.sub (i32.mul (local.get $s) (i32.const 0x3456789b)) (local.get $i)))
      (br_if $l (local.tee $i (i32.load8_u (local.get $i)))))
    (local.get $s))

  (func (export "caught") (param $p i32) (param $i i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $mix (local.get $p) (local.get $i))))
      (unreachable))
    (i32.mul (i32.const -1)))
  (func $inner (type $r)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $mix2 (local.get 0) (local.get 1))))
      (unreachable))
    (i32.mul (i32.const -1)))
  (func (export "nearest") (param $p i32) (param $i i32) (result i32)
    (block $h
      (try_table (catch_all $h)
        (return (call_indirect $rs (type $r) (local.get $p) (local.get $i) (i32.load (i32.const 40)))))
      (unreachable))
    (i32.const 7))
  (func (export "edge") (param $p i32) (param $i i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $mix3 (local.get $p) (local.get $i))))
      (unreachable))
    (i32.mul (i32.const -1)))
  (func (export "states") (param $p i32) (param $q i32) (param $i i32) (result i32) (local $n i32)
    (local.set $n (i32.mul (local.get $i) (i32.const 3)))
    (block $h (result i32)
      (try_table (catch $e $h)
        (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40)))
        (local.set $n (i32.add (local.get $q) (i32.const 5)))
        (return (call $mix4 (local.get $q) (local.get $i))))
      (unreachable))
    (i32.add (i32.mul (local.get $n) (i32.const 10000))))
  (func (export "apart") (param $p i32) (param $i i32) (result i32) (local $s i32)
    (block $h (result i32)
      (try_table (catch $e $h)
        (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40)))
        (loop $l
          (local.set $s (i32.xor (i32.mul (local.get $s) (i32.const 0x12345679)) (local.get $i)))
          (br_if $l (local.tee $i (i32.load8_u (local.get $i)))))
        (return (local.get $s)))
      (unreachable))
    (i32.mul (i32.const -1)))
)

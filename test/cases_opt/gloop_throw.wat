;; A global a loop keeps in a register (gloop, opt.c pass_global_loop) where
;; a throw leaves the loop.  Each loop takes 16 from the global, stores what
;; that gives and puts the 16 back, as code with a stack in memory moves its
;; pointer; round the loop the global is what it was, and nothing need be
;; written.  An exit into a block that only traps needs no write either, and
;; a throw is built as the throw and a trap -- but whoever catches it reads
;; the global.
;;
;;   leaves    a throw between the two, caught by the caller
;;   rethrows  a throw_ref there
;;   catches   caught in the function itself, behind the loop
;;   evens     a throw behind both: the global is what memory has, and stays
;;             in a register
;;   traps     an unreachable between the two: nothing reads the global after
;;
;; stats -O2: gloop=2
;;
;; run: leaves 5 100 => i32:50984
;; run: leaves 1 1 => i32:10984
;; run: leaves 100 100 => i32:1000984
;; run: leaves 101 100 => i32:1000
;; run: leaves 0 3 => i32:1000
;; run: rethrows 5 100 => i32:70984
;; run: rethrows 1 1 => i32:70984
;; run: rethrows 4 3 => i32:1000
;; run: catches 5 100 => i32:50984
;; run: catches 1 1 => i32:10984
;; run: catches 4 3 => i32:1000
;; run: evens 5 100 => i32:51000
;; run: evens 1 1 => i32:11000
;; run: evens 4 3 => i32:1000
;; run: traps 5 100 => trap: unreachable
;; run: traps 4 3 => i32:1000
(module
  (type $f (func (param i32 i32)))
  (tag $e (param i32))
  (global $g (mut i32) (i32.const 0))
  (global $last (mut exnref) (ref.null exn))
  (memory 1)
  (data (i32.const 1000) "\00\01\02\03")
  (table 4 funcref)
  (elem (i32.const 0) $leaves $rethrows $evens $traps)

  (func $leaves (type $f) (local $i i32)
    (loop $l
      (global.set $g (i32.sub (global.get $g) (i32.const 16)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (global.get $g))
      (if (i32.eq (local.get $i) (local.get 0)) (then (throw $e (local.get $i))))
      (global.set $g (i32.add (global.get $g) (i32.const 16)))
      (br_if $l (i32.lt_s (local.get $i) (local.get 1)))))
  (func $rethrows (type $f) (local $i i32) (local $x exnref)
    (local.set $x (global.get $last))
    (loop $l
      (global.set $g (i32.sub (global.get $g) (i32.const 16)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (global.get $g))
      (if (i32.eq (local.get $i) (local.get 0)) (then (throw_ref (local.get $x))))
      (global.set $g (i32.add (global.get $g) (i32.const 16)))
      (br_if $l (i32.lt_s (local.get $i) (local.get 1)))))
  (func $evens (type $f) (local $i i32)
    (loop $l
      (global.set $g (i32.sub (global.get $g) (i32.const 16)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (global.get $g))
      (global.set $g (i32.add (global.get $g) (i32.const 16)))
      (if (i32.eq (local.get $i) (local.get 0)) (then (throw $e (local.get $i))))
      (br_if $l (i32.lt_s (local.get $i) (local.get 1)))))
  (func $traps (type $f) (local $i i32)
    (loop $l
      (global.set $g (i32.sub (global.get $g) (i32.const 16)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (global.get $g))
      (if (i32.eq (local.get $i) (local.get 0)) (then (unreachable)))
      (global.set $g (i32.add (global.get $g) (i32.const 16)))
      (br_if $l (i32.lt_s (local.get $i) (local.get 1)))))

  ;; 10000 times what was thrown and the global: 1000 where nothing was.  The
  ;; function is the k-th of the table, k read from memory, which keeps it
  ;; out of line
  (func $catch (param $n i32) (param $m i32) (param $k i32) (result i32)
    (global.set $g (i32.const 1000))
    (block $h (result i32)
      (try_table (catch $e $h)
        (call_indirect (type $f) (local.get $n) (local.get $m)
          (i32.load8_u offset=1000 (local.get $k))))
      (return (global.get $g)))
    (i32.add (i32.mul (i32.const 10000)) (global.get $g)))
  (func (export "leaves") (param $n i32) (param $m i32) (result i32)
    (call $catch (local.get $n) (local.get $m) (i32.const 0)))
  (func (export "rethrows") (param $n i32) (param $m i32) (result i32)
    (block $h (result i32 exnref)
      (try_table (catch_ref $e $h) (throw $e (i32.const 7)))
      (unreachable))
    (global.set $last)
    (drop)
    (call $catch (local.get $n) (local.get $m) (i32.const 1)))
  (func (export "evens") (param $n i32) (param $m i32) (result i32)
    (call $catch (local.get $n) (local.get $m) (i32.const 2)))
  (func (export "traps") (param $n i32) (param $m i32) (result i32)
    (call $catch (local.get $n) (local.get $m) (i32.const 3)))

  (func (export "catches") (param $n i32) (param $m i32) (result i32) (local $i i32)
    (global.set $g (i32.const 1000))
    (block $h (result i32 exnref)
      (try_table (catch_ref $e $h)
        (loop $l
          (global.set $g (i32.sub (global.get $g) (i32.const 16)))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (i32.store (i32.shl (local.get $i) (i32.const 2)) (global.get $g))
          (if (i32.eq (local.get $i) (local.get $n)) (then (throw $e (local.get $i))))
          (global.set $g (i32.add (global.get $g) (i32.const 16)))
          (br_if $l (i32.lt_s (local.get $i) (local.get $m)))))
      (return (global.get $g)))
    (global.set $last)
    (i32.add (i32.mul (i32.const 10000)) (global.get $g)))
)

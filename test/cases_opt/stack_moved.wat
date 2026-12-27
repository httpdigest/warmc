;; -fdead-frames (opt.c df_scan): what a function's values are addresses from is
;; found in rounds, and an address that goes round a ring of locals takes one
;; for each.  Twenty locals are more than there are rounds, three are not.
;; $moveN goes round N of them, all the stack pointer it found, and takes 16
;; off one a turn: from the N-th on it returns with the stack pointer moved.
;; farmoved and nearmoved store at the stack pointer after such a call and
;; read that back from their own frame's address.  $upN reads through the
;; stack pointer it found gone round so, up into its caller's frame, and
;; $keepN keeps a parameter that has gone round, which $use reads through
;; after its caller has stored there.  $same goes round twenty, all the one
;; address, and puts back what it found: the store after it, which nothing
;; reads, is gone.  test/gen_stack_moved.py makes the module.
;;
;; flags: -O2 -fdead-frames -fno-inline
;; stats -O3 -fno-inline: dead_frame_stores=1
;; run: farmoved 20 => i32:42
;; run: nearmoved 3 => i32:42
;; run: farup 20 => i32:7
;; run: farup 21 => i32:8
;; run: nearup 3 => i32:7
;; run: nearup 4 => i32:8
;; run: farkept 19 => i32:42
;; run: farkept 20 => i32:43
;; run: nearkept 2 => i32:42
;; run: nearkept 3 => i32:43
;; run: unmoved 0 => i32:0
;; run: unmoved 25 => i32:25
(module
  (memory 1)
  (global $sp (mut i32) (i32.const 1024))
  (global $kept (mut i32) (i32.const 0))
  (func $use (result i32) (i32.load (global.get $kept)))
  (func $move20 (param $n i32) (local $s i32) (local $a1 i32) (local $a2 i32) (local $a3 i32) (local $a4 i32) (local $a5 i32) (local $a6 i32) (local $a7 i32) (local $a8 i32) (local $a9 i32) (local $a10 i32) (local $a11 i32) (local $a12 i32) (local $a13 i32) (local $a14 i32) (local $a15 i32) (local $a16 i32) (local $a17 i32) (local $a18 i32) (local $a19 i32) (local $a20 i32)
    (local.set $a20 (local.tee $s (global.get $sp))) (local.set $a1 (local.get $a20)) (local.set $a2 (local.get $a20)) (local.set $a3 (local.get $a20)) (local.set $a4 (local.get $a20)) (local.set $a5 (local.get $a20)) (local.set $a6 (local.get $a20)) (local.set $a7 (local.get $a20)) (local.set $a8 (local.get $a20)) (local.set $a9 (local.get $a20)) (local.set $a10 (local.get $a20)) (local.set $a11 (local.get $a20)) (local.set $a12 (local.get $a20)) (local.set $a13 (local.get $a20)) (local.set $a14 (local.get $a20)) (local.set $a15 (local.get $a20)) (local.set $a16 (local.get $a20)) (local.set $a17 (local.get $a20)) (local.set $a18 (local.get $a20)) (local.set $a19 (local.get $a20))
    (global.set $sp (i32.sub (local.get $s) (i32.const 16)))
    (block $x (loop $l
      (br_if $x (i32.eqz (local.get $n))) (local.set $n (i32.sub (local.get $n) (i32.const 1)))
      (local.set $a1 (local.get $a2)) (local.set $a2 (local.get $a3)) (local.set $a3 (local.get $a4)) (local.set $a4 (local.get $a5)) (local.set $a5 (local.get $a6)) (local.set $a6 (local.get $a7)) (local.set $a7 (local.get $a8)) (local.set $a8 (local.get $a9)) (local.set $a9 (local.get $a10)) (local.set $a10 (local.get $a11)) (local.set $a11 (local.get $a12)) (local.set $a12 (local.get $a13)) (local.set $a13 (local.get $a14)) (local.set $a14 (local.get $a15)) (local.set $a15 (local.get $a16)) (local.set $a16 (local.get $a17)) (local.set $a17 (local.get $a18)) (local.set $a18 (local.get $a19)) (local.set $a19 (local.get $a20)) (local.set $a20 (i32.add (local.get $a20) (i32.const -16)))
      (br $l)))
    (global.set $sp (local.get $a1)))
  (func $up20 (param $n i32) (result i32) (local $s i32) (local $a1 i32) (local $a2 i32) (local $a3 i32) (local $a4 i32) (local $a5 i32) (local $a6 i32) (local $a7 i32) (local $a8 i32) (local $a9 i32) (local $a10 i32) (local $a11 i32) (local $a12 i32) (local $a13 i32) (local $a14 i32) (local $a15 i32) (local $a16 i32) (local $a17 i32) (local $a18 i32) (local $a19 i32) (local $a20 i32)
    (local.set $a20 (i32.sub (global.get $sp) (i32.const 4))) (local.set $a1 (local.get $a20)) (local.set $a2 (local.get $a20)) (local.set $a3 (local.get $a20)) (local.set $a4 (local.get $a20)) (local.set $a5 (local.get $a20)) (local.set $a6 (local.get $a20)) (local.set $a7 (local.get $a20)) (local.set $a8 (local.get $a20)) (local.set $a9 (local.get $a20)) (local.set $a10 (local.get $a20)) (local.set $a11 (local.get $a20)) (local.set $a12 (local.get $a20)) (local.set $a13 (local.get $a20)) (local.set $a14 (local.get $a20)) (local.set $a15 (local.get $a20)) (local.set $a16 (local.get $a20)) (local.set $a17 (local.get $a20)) (local.set $a18 (local.get $a20)) (local.set $a19 (local.get $a20))
    (block $x (loop $l
      (br_if $x (i32.eqz (local.get $n))) (local.set $n (i32.sub (local.get $n) (i32.const 1)))
      (local.set $a1 (local.get $a2)) (local.set $a2 (local.get $a3)) (local.set $a3 (local.get $a4)) (local.set $a4 (local.get $a5)) (local.set $a5 (local.get $a6)) (local.set $a6 (local.get $a7)) (local.set $a7 (local.get $a8)) (local.set $a8 (local.get $a9)) (local.set $a9 (local.get $a10)) (local.set $a10 (local.get $a11)) (local.set $a11 (local.get $a12)) (local.set $a12 (local.get $a13)) (local.set $a13 (local.get $a14)) (local.set $a14 (local.get $a15)) (local.set $a15 (local.get $a16)) (local.set $a16 (local.get $a17)) (local.set $a17 (local.get $a18)) (local.set $a18 (local.get $a19)) (local.set $a19 (local.get $a20)) (local.set $a20 (i32.add (local.get $a20) (i32.const 4)))
      (br $l)))
    (i32.load (local.get $a1)))
  (func $keep20 (param $p i32) (param $n i32) (local $s i32) (local $a1 i32) (local $a2 i32) (local $a3 i32) (local $a4 i32) (local $a5 i32) (local $a6 i32) (local $a7 i32) (local $a8 i32) (local $a9 i32) (local $a10 i32) (local $a11 i32) (local $a12 i32) (local $a13 i32) (local $a14 i32) (local $a15 i32) (local $a16 i32) (local $a17 i32) (local $a18 i32) (local $a19 i32) (local $a20 i32)
    (local.set $a20 (local.get $p)) (local.set $a1 (i32.const 0)) (local.set $a2 (i32.const 0)) (local.set $a3 (i32.const 0)) (local.set $a4 (i32.const 0)) (local.set $a5 (i32.const 0)) (local.set $a6 (i32.const 0)) (local.set $a7 (i32.const 0)) (local.set $a8 (i32.const 0)) (local.set $a9 (i32.const 0)) (local.set $a10 (i32.const 0)) (local.set $a11 (i32.const 0)) (local.set $a12 (i32.const 0)) (local.set $a13 (i32.const 0)) (local.set $a14 (i32.const 0)) (local.set $a15 (i32.const 0)) (local.set $a16 (i32.const 0)) (local.set $a17 (i32.const 0)) (local.set $a18 (i32.const 0)) (local.set $a19 (i32.const 0))
    (block $x (loop $l
      (br_if $x (i32.eqz (local.get $n))) (local.set $n (i32.sub (local.get $n) (i32.const 1)))
      (local.set $a1 (local.get $a2)) (local.set $a2 (local.get $a3)) (local.set $a3 (local.get $a4)) (local.set $a4 (local.get $a5)) (local.set $a5 (local.get $a6)) (local.set $a6 (local.get $a7)) (local.set $a7 (local.get $a8)) (local.set $a8 (local.get $a9)) (local.set $a9 (local.get $a10)) (local.set $a10 (local.get $a11)) (local.set $a11 (local.get $a12)) (local.set $a12 (local.get $a13)) (local.set $a13 (local.get $a14)) (local.set $a14 (local.get $a15)) (local.set $a15 (local.get $a16)) (local.set $a16 (local.get $a17)) (local.set $a17 (local.get $a18)) (local.set $a18 (local.get $a19)) (local.set $a19 (local.get $a20)) (local.set $a20 (i32.add (local.get $a20) (i32.const 4)))
      (br $l)))
    (global.set $kept (local.get $a1)))
  (func (export "farmoved") (param $n i32) (result i32) (local $fp i32) (local $r i32)
    (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
    (call $move20 (local.get $n))
    (i32.store (global.get $sp) (i32.const 42))
    (local.set $r (i32.load (i32.sub (local.get $fp) (i32.const 16))))
    (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
    (local.get $r))
  (func (export "farup") (param $n i32) (result i32) (local $fp i32) (local $r i32)
    (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
    (i32.store (local.get $fp) (i32.const 7))
    (i32.store offset=4 (local.get $fp) (i32.const 8))
    (local.set $r (call $up20 (local.get $n)))
    (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
    (local.get $r))
  (func (export "farkept") (param $n i32) (result i32) (local $fp i32) (local $r i32)
    (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
    (call $keep20 (local.get $fp) (local.get $n))
    (i32.store (local.get $fp) (i32.const 42))
    (i32.store offset=4 (local.get $fp) (i32.const 43))
    (local.set $r (call $use))
    (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
    (local.get $r))
  (func $move3 (param $n i32) (local $s i32) (local $a1 i32) (local $a2 i32) (local $a3 i32)
    (local.set $a3 (local.tee $s (global.get $sp))) (local.set $a1 (local.get $a3)) (local.set $a2 (local.get $a3))
    (global.set $sp (i32.sub (local.get $s) (i32.const 16)))
    (block $x (loop $l
      (br_if $x (i32.eqz (local.get $n))) (local.set $n (i32.sub (local.get $n) (i32.const 1)))
      (local.set $a1 (local.get $a2)) (local.set $a2 (local.get $a3)) (local.set $a3 (i32.add (local.get $a3) (i32.const -16)))
      (br $l)))
    (global.set $sp (local.get $a1)))
  (func $up3 (param $n i32) (result i32) (local $s i32) (local $a1 i32) (local $a2 i32) (local $a3 i32)
    (local.set $a3 (i32.sub (global.get $sp) (i32.const 4))) (local.set $a1 (local.get $a3)) (local.set $a2 (local.get $a3))
    (block $x (loop $l
      (br_if $x (i32.eqz (local.get $n))) (local.set $n (i32.sub (local.get $n) (i32.const 1)))
      (local.set $a1 (local.get $a2)) (local.set $a2 (local.get $a3)) (local.set $a3 (i32.add (local.get $a3) (i32.const 4)))
      (br $l)))
    (i32.load (local.get $a1)))
  (func $keep3 (param $p i32) (param $n i32) (local $s i32) (local $a1 i32) (local $a2 i32) (local $a3 i32)
    (local.set $a3 (local.get $p)) (local.set $a1 (i32.const 0)) (local.set $a2 (i32.const 0))
    (block $x (loop $l
      (br_if $x (i32.eqz (local.get $n))) (local.set $n (i32.sub (local.get $n) (i32.const 1)))
      (local.set $a1 (local.get $a2)) (local.set $a2 (local.get $a3)) (local.set $a3 (i32.add (local.get $a3) (i32.const 4)))
      (br $l)))
    (global.set $kept (local.get $a1)))
  (func (export "nearmoved") (param $n i32) (result i32) (local $fp i32) (local $r i32)
    (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
    (call $move3 (local.get $n))
    (i32.store (global.get $sp) (i32.const 42))
    (local.set $r (i32.load (i32.sub (local.get $fp) (i32.const 16))))
    (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
    (local.get $r))
  (func (export "nearup") (param $n i32) (result i32) (local $fp i32) (local $r i32)
    (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
    (i32.store (local.get $fp) (i32.const 7))
    (i32.store offset=4 (local.get $fp) (i32.const 8))
    (local.set $r (call $up3 (local.get $n)))
    (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
    (local.get $r))
  (func (export "nearkept") (param $n i32) (result i32) (local $fp i32) (local $r i32)
    (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
    (call $keep3 (local.get $fp) (local.get $n))
    (i32.store (local.get $fp) (i32.const 42))
    (i32.store offset=4 (local.get $fp) (i32.const 43))
    (local.set $r (call $use))
    (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
    (local.get $r))
  (func $same (param $n i32) (local $s i32) (local $a1 i32) (local $a2 i32) (local $a3 i32) (local $a4 i32) (local $a5 i32) (local $a6 i32) (local $a7 i32) (local $a8 i32) (local $a9 i32) (local $a10 i32) (local $a11 i32) (local $a12 i32) (local $a13 i32) (local $a14 i32) (local $a15 i32) (local $a16 i32) (local $a17 i32) (local $a18 i32) (local $a19 i32) (local $a20 i32)
    (local.set $a20 (local.tee $s (global.get $sp))) (local.set $a1 (local.get $a20)) (local.set $a2 (local.get $a20)) (local.set $a3 (local.get $a20)) (local.set $a4 (local.get $a20)) (local.set $a5 (local.get $a20)) (local.set $a6 (local.get $a20)) (local.set $a7 (local.get $a20)) (local.set $a8 (local.get $a20)) (local.set $a9 (local.get $a20)) (local.set $a10 (local.get $a20)) (local.set $a11 (local.get $a20)) (local.set $a12 (local.get $a20)) (local.set $a13 (local.get $a20)) (local.set $a14 (local.get $a20)) (local.set $a15 (local.get $a20)) (local.set $a16 (local.get $a20)) (local.set $a17 (local.get $a20)) (local.set $a18 (local.get $a20)) (local.set $a19 (local.get $a20))
    (global.set $sp (i32.sub (local.get $s) (i32.const 16)))
    (block $x (loop $l
      (br_if $x (i32.eqz (local.get $n))) (local.set $n (i32.sub (local.get $n) (i32.const 1)))
      (local.set $a1 (local.get $a2)) (local.set $a2 (local.get $a3)) (local.set $a3 (local.get $a4)) (local.set $a4 (local.get $a5)) (local.set $a5 (local.get $a6)) (local.set $a6 (local.get $a7)) (local.set $a7 (local.get $a8)) (local.set $a8 (local.get $a9)) (local.set $a9 (local.get $a10)) (local.set $a10 (local.get $a11)) (local.set $a11 (local.get $a12)) (local.set $a12 (local.get $a13)) (local.set $a13 (local.get $a14)) (local.set $a14 (local.get $a15)) (local.set $a15 (local.get $a16)) (local.set $a16 (local.get $a17)) (local.set $a17 (local.get $a18)) (local.set $a18 (local.get $a19)) (local.set $a19 (local.get $a20)) (local.set $a20 (i32.add (local.get $a20) (i32.const 0)))
      (br $l)))
    (global.set $sp (local.get $a1)))
  (func (export "unmoved") (param $n i32) (result i32) (local $fp i32) (local $r i32)
    (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
    (local.set $r (local.get $n))
    (call $same (local.get $n))
    (i32.store (global.get $sp) (i32.const 42))
    (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
    (local.get $r))
)

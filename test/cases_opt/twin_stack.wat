;; -fdead-frames (opt.c df_resolve): it knows the stack pointer by its index,
;; and a module that has it under a second name too reads its frames and moves
;; the pointer unseen.  $twin does: $peek reads its caller's frame through the
;; second name, $down returns with the stack pointer moved by it, and own reads
;; its own frame so.  No store of its frames may go.  For $apart, of the same
;; text, the second name is another global's, and for $pic it is a cell of the
;; global offset table, which holds the address of one of C's symbols: the four
;; stores there that nothing reads are gone.
;;
;; flags: -O2 -fdead-frames
;; flags: -O3 -fno-inline
;; stats -O3: dead_frame_stores=4
;; stats -O3 -fno-inline: dead_frame_stores=4
;; run: twin-peeked 42 => i32:42
;; run: twin-moved 42 => i32:42
;; run: twin-own 42 => i32:42
;; run: apart-peeked 42 => i32:0
;; run: apart-moved 42 => i32:0
;; run: apart-own 42 => i32:0
;; run: pic 42 => i32:7
(component
  (core module $C
    (memory (export "m") 2)
    (data (i32.const 1024) "\07")
    (global (export "sp") (mut i32) (i32.const 65536))
    (global (export "x") (mut i32) (i32.const 1024))
    (global (export "base") i32 (i32.const 1024)))
  (core module $T
    (import "a" "m" (memory 1))
    (import "a" "sp" (global $sp (mut i32)))
    (import "b" "sp" (global $sp2 (mut i32)))
    (func $peek (result i32) (i32.load (global.get $sp2)))
    (func $down (global.set $sp2 (i32.sub (global.get $sp2) (i32.const 16))))
    (func (export "peeked") (param $x i32) (result i32) (local $fp i32) (local $r i32)
      (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
      (i32.store (local.get $fp) (local.get $x))
      (local.set $r (call $peek))
      (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
      (local.get $r))
    (func (export "moved") (param $x i32) (result i32) (local $fp i32) (local $r i32)
      (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
      (call $down)
      (i32.store (global.get $sp) (local.get $x))
      (local.set $r (i32.load (i32.sub (local.get $fp) (i32.const 16))))
      (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
      (local.get $r))
    (func (export "own") (param $x i32) (result i32) (local $fp i32) (local $r i32)
      (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
      (i32.store (local.get $fp) (local.get $x))
      (local.set $r (i32.load (global.get $sp2)))
      (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
      (local.get $r)))
  (core module $A
    (import "a" "m" (memory 1))
    (import "a" "sp" (global $sp (mut i32)))
    (import "b" "sp" (global $sp2 (mut i32)))
    (func $peek (result i32) (i32.load (global.get $sp2)))
    (func $down (global.set $sp2 (i32.sub (global.get $sp2) (i32.const 16))))
    (func (export "peeked") (param $x i32) (result i32) (local $fp i32) (local $r i32)
      (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
      (i32.store (local.get $fp) (local.get $x))
      (local.set $r (call $peek))
      (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
      (local.get $r))
    (func (export "moved") (param $x i32) (result i32) (local $fp i32) (local $r i32)
      (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
      (call $down)
      (i32.store (global.get $sp) (local.get $x))
      (local.set $r (i32.load (i32.sub (local.get $fp) (i32.const 16))))
      (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
      (local.get $r))
    (func (export "own") (param $x i32) (result i32) (local $fp i32) (local $r i32)
      (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
      (i32.store (local.get $fp) (local.get $x))
      (local.set $r (i32.load (global.get $sp2)))
      (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
      (local.get $r)))
  ;; the memory twice, so that the links do not tell its imports apart
  (core module $P
    (import "a" "m" (memory 1)) (import "b" "m" (memory 1))
    (import "a" "sp" (global $sp (mut i32)))
    (import "a" "base" (global $base i32))
    (import "GOT.mem" "x" (global $x (mut i32)))
    (func $symbol (result i32) (i32.load (global.get $x)))
    (func (export "pic") (param $x i32) (result i32) (local $fp i32) (local $r i32)
      (global.set $sp (local.tee $fp (i32.sub (global.get $sp) (i32.const 16))))
      (i32.store (local.get $fp) (local.get $x))
      (local.set $r (call $symbol))
      (global.set $sp (i32.add (local.get $fp) (i32.const 16)))
      (local.get $r)))
  (core instance $a (instantiate $C))
  (core instance $b (instantiate $C))
  (core instance $twin (instantiate $T (with "a" (instance $a)) (with "b" (instance $a))))
  (core instance $apart (instantiate $A (with "a" (instance $a)) (with "b" (instance $b))))
  (core instance $pic (instantiate $P (with "a" (instance $a)) (with "b" (instance $a)) (with "GOT.mem" (instance $a))))
  (func (export "twin-peeked") (param "x" s32) (result s32) (canon lift (core func $twin "peeked")))
  (func (export "twin-moved") (param "x" s32) (result s32) (canon lift (core func $twin "moved")))
  (func (export "twin-own") (param "x" s32) (result s32) (canon lift (core func $twin "own")))
  (func (export "apart-peeked") (param "x" s32) (result s32) (canon lift (core func $apart "peeked")))
  (func (export "apart-moved") (param "x" s32) (result s32) (canon lift (core func $apart "moved")))
  (func (export "apart-own") (param "x" s32) (result s32) (canon lift (core func $apart "own")))
  (func (export "pic") (param "x" s32) (result s32) (canon lift (core func $pic "pic"))))

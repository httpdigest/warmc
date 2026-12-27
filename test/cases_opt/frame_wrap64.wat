;; As frame_wrap.wat, in a module whose memory has 64-bit addresses and whose
;; stack pointer is an i32: an address in a frame is one of 32 bits extended,
;; and how far it is from the stack pointer is known modulo 2^32 only.  sp -
;; 16, 2^31 + 16 added in 32 bits, is sp + 2^31 there, or 2^32 less where sp
;; is above it, as the sum wraps or does not; 2^31 + 16 taken off again in 64
;; bits, that is sp - 16.  -fdead-frames (on at -O3) clears the frames of the
;; stores nothing reads.  A frame's word is stored, and read back:
;;
;;   under   through such a sum, its last step in 64 bits
;;   offset  as under, a part of the step in the load's own offset
;;   store   by its own address, stored through such a sum
;;   plain   by its own address: the word is known, and both stores go
;;   past    not at all: a load 2^32 past the frame, which traps; the store
;;           may be what it reads, and stays
;;
;; stats -O3: dead_frame_stores=2
;; flags: -O2 -fdead-frames
;;
;; run: under 5 => i32:5
;; run: offset 6 => i32:6
;; run: store 7 => i32:7
;; run: plain 8 => i32:8
;; run: past 9 => trap: out of bounds memory access

(module
  (memory i64 1)
  (global $sp (mut i32) (i32.const 4096))

  (func (export "under") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (i64.extend_i32_u (local.get $b)) (local.get $x))
    (local.set $r (i32.load (i64.sub
      (i64.extend_i32_u (i32.add (local.get $b) (i32.const 0x80000010))) (i64.const 0x80000010))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func (export "offset") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 32)))
    (global.set $sp (local.get $b))
    (i32.store offset=12 (i64.extend_i32_u (local.get $b)) (local.get $x))
    (local.set $r (i32.load offset=0x50 (i64.sub
      (i64.extend_i32_u (i32.add (local.get $b) (i32.const 0x90000000))) (i64.const 0x90000044))))
    (global.set $sp (i32.add (local.get $b) (i32.const 32)))
    (local.get $r))

  (func (export "store") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (i64.sub (i64.extend_i32_u (i32.add (local.get $b) (i32.const 0x80000010)))
                        (i64.const 0x80000008)) (local.get $x))
    (local.set $r (i32.load offset=8 (i64.extend_i32_u (local.get $b))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func (export "plain") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (i64.extend_i32_u (local.get $b)) (local.get $x))
    (i32.store offset=8 (i64.extend_i32_u (local.get $b)) (i32.const 1))
    (local.set $r (i32.load (i64.extend_i32_u (local.get $b))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func (export "past") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (i64.extend_i32_u (local.get $b)) (local.get $x))
    (local.set $r (i32.load offset=0x100000000 (i64.extend_i32_u (local.get $b))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))
)

;; A load without a guard region behind it -- of a 64-bit memory, at an offset
;; past the region, at -O1 or with -fno-guard-pages -- is kept inside its
;; memory by the bounds check before it.  LICM (opt.c pass_licm) may take the
;; two out of a loop, not the load from behind a check that stays: ahead of
;; that it reads, or dies at, whatever the address is.
;;
;; walk follows a list, by a load that stays with its check, and then reads two
;; fields of an object at o: for an o outside the memory it must trap.  far32
;; reads a constant address there, past the end, and near32 one that needs no
;; check, which leaves the loop.  A check stays without anything ahead of it
;; too: where the loop makes a call, after which the memory may be larger
;; (called, not inlined), or where its constant is cheap to make again and the
;; load's own is not (cheap).  With nothing that stays ahead of them, check and
;; load leave together (fields: the loop keeps the list's alone).
;;
;; loop: fields \sldr=1
;; loop: fields \sb\.h[is]=1
;; loop: near32 \sldr=1
;; flags: -O2 -fno-inline
;; flags: -O2 -fno-guard-pages
;; flags: -O2 -fexact-trap
;; run: walk 16 1024 => i32:24
;; run: walk 16 65516 => i32:0
;; run: walk 16 65517 => trap: out of bounds memory access
;; run: walk 16 0x700000000000 => trap: out of bounds memory access
;; run: walk 0x700000000000 1024 => trap: out of bounds memory access
;; run: fields 16 1024 => i32:24
;; run: fields 16 0x700000000000 => trap: out of bounds memory access
;; run: called 3 1024 => i32:42
;; run: called 3 0x700000000000 => trap: out of bounds memory access
;; run: cheap 0 => trap: out of bounds memory access
;; run: cheap 1 => i32:18
;; run: near32 16 => i32:10
;; run: far32 16 => trap: out of bounds memory access
;; run: far32 65533 => trap: out of bounds memory access
(module
  (memory $m i64 1 32769)
  (memory $w 1)
  ;; the list 16 -> 32 -> 0 and the object at 1024
  (data (memory $m) (i64.const 16) "\20")
  (data (memory $m) (i64.const 1032) "\05\00\00\00\00\00\00\00\07")
  (data (memory $w) (i32.const 16) "\20")
  (data (memory $w) (i32.const 1032) "\05")
  (func $count (export "count") (param $n i32) (result i32) (local $r i32)
    (loop $l
      (local.set $r (i32.add (local.get $r) (local.get $n)))
      (br_if $l (local.tee $n (i32.shr_u (local.get $n) (i32.const 1)))))
    (local.get $r))
  (func $walk (export "walk") (param $a i64) (param $o i64) (result i32) (local $s i32)
    (loop $l
      (local.set $a (i64.load $m (local.get $a)))
      (local.set $s (i32.add (local.get $s) (i32.load $m offset=8 (local.get $o))))
      (local.set $s (i32.add (local.get $s) (i32.load $m offset=16 (local.get $o))))
      (br_if $l (i64.ne (local.get $a) (i64.const 0))))
    (local.get $s))
  (func $fields (export "fields") (param $a i64) (param $o i64) (result i32) (local $s i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $m offset=8 (local.get $o))))
      (local.set $s (i32.add (local.get $s) (i32.load $m offset=16 (local.get $o))))
      (local.set $a (i64.load $m (local.get $a)))
      (br_if $l (i64.ne (local.get $a) (i64.const 0))))
    (local.get $s))
  (func $called (export "called") (param $n i32) (param $o i64) (result i32) (local $s i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $m offset=8 (local.get $o))))
      (local.set $s (i32.add (local.get $s) (i32.load $m offset=16 (local.get $o))))
      (local.set $s (i32.add (local.get $s) (call $count (i32.const 1))))
      (local.set $s (i32.add (local.get $s) (i32.const 1)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))
  ;; d pages of 32768 more, for the address to be inside
  (func $cheap (export "cheap") (param $d i32) (result i32) (local $s i32) (local $n i32)
    (if (local.get $d)
      (then
        (drop (memory.grow $m (i64.const 32768)))
        (i32.store $m (i64.const 0x40000008) (i32.const 9))))
    (local.set $n (i32.const 2))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.load $m offset=8 (i64.const 0x40000000))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))
  (func $near32 (export "near32") (param $a i32) (result i32) (local $s i32)
    (loop $l
      (local.set $a (i32.load $w (local.get $a)))
      (local.set $s (i32.add (local.get $s) (i32.load $w (i32.const 1032))))
      (br_if $l (local.get $a)))
    (local.get $s))
  (func $far32 (export "far32") (param $a i32) (result i32) (local $s i32)
    (loop $l
      (local.set $a (i32.load $w (local.get $a)))
      (local.set $s (i32.add (local.get $s) (i32.load $w offset=4294967292 (i32.const -4))))
      (br_if $l (local.get $a)))
    (local.get $s)))

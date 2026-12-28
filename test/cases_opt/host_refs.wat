;; References of the host's: any 64 bits with the lowest two clear, the bits as
;; well that say of a reference to an object how far the collector has seen to
;; it (rt.c GC_COLOUR_MASK).  Nothing that has one loaded, copied, marked or
;; moved changes it.
;;
;;   table global field elem any
;;               out of the slot it was put into, in any as an anyref
;;   copied      out of one array into another and back while the collector
;;               marks, for so many rounds
;;
;; flags: WARMC_GC_MARK_STALL=1000 WARMC_GC_MIN_KB=64 WARMC_GC_RELOCATE_ALL=1 WARMC_GC_VERIFY=1 -O2
;;
;; run: table 0 => ref:0x0000000000000000
;; run: table 81985529216486896 => ref:0x0123456789abcdf0
;; run: table 144115188075855872 => ref:0x0200000000000000
;; run: table 288230376151711748 => ref:0x0400000000000004
;; run: table 18446744073709551612 => ref:0xfffffffffffffffc
;; run: global 81985529216486896 => ref:0x0123456789abcdf0
;; run: global 144115188075855872 => ref:0x0200000000000000
;; run: global 288230376151711748 => ref:0x0400000000000004
;; run: global 18446744073709551612 => ref:0xfffffffffffffffc
;; run: field 81985529216486896 => ref:0x0123456789abcdf0
;; run: field 144115188075855872 => ref:0x0200000000000000
;; run: field 288230376151711748 => ref:0x0400000000000004
;; run: field 18446744073709551612 => ref:0xfffffffffffffffc
;; run: elem 81985529216486896 => ref:0x0123456789abcdf0
;; run: elem 144115188075855872 => ref:0x0200000000000000
;; run: elem 288230376151711748 => ref:0x0400000000000004
;; run: elem 18446744073709551612 => ref:0xfffffffffffffffc
;; run: any 81985529216486896 => ref:0x0123456789abcdf0
;; run: any 144115188075855872 => ref:0x0200000000000000
;; run: any 288230376151711748 => ref:0x0400000000000004
;; run: any 18446744073709551612 => ref:0xfffffffffffffffc
;; run: copied 504403158265495552 20000 => ref:0x0700000000000000
;; run: copied 18446744073709551612 20000 => ref:0xfffffffffffffffc
(module
  (type $s (struct (field (mut externref))))
  (type $a (array (mut externref)))
  (type $any (array (mut anyref)))
  (table $t 4 externref)
  (global $g (mut externref) (ref.null extern))
  ;; where the slots are looked for anew, so that what is loaded is not known
  (global $s (mut (ref null $s)) (ref.null $s))
  (global $a (mut (ref null $a)) (ref.null $a))
  (global $any (mut (ref null $any)) (ref.null $any))
  (global $junk (mut (ref null $a)) (ref.null $a))
  (func (export "table") (param $e externref) (result externref)
    (table.set $t (i32.const 2) (local.get $e))
    (call $made)
    (table.get $t (i32.const 2)))
  (func (export "global") (param $e externref) (result externref)
    (global.set $g (local.get $e))
    (call $made)
    (global.get $g))
  (func (export "field") (param $e externref) (result externref)
    (global.set $s (struct.new $s (local.get $e)))
    (call $made)
    (struct.get $s 0 (global.get $s)))
  (func (export "elem") (param $e externref) (result externref)
    (global.set $a (array.new $a (local.get $e) (i32.const 30)))
    (call $made)
    (array.get $a (global.get $a) (i32.const 7)))
  (func (export "any") (param $e externref) (result externref)
    (global.set $any (array.new $any (any.convert_extern (local.get $e)) (i32.const 30)))
    (call $made)
    (extern.convert_any (array.get $any (global.get $any) (i32.const 7))))
  ;; what a collection or two are due for
  (func $made (local $i i32)
    (loop $l
      (global.set $junk (array.new_default $a (i32.const 60)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 3000)))))
  (func (export "copied") (param $e externref) (param $rounds i32) (result externref) (local $a (ref $a)) (local $b (ref $a))
    (local.set $a (array.new $a (local.get $e) (i32.const 30)))
    (loop $o
      (local.set $b (array.new_default $a (i32.const 40)))
      (array.copy $a $a (local.get $b) (i32.const 3) (local.get $a) (i32.const 0) (i32.const 30))
      (local.set $a (array.new_default $a (i32.const 30)))
      (array.copy $a $a (local.get $a) (i32.const 0) (local.get $b) (i32.const 3) (i32.const 30))
      (br_if $o (local.tee $rounds (i32.sub (local.get $rounds) (i32.const 1)))))
    (array.get $a (local.get $a) (i32.const 29)))
)

;; A native address -- mem_ptr's, or a mem_addr's of a mem_base -- is an
;; access's alone: the back ends tell it by the instruction that makes it, and
;; take a merge of two for an index, to which they add the memory's base
;; again.  So a loop that makes one that is read behind it too is not copied
;; (opt.c copy_mergeable; ir.c ir_verify_addrs stops the compile where such an
;; address reaches a load or a store).  Each loop here branches on $c, which
;; is known ahead of it, and is unswitched but for that (pass_unswitch).
;; $ptr reads at three offsets off an index the loop makes, and at a fourth
;; behind it: all off one mem_ptr.  $sum reads one offset, behind the loop as
;; well: a mem_addr of a mem_base.  $index has the index itself read behind
;; the loop, which any merge may give: its loop is unswitched.
;; $held keeps a mem_base over a call in its loop.  The opt-in allocator's
;; spiller has it there in a param of the loop's head and in a copy behind the
;; call, and the back end takes those two for the mem_base (ra2_of).
;;
;; stats -O2: unswitched=1
;; flags: WARMC_RA2=1 WARMC_RA2_ASSIGN=1 -O2
;; run: ptr 0 1 => i32:1004008214
;; run: ptr 1 1 => i32:1274601738
;; run: ptr 0 5 => i32:613288407
;; run: ptr 1 5 => i32:-1220348587
;; run: sum 0 1 => i32:-840518576
;; run: sum 1 1 => i32:1549883284
;; run: sum 0 5 => i32:1427244181
;; run: sum 1 5 => i32:-1406798997
;; run: index 0 1 => i32:-944275267
;; run: index 1 1 => i32:-673681743
;; run: index 0 5 => i32:-1334995074
;; run: index 1 5 => i32:1126335228
;; run: held 0 1 => i32:1948283594
;; run: held 1 1 => i32:1948283594
;; run: held 0 5 => i32:-1900588697
;; run: held 1 5 => i32:1155024213
(module
  (type $step (func (param i32 i32) (result i32)))
  (memory 1)
  (table (export "t") 2 funcref)
  (elem (i32.const 0) $mix $mix2)
  (data (i32.const 0) "the quick brown fox jumps over the lazy dog while seven wizards box with five quacking zephyrs in a jug of liquid nitrogen and more")
  (func $ptr (export "ptr") (param $c i32) (param $n i32) (result i32)
    (local $a i32) (local $s i32)
    (loop $l
      (local.set $a (i32.and (i32.mul (local.get $n) (i32.const 12)) (i32.const 0x3c)))
      (if (local.get $c)
        (then (local.set $s (i32.add (local.get $s) (i32.load offset=4 (local.get $a)))))
        (else (local.set $s (i32.xor (local.get $s) (i32.load offset=8 (local.get $a))))))
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (i32.load offset=12 (local.get $a))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (local.get $s) (i32.load offset=16 (local.get $a))))
  (func $sum (export "sum") (param $c i32) (param $n i32) (result i32)
    (local $a i32) (local $s i32) (local $t i32)
    (loop $l
      (local.set $a (i32.and (i32.mul (local.get $n) (i32.const 12)) (i32.const 0x3c)))
      (local.set $t (i32.load offset=16 (local.get $a)))
      (if (local.get $c)
        (then (local.set $s (i32.add (local.get $s) (local.get $t))))
        (else (local.set $s (i32.mul (i32.xor (local.get $s) (local.get $t)) (i32.const 5)))))
      (local.set $s (i32.mul (local.get $s) (i32.const 3)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (local.get $s) (i32.load8_u offset=16 (local.get $a))))
  (func $index (export "index") (param $c i32) (param $n i32) (result i32)
    (local $a i32) (local $s i32)
    (loop $l
      (local.set $a (i32.and (i32.mul (local.get $n) (i32.const 12)) (i32.const 0x3c)))
      (if (local.get $c)
        (then (local.set $s (i32.add (local.get $s) (i32.load offset=4 (local.get $a)))))
        (else (local.set $s (i32.xor (local.get $s) (i32.load offset=8 (local.get $a))))))
      (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (i32.load offset=12 (local.get $a))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (local.get $s) (local.get $a)))
  (func $mix (type $step) (i32.add (i32.mul (local.get 0) (i32.const 3)) (local.get 1)))
  (func $mix2 (type $step) (i32.xor (i32.mul (local.get 0) (i32.const 5)) (local.get 1)))
  (func $held (export "held") (param $c i32) (param $n i32) (result i32)
    (local $a i32) (local $s i32)
    (loop $l
      (local.set $a (i32.and (i32.mul (local.get $n) (i32.const 12)) (i32.const 0x3c)))
      (local.set $s (call_indirect (type $step) (local.get $s) (i32.load offset=16 (local.get $a)) (local.get $c)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i32.add (local.get $s) (i32.load8_u offset=16 (local.get $a)))))

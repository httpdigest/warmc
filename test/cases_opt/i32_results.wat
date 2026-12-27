;; An i32 that C returns: a grow that fails gives -1, which the runtime makes
;; as 64 bits, and C leaves what it likes above eax anyway.  On x86-64 every
;; i32 in a register is zero-extended, and an address, an index or a
;; conversion to a float reads all 64 bits of it, so the result of a call goes
;; home by a 32-bit move (isel_x64.c commit_rax).  test/link/hostret.wat has
;; the host's own functions.
;;
;;   conv load store     a failed memory.grow made a float, an address (-1
;;                       and 16 more, past any memory of 32-bit addresses)
;;   tconv tload         a table.grow the same
;;   slot                in a slot of the frame, made zero before it goes there
;;   through             of a wasm function, which may have come from C
;;   wide wref           results of 64 bits, which keep them
;;
;; x64: conv movl\s+%eax, %\w+=1
;; x64: load movl\s+%eax, %\w+=1
;; x64: store movl\s+%eax, %\w+=1
;; x64: tconv movl\s+%eax, %\w+=1
;; x64: tload movl\s+%eax, %\w+=1
;; x64: slot movl\s+%eax, %eax=1
;; x64: through movl\s+%eax, %\w+=1
;; x64: wide movl\s+%eax, %\w+=0
;; x64: wref movl\s+%eax, %\w+=0
;;
;; run: conv 70000 => f64:0x41efffffffe00000
;; run: conv 1 => f64:0x3ff0000000000000
;; run: load 70000 => trap: out of bounds memory access
;; run: load 1 => i32:42
;; run: store 70000 => trap: out of bounds memory access
;; run: store 1 => i32:7
;; run: tconv 70000 => f64:0x41efffffffe00000
;; run: tconv 1 => f64:0x4000000000000000
;; run: tload 70000 => trap: out of bounds memory access
;; run: tload 1 => i32:43
;; run: slot 70000 => f64:0x41f00005d9b00000
;; run: slot 1 => f64:0x40d7674000000000
;; run: through 70000 => f64:0x41efffffffe00000
;; run: through 1 => f64:0x3ff0000000000000
;; run: wide 70000 => i64:-1
;; run: wide 1 => i64:1
;; run: wref 0 => i32:0
;; run: wref 1 => i32:1
(module
  (type $grow (func (param i32) (result i32)))
  (type $ref (func (param i32) (result funcref)))
  (memory 1 2)
  (memory $m64 i64 1 2)
  ;; at 17 and 18
  (data (i32.const 17) "\2a\2b")
  (table $t 2 4 funcref)
  ;; the table is anybody's to change: what is called through it is not made
  ;; part of its caller
  (table $f (export "table") funcref (elem $grower $reffer))
  (func $grower (type $grow) (memory.grow (local.get 0)))
  (func $reffer (type $ref)
    (if (result funcref) (local.get 0) (then (ref.func $grower)) (else (ref.null func))))

  (func $conv (export "conv") (param $n i32) (result f64)
    (f64.convert_i32_u (memory.grow (local.get $n))))
  (func $load (export "load") (param $n i32) (result i32)
    (i32.load8_u offset=16 (memory.grow (local.get $n))))
  (func $store (export "store") (param $n i32) (result i32)
    (i32.store8 offset=16 (memory.grow (local.get $n)) (i32.const 7))
    (i32.load8_u (i32.const 17)))
  (func $tconv (export "tconv") (param $n i32) (result f64)
    (f64.convert_i32_u (table.grow $t (ref.null func) (local.get $n))))
  (func $tload (export "tload") (param $n i32) (result i32)
    (i32.load8_u offset=16 (table.grow $t (ref.null func) (local.get $n))))

  ;; twelve values made before the grow and read twice after it: they take the
  ;; registers, and what the grow gave, read once at the end, a slot
  (func $slot (export "slot") (param $n i32) (result f64)
    (local $r i32)
    (local $a i64) (local $b i64) (local $c i64) (local $d i64) (local $e i64) (local $f i64)
    (local $g i64) (local $h i64) (local $i i64) (local $j i64) (local $k i64) (local $l i64)
    (local.set $a (i64.load8_u offset=0 (local.get $r)))
    (local.set $b (i64.load8_u offset=1 (local.get $r)))
    (local.set $c (i64.load8_u offset=2 (local.get $r)))
    (local.set $d (i64.load8_u offset=3 (local.get $r)))
    (local.set $e (i64.load8_u offset=4 (local.get $r)))
    (local.set $f (i64.load8_u offset=5 (local.get $r)))
    (local.set $g (i64.load8_u offset=6 (local.get $r)))
    (local.set $h (i64.load8_u offset=7 (local.get $r)))
    (local.set $i (i64.load8_u offset=8 (local.get $r)))
    (local.set $j (i64.load8_u offset=9 (local.get $r)))
    (local.set $k (i64.load8_u offset=17 (local.get $r)))
    (local.set $l (i64.load8_u offset=18 (local.get $r)))
    (local.set $r (memory.grow (local.get $n)))
    (loop $loop
      (local.set $a (i64.add (local.get $a) (i64.xor (local.get $b) (local.get $l))))
      (local.set $b (i64.add (local.get $b) (i64.xor (local.get $c) (local.get $a))))
      (local.set $c (i64.add (local.get $c) (i64.xor (local.get $d) (local.get $b))))
      (local.set $d (i64.add (local.get $d) (i64.xor (local.get $e) (local.get $c))))
      (local.set $e (i64.add (local.get $e) (i64.xor (local.get $f) (local.get $d))))
      (local.set $f (i64.add (local.get $f) (i64.xor (local.get $g) (local.get $e))))
      (local.set $g (i64.add (local.get $g) (i64.xor (local.get $h) (local.get $f))))
      (local.set $h (i64.add (local.get $h) (i64.xor (local.get $i) (local.get $g))))
      (local.set $i (i64.add (local.get $i) (i64.xor (local.get $j) (local.get $h))))
      (local.set $j (i64.add (local.get $j) (i64.xor (local.get $k) (local.get $i))))
      (br_if $loop (i64.lt_u (local.get $j) (i64.const 10000))))
    (f64.add (f64.convert_i32_u (local.get $r)) (f64.convert_i64_u (local.get $j))))

  (func $through (export "through") (param $n i32) (result f64)
    (f64.convert_i32_u (call_indirect $f (type $grow) (local.get $n) (i32.const 0))))
  (func $wide (export "wide") (param $n i32) (result i64)
    (memory.grow $m64 (i64.extend_i32_u (local.get $n))))
  (func $wref (export "wref") (param $n i32) (result i32)
    (i32.eqz (ref.is_null (call_indirect $f (type $ref) (local.get $n) (i32.const 1))))))

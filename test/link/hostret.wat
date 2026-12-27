;; i32s that C functions return (test/link/hostretdriver.c), whose upper
;; halves C leaves as they are: seven's is 7 below other bits.  Each export
;; uses one as what reads all 64 bits of a register on x86-64 -- a number to
;; make a float of, an address, an index -- where every i32 in a register is
;; zero-extended (isel_x64.c commit_rax).  They reach it by a call, through
;; the table, and as the result of a wasm function that ends in a tail call
;; to one, which the table's being exported keeps out of its caller.
(module
  (type $i (func (result i32)))
  (import "h" "seven" (func $seven (result i32)))
  (import "h" "minus" (func $minus (result i32)))
  (memory 1)
  (data (i32.const 7) "\2a")
  (table (export "table") 9 9 funcref)
  (elem (i32.const 0) $seven $minus $tail $tail_ind)
  (elem (i32.const 7) $eighty)
  (func $eighty (type $i) (i32.const 80))
  (func $tail (type $i) (return_call $seven))
  (func $tail_ind (type $i) (return_call_indirect (type $i) (i32.const 0)))

  (func (export "conv") (result i64)
    (i64.trunc_f64_s (f64.convert_i32_u (call $seven))))
  (func (export "conv_minus") (result i64)
    (i64.trunc_f64_s (f64.convert_i32_u (call $minus))))
  (func (export "load") (result i64) (i64.load8_u (call $seven)))
  (func (export "index") (result i64)
    (i64.extend_i32_u (call_indirect (type $i) (call $seven))))
  (func (export "table_conv") (result i64)
    (i64.trunc_f64_s (f64.convert_i32_u (call_indirect (type $i) (i32.const 0)))))
  (func (export "table_load") (result i64)
    (i64.load8_u (call_indirect (type $i) (i32.const 0))))
  (func (export "tail_conv") (result i64)
    (i64.trunc_f64_s (f64.convert_i32_u (call_indirect (type $i) (i32.const 2)))))
  (func (export "tail_load") (result i64)
    (i64.load8_u (call_indirect (type $i) (i32.const 2))))
  (func (export "tail_ind_conv") (result i64)
    (i64.trunc_f64_s (f64.convert_i32_u (call_indirect (type $i) (i32.const 3)))))
  ;; ten results, each across the calls after it
  (func (export "kept") (result i64)
    (local $a i32) (local $b i32) (local $c i32) (local $d i32) (local $e i32)
    (local $f i32) (local $g i32) (local $h i32) (local $i i32) (local $j i32)
    (local.set $a (call $seven)) (local.set $b (call $seven)) (local.set $c (call $seven))
    (local.set $d (call $seven)) (local.set $e (call $seven)) (local.set $f (call $seven))
    (local.set $g (call $seven)) (local.set $h (call $seven)) (local.set $i (call $seven))
    (local.set $j (call $seven))
    (i64.trunc_f64_s
      (f64.add (f64.add (f64.add (f64.add (f64.add (f64.add (f64.add (f64.add (f64.add
        (f64.convert_i32_u (local.get $a)) (f64.convert_i32_u (local.get $b)))
        (f64.convert_i32_u (local.get $c))) (f64.convert_i32_u (local.get $d)))
        (f64.convert_i32_u (local.get $e))) (f64.convert_i32_u (local.get $f)))
        (f64.convert_i32_u (local.get $g))) (f64.convert_i32_u (local.get $h)))
        (f64.convert_i32_u (local.get $i))) (f64.convert_i32_u (local.get $j))))))

;; Which trap a float that no integer type holds makes (emit_trunc_checked and
;; emit_trap of both back ends): a NaN is no number, and any other is an
;; overflow, past either end of the type's range.  The last floats that convert
;; stand beside the first that do not.  Answers are worked out from the types'
;; ranges by test/gen_trunc_kinds.py, which writes this file: a change goes there.
;; The x64 lines are what x86-64 tells the two by, where nothing here runs it:
;; 4, the overflow, for a compare that found an order.
;;
;; run: i32_f32_s 0x4f000000 => trap: integer overflow
;; run: i32_f32_s 0xcf000001 => trap: integer overflow
;; run: i32_f32_s 0x7f800000 => trap: integer overflow
;; run: i32_f32_s 0xff800000 => trap: integer overflow
;; run: i32_f32_s 0x7149f2ca => trap: integer overflow
;; run: i32_f32_s 0xf149f2ca => trap: integer overflow
;; run: i32_f32_s 0x7fc00000 => trap: invalid conversion to integer
;; run: i32_f32_s 0xffc00000 => trap: invalid conversion to integer
;; run: i32_f32_s 0x7fe00001 => trap: invalid conversion to integer
;; run: i32_f32_s 0x4effffff => i32:2147483520
;; run: i32_f32_s 0xcf000000 => i32:-2147483648
;; run: i32_f32_u 0x4f800000 => trap: integer overflow
;; run: i32_f32_u 0xbf800000 => trap: integer overflow
;; run: i32_f32_u 0x7f800000 => trap: integer overflow
;; run: i32_f32_u 0xff800000 => trap: integer overflow
;; run: i32_f32_u 0x7149f2ca => trap: integer overflow
;; run: i32_f32_u 0xf149f2ca => trap: integer overflow
;; run: i32_f32_u 0x7fc00000 => trap: invalid conversion to integer
;; run: i32_f32_u 0xffc00000 => trap: invalid conversion to integer
;; run: i32_f32_u 0x7fe00001 => trap: invalid conversion to integer
;; run: i32_f32_u 0x4f7fffff => i32:-256
;; run: i32_f32_u 0xbf7fffff => i32:0
;; run: i32_f64_s 0x41e0000000000000 => trap: integer overflow
;; run: i32_f64_s 0xc1e0000000200000 => trap: integer overflow
;; run: i32_f64_s 0x7ff0000000000000 => trap: integer overflow
;; run: i32_f64_s 0xfff0000000000000 => trap: integer overflow
;; run: i32_f64_s 0x46293e5939a08cea => trap: integer overflow
;; run: i32_f64_s 0xc6293e5939a08cea => trap: integer overflow
;; run: i32_f64_s 0x7ff8000000000000 => trap: invalid conversion to integer
;; run: i32_f64_s 0xfff8000000000000 => trap: invalid conversion to integer
;; run: i32_f64_s 0x7ffc000000000001 => trap: invalid conversion to integer
;; run: i32_f64_s 0x41dfffffffffffff => i32:2147483647
;; run: i32_f64_s 0xc1e00000001fffff => i32:-2147483648
;; run: i32_f64_u 0x41f0000000000000 => trap: integer overflow
;; run: i32_f64_u 0xbff0000000000000 => trap: integer overflow
;; run: i32_f64_u 0x7ff0000000000000 => trap: integer overflow
;; run: i32_f64_u 0xfff0000000000000 => trap: integer overflow
;; run: i32_f64_u 0x46293e5939a08cea => trap: integer overflow
;; run: i32_f64_u 0xc6293e5939a08cea => trap: integer overflow
;; run: i32_f64_u 0x7ff8000000000000 => trap: invalid conversion to integer
;; run: i32_f64_u 0xfff8000000000000 => trap: invalid conversion to integer
;; run: i32_f64_u 0x7ffc000000000001 => trap: invalid conversion to integer
;; run: i32_f64_u 0x41efffffffffffff => i32:-1
;; run: i32_f64_u 0xbfefffffffffffff => i32:0
;; run: i64_f32_s 0x5f000000 => trap: integer overflow
;; run: i64_f32_s 0xdf000001 => trap: integer overflow
;; run: i64_f32_s 0x7f800000 => trap: integer overflow
;; run: i64_f32_s 0xff800000 => trap: integer overflow
;; run: i64_f32_s 0x7149f2ca => trap: integer overflow
;; run: i64_f32_s 0xf149f2ca => trap: integer overflow
;; run: i64_f32_s 0x7fc00000 => trap: invalid conversion to integer
;; run: i64_f32_s 0xffc00000 => trap: invalid conversion to integer
;; run: i64_f32_s 0x7fe00001 => trap: invalid conversion to integer
;; run: i64_f32_s 0x5effffff => i64:9223371487098961920
;; run: i64_f32_s 0xdf000000 => i64:-9223372036854775808
;; run: i64_f32_u 0x5f800000 => trap: integer overflow
;; run: i64_f32_u 0xbf800000 => trap: integer overflow
;; run: i64_f32_u 0x7f800000 => trap: integer overflow
;; run: i64_f32_u 0xff800000 => trap: integer overflow
;; run: i64_f32_u 0x7149f2ca => trap: integer overflow
;; run: i64_f32_u 0xf149f2ca => trap: integer overflow
;; run: i64_f32_u 0x7fc00000 => trap: invalid conversion to integer
;; run: i64_f32_u 0xffc00000 => trap: invalid conversion to integer
;; run: i64_f32_u 0x7fe00001 => trap: invalid conversion to integer
;; run: i64_f32_u 0x5f7fffff => i64:-1099511627776
;; run: i64_f32_u 0xbf7fffff => i64:0
;; run: i64_f64_s 0x43e0000000000000 => trap: integer overflow
;; run: i64_f64_s 0xc3e0000000000001 => trap: integer overflow
;; run: i64_f64_s 0x7ff0000000000000 => trap: integer overflow
;; run: i64_f64_s 0xfff0000000000000 => trap: integer overflow
;; run: i64_f64_s 0x46293e5939a08cea => trap: integer overflow
;; run: i64_f64_s 0xc6293e5939a08cea => trap: integer overflow
;; run: i64_f64_s 0x7ff8000000000000 => trap: invalid conversion to integer
;; run: i64_f64_s 0xfff8000000000000 => trap: invalid conversion to integer
;; run: i64_f64_s 0x7ffc000000000001 => trap: invalid conversion to integer
;; run: i64_f64_s 0x43dfffffffffffff => i64:9223372036854774784
;; run: i64_f64_s 0xc3e0000000000000 => i64:-9223372036854775808
;; run: i64_f64_u 0x43f0000000000000 => trap: integer overflow
;; run: i64_f64_u 0xbff0000000000000 => trap: integer overflow
;; run: i64_f64_u 0x7ff0000000000000 => trap: integer overflow
;; run: i64_f64_u 0xfff0000000000000 => trap: integer overflow
;; run: i64_f64_u 0x46293e5939a08cea => trap: integer overflow
;; run: i64_f64_u 0xc6293e5939a08cea => trap: integer overflow
;; run: i64_f64_u 0x7ff8000000000000 => trap: invalid conversion to integer
;; run: i64_f64_u 0xfff8000000000000 => trap: invalid conversion to integer
;; run: i64_f64_u 0x7ffc000000000001 => trap: invalid conversion to integer
;; run: i64_f64_u 0x43efffffffffffff => i64:-2048
;; run: i64_f64_u 0xbfefffffffffffff => i64:0
;; x64: i32_f32_s movl\s+\$0x8, %ecx=1
;; x64: i32_f32_s movl\s+\$0x4, %r10d=1
;; x64: i32_f32_s cmovnpl\s+%r10d, %ecx=1
;; x64: i32_f32_u movl\s+\$0x8, %ecx=1
;; x64: i32_f32_u movl\s+\$0x4, %r10d=1
;; x64: i32_f32_u cmovnpl\s+%r10d, %ecx=1
;; x64: i32_f64_s movl\s+\$0x8, %ecx=1
;; x64: i32_f64_s movl\s+\$0x4, %r10d=1
;; x64: i32_f64_s cmovnpl\s+%r10d, %ecx=1
;; x64: i32_f64_u movl\s+\$0x8, %ecx=1
;; x64: i32_f64_u movl\s+\$0x4, %r10d=1
;; x64: i32_f64_u cmovnpl\s+%r10d, %ecx=1
;; x64: i64_f32_s movl\s+\$0x8, %ecx=1
;; x64: i64_f32_s movl\s+\$0x4, %r10d=1
;; x64: i64_f32_s cmovnpl\s+%r10d, %ecx=1
;; x64: i64_f32_u movl\s+\$0x8, %ecx=1
;; x64: i64_f32_u movl\s+\$0x4, %r10d=1
;; x64: i64_f32_u cmovnpl\s+%r10d, %ecx=1
;; x64: i64_f64_s movl\s+\$0x8, %ecx=1
;; x64: i64_f64_s movl\s+\$0x4, %r10d=1
;; x64: i64_f64_s cmovnpl\s+%r10d, %ecx=1
;; x64: i64_f64_u movl\s+\$0x8, %ecx=1
;; x64: i64_f64_u movl\s+\$0x4, %r10d=1
;; x64: i64_f64_u cmovnpl\s+%r10d, %ecx=1
(module
  (func $i32_f32_s (export "i32_f32_s") (param f32) (result i32) (i32.trunc_f32_s (local.get 0)))
  (func $i32_f32_u (export "i32_f32_u") (param f32) (result i32) (i32.trunc_f32_u (local.get 0)))
  (func $i32_f64_s (export "i32_f64_s") (param f64) (result i32) (i32.trunc_f64_s (local.get 0)))
  (func $i32_f64_u (export "i32_f64_u") (param f64) (result i32) (i32.trunc_f64_u (local.get 0)))
  (func $i64_f32_s (export "i64_f32_s") (param f32) (result i64) (i64.trunc_f32_s (local.get 0)))
  (func $i64_f32_u (export "i64_f32_u") (param f32) (result i64) (i64.trunc_f32_u (local.get 0)))
  (func $i64_f64_s (export "i64_f64_s") (param f64) (result i64) (i64.trunc_f64_s (local.get 0)))
  (func $i64_f64_u (export "i64_f64_u") (param f64) (result i64) (i64.trunc_f64_u (local.get 0))))

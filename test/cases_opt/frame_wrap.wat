;; A module with C's stack, whose frames -fdead-frames (on at -O3) clears of
;; the stores nothing reads (opt.c pass_dead_frames), and which comes to its
;; frames by sums that wrap: sp - 16 plus 2^31 twice is sp - 16 again, and so
;; is sp - 16 plus any multiple of 2^32 in 64 bits, wrapped.  An offset is
;; known modulo 2^32, wherever the sum went on the way.  A frame's word is
;; stored, and read back:
;;
;;   wide    through an i64 three times 2^32 below, one above that, and
;;           wrapped, by two ways that meet
;;   ways    as wide, 2^63 below and 2^63 below that: a sum no i64 holds
;;   twice   through 2^31 added twice in 32 bits, which no fold has made one
;;   down    through 2^32 taken off in three parts
;;   store   by its own address, stored through one of those
;;   lost    by its own address: three are stored through such ones, and the
;;           two not read go
;;   index   at a place in the frame that depends on an argument, 16 below it
;;   passed  by a function handed such an address
;;   part    by a function handed the frame's, which reads eight bytes: what
;;           is stored past them goes
;;   halves  by a function that adds one 2^31 to what it is handed, its
;;           caller having added the other
;;   mosts   as halves, 2^31 + 64 by the caller and 2^31 - 16 by the other
;;   popped  by its own address, the stack pointer put back by such a sum; of
;;           its two stores one is not read, and goes
;;   gone    by its own address: of three stores two are not read, and go
;;   near    not at all: the load is as far below as an i32's offset goes,
;;           and the store goes
;;   above   by a function called by one called, off the stack pointer that
;;           one has, by two such halves: past its frame, in this one
;;   next    as above, by no such halves: 20 bytes past the 16 of the frame
;;   outer   not at all, but the function called hands its own frame's address
;;           to one that may read 2^31 past it, which is above any frame of
;;           its own: it may read this one too, and the store stays
;;   higher  as outer, the function called reading that far itself
;;   beyond  not at all: a load 2^63 - 5 past a pointer, in a 64-bit memory
;;
;; stats -O3 -fno-inline -fno-fold -fno-mem: dead_frame_stores=7
;; flags: -O3 -fno-fold -fno-mem
;; flags: -O3 -fno-inline
;; flags: -O2 -fdead-frames
;;
;; run: wide 77 0 => i32:77
;; run: wide 78 1 => i32:78
;; run: ways 5 0 => i32:5
;; run: ways 6 9 => i32:6
;; run: twice 1234 => i32:1234
;; run: down -7 => i32:-7
;; run: store 41 => i32:41
;; run: lost 8 => i32:8
;; run: index 33 6 => i32:33
;; run: index 33 5 => i32:0
;; run: passed 30 => i32:35
;; run: part 31 => i32:36
;; run: halves 21 => i32:21
;; run: mosts 22 => i32:22
;; run: popped 12 => i32:12
;; run: popped 0 => i32:0
;; run: gone 9 => i32:9
;; run: near 3 => trap: out of bounds memory access
;; run: above 23 => i32:23
;; run: next 24 => i32:24
;; run: outer 7 0 => i32:8
;; run: outer 7 1 => trap: out of bounds memory access
;; run: higher 7 0 => i32:8
;; run: higher 7 1 => trap: out of bounds memory access
;; run: beyond 16 => trap: out of bounds memory access

(module
  (memory $m 1)
  (memory $m64 i64 1)
  (global $sp (mut i32) (i32.const 4096))
  ;; never set: a function tail-calls itself under it, and stays out of line
  (global $deep (mut i32) (i32.const 0))

  (func $wide (export "wide") (param $x i32) (param $c i32) (result i32)
    (local $b i32) (local $p i64) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store offset=8 (local.get $b) (local.get $x))
    (if (local.get $c)
      (then (i32.store (i32.const 0) (local.get $c))
            (local.set $p (i64.add (i64.extend_i32_u (local.get $b)) (i64.const -0x300000000))))
      (else (local.set $p (i64.sub (i64.extend_i32_u (local.get $b)) (i64.const 0x300000000)))))
    (local.set $r (i32.load offset=8 (i32.wrap_i64 (i64.add (local.get $p) (i64.const 0x100000000)))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $ways (export "ways") (param $x i32) (param $c i32) (result i32)
    (local $b i32) (local $p i64) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store offset=8 (local.get $b) (local.get $x))
    (if (local.get $c)
      (then (i32.store (i32.const 0) (local.get $c))
            (local.set $p (i64.add (i64.extend_i32_u (local.get $b)) (i64.const -0x8000000000000000))))
      (else (local.set $p (i64.sub (i64.extend_i32_u (local.get $b)) (i64.const -0x8000000000000000)))))
    (local.set $r (i32.load offset=8 (i32.wrap_i64 (i64.sub (local.get $p) (i64.const -0x8000000000000000)))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $twice (export "twice") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store offset=4 (local.get $b) (local.get $x))
    (local.set $r (i32.load offset=4
      (i32.add (i32.add (local.get $b) (i32.const 0x80000000)) (i32.const 0x80000000))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $down (export "down") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 32)))
    (global.set $sp (local.get $b))
    (i32.store offset=12 (local.get $b) (local.get $x))
    (local.set $r (i32.load offset=12
      (i32.sub (i32.sub (i32.sub (local.get $b) (i32.const 0x7fffffff)) (i32.const 0x7fffffff)) (i32.const 2))))
    (global.set $sp (i32.add (local.get $b) (i32.const 32)))
    (local.get $r))

  (func $store (export "store") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store offset=4
      (i32.wrap_i64 (i64.add (i64.extend_i32_u (local.get $b)) (i64.const -0x500000000))) (local.get $x))
    (local.set $r (i32.load offset=4 (local.get $b)))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $lost (export "lost") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store
      (i32.wrap_i64 (i64.add (i64.extend_i32_u (local.get $b)) (i64.const -0x700000000))) (i32.const 6))
    (i32.store offset=4
      (i32.wrap_i64 (i64.add (i64.extend_i32_s (local.get $b)) (i64.const -0x700000000))) (i32.const 6))
    (i32.store offset=8
      (i32.wrap_i64 (i64.sub (i64.extend_i32_s (local.get $b)) (i64.const 0x200000000))) (local.get $x))
    (local.set $r (i32.load offset=8 (local.get $b)))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $index (export "index") (param $x i32) (param $i i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i64.store (local.get $b) (i64.const 0))
    (i32.store offset=8 (local.get $b) (local.get $x))
    (local.set $r (i32.load
      (i32.add (i32.add (local.get $b) (i32.shl (local.get $i) (i32.const 2))) (i32.const -16))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  ;; reads [p, p + 8)
  (func $sum2 (param $p i32) (result i32)
    (if (global.get $deep) (then (return_call $sum2 (local.get $p))))
    (i32.add (i32.load (local.get $p)) (i32.load offset=4 (local.get $p))))

  (func $passed (export "passed") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (local.get $b) (local.get $x))
    (i32.store offset=4 (local.get $b) (i32.const 5))
    (local.set $r (call $sum2
      (i32.wrap_i64 (i64.add (i64.extend_i32_u (local.get $b)) (i64.const -0x200000000)))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $part (export "part") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (local.get $b) (local.get $x))
    (i32.store offset=4 (local.get $b) (i32.const 5))
    (i32.store offset=8 (local.get $b) (i32.const 6))
    (local.set $r (call $sum2 (local.get $b)))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $half (param $p i32) (result i32)
    (if (global.get $deep) (then (return_call $half (local.get $p))))
    (i32.load (i32.add (local.get $p) (i32.const 0x80000000))))

  (func $halves (export "halves") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (local.get $b) (local.get $x))
    (local.set $r (call $half (i32.add (local.get $b) (i32.const 0x80000000))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $most (param $p i32) (result i32)
    (if (global.get $deep) (then (return_call $most (local.get $p))))
    (i32.load (i32.add (local.get $p) (i32.const 0x7ffffff0))))

  (func $mosts (export "mosts") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 96)))
    (global.set $sp (local.get $b))
    (i32.store offset=48 (local.get $b) (local.get $x))
    (local.set $r (call $most (i32.add (local.get $b) (i32.const 0x80000040))))
    (global.set $sp (i32.add (local.get $b) (i32.const 96)))
    (local.get $r))

  (func $popped (export "popped") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (local.get $b) (local.get $x))
    (i32.store offset=8 (local.get $b) (i32.const 1))
    (local.set $r (i32.load (local.get $b)))
    (global.set $sp
      (i32.wrap_i64 (i64.add (i64.extend_i32_u (local.get $b)) (i64.const -0x6fffffff0))))
    (local.get $r))

  (func $gone (export "gone") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 32)))
    (global.set $sp (local.get $b))
    (i32.store (local.get $b) (i32.const 3))
    (i32.store offset=8 (local.get $b) (local.get $x))
    (i32.store offset=16 (local.get $b) (i32.const 4))
    (local.set $r (i32.load offset=8 (local.get $b)))
    (global.set $sp (i32.add (local.get $b) (i32.const 32)))
    (local.get $r))

  (func $near (export "near") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store (local.get $b) (local.get $x))
    (local.set $r (i32.load (i32.sub (local.get $b) (i32.const 0x7fffff00))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $half20 (param $p i32) (result i32)
    (if (global.get $deep) (then (return_call $half20 (local.get $p))))
    (i32.load offset=20 (i32.add (local.get $p) (i32.const 0x80000000))))

  (func $between (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (if (global.get $deep) (then (return_call $between)))
    (global.set $sp (local.get $b))
    (local.set $r (call $half20 (i32.add (local.get $b) (i32.const 0x80000000))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $above (export "above") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store offset=4 (local.get $b) (local.get $x))
    (local.set $r (call $between))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $word20 (param $p i32) (result i32)
    (if (global.get $deep) (then (return_call $word20 (local.get $p))))
    (i32.load offset=20 (local.get $p)))

  (func $beside (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (if (global.get $deep) (then (return_call $beside)))
    (global.set $sp (local.get $b))
    (local.set $r (call $word20 (local.get $b)))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $next (export "next") (param $x i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store offset=4 (local.get $b) (local.get $x))
    (local.set $r (call $beside))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $high (param $p i32) (param $c i32) (result i32)
    (if (global.get $deep) (then (return_call $high (local.get $p) (local.get $c))))
    (if (result i32) (local.get $c)
      (then (i32.load offset=0x80000010 (local.get $p)))
      (else (i32.const 1))))

  (func $frame (param $c i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (if (global.get $deep) (then (return_call $frame (local.get $c))))
    (global.set $sp (local.get $b))
    (local.set $r (call $high (local.get $b) (local.get $c)))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $outer (export "outer") (param $x i32) (param $c i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store offset=4 (local.get $b) (local.get $x))
    (local.set $r (i32.add (call $frame (local.get $c)) (local.get $x)))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $far (param $c i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (if (global.get $deep) (then (return_call $far (local.get $c))))
    (global.set $sp (local.get $b))
    (local.set $r (if (result i32) (local.get $c)
      (then (i32.load (i32.add (local.get $b) (i32.const 0x80000014))))
      (else (i32.const 1))))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $higher (export "higher") (param $x i32) (param $c i32) (result i32)
    (local $b i32) (local $r i32)
    (local.set $b (i32.sub (global.get $sp) (i32.const 16)))
    (global.set $sp (local.get $b))
    (i32.store offset=4 (local.get $b) (local.get $x))
    (local.set $r (i32.add (call $far (local.get $c)) (local.get $x)))
    (global.set $sp (i32.add (local.get $b) (i32.const 16)))
    (local.get $r))

  (func $beyond (export "beyond") (param $p i32) (result i32)
    (i32.load $m64 (i64.add (i64.extend_i32_u (local.get $p)) (i64.const 0x7ffffffffffffffb))))
)

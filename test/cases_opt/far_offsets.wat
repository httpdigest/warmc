;; Offsets of an address up to the ends of what 64 bits hold: a load's own,
;; what is added to its base, their sums, and how far two of them are apart
;; (opt.c access_root and places_apart, which the memory passes, licm and slp
;; ask; fx_scan_direct, addr_sum, rp_le_known).  A memory with 64-bit
;; addresses brings any of them.  The sums and the differences are taken
;; modulo 2^64, as the addresses are: a signed one that does not fit is
;; undefined in C, and shows where this module goes through the sanitizers'
;; build (test/run_asan.sh).  Here an access that far away traps:
;;
;;   past     8 and 2^63 - 1 added
;;   below    2^63 taken off
;;   apart    a place 2^64 - 16 past another, so 16 below it
;;   half     two places 2^63 apart
;;   carried  as half, of a word a loop reads and writes
;;   calls    a call whose stores are that far from the stack pointer
;;   frame    a load that far from the frame of the function called
;;   own      two bytes next to each other, far off by their own offsets and
;;            by their base's
;;   two      by two constants of one sum, which come round to $p + $q - 32
;;   off      by one taken off
;;   ends     one at either end of the range
;;   same     one place and the next, by two sums of different constants
;;   steps    a counter's bound rounded down to a multiple of its step
;;
;;   clear    as frame, the load from the caller's own frame: it goes out of
;;            the loop
;;   inside   as frame, the load the word the called function stores first
;;
;; 32 bits have such sums too: $p + 2^31 - 1 is the place next to $p - 2^31.
;; Two accesses are apart only where the distance that is left the other way
;; round is enough as well; the second store of each function here goes
;; between the first and a load of the same word:
;;
;;   over     three of its bytes are the word's, that way round
;;   round    it is next to the word, that way round
;;   wider    it is eight bytes, and its upper half is the word, that way
;;            round
;;   touch    it starts at the word's last byte
;;   next     it is next to the word
;;   reach    its upper half is the word
;;   short    it is eight bytes and ends where the word starts
;;   under    the word is its upper half
;;   two32    two bytes joined as in two, of a 32-bit memory
;;
;; stats -O2: loads_fwd=4 ldcomb=1
;; loop: clear \sldr\s=0
;;
;; run: past 64 7 => trap: out of bounds memory access
;; run: below 64 7 => trap: out of bounds memory access
;; run: apart 64 7 => trap: out of bounds memory access
;; run: half 64 7 => trap: out of bounds memory access
;; run: carried 64 3 => trap: out of bounds memory access
;; run: calls 5 => trap: out of bounds memory access
;; run: frame 2 => trap: out of bounds memory access
;; run: clear 3 => i64:15
;; run: inside 3 => i64:23
;; run: own 64 => trap: out of bounds memory access
;; run: two 9 23 => i32:21073
;; run: two 9 22 => trap: out of bounds memory access
;; run: off 64 => trap: out of bounds memory access
;; run: ends 64 => trap: out of bounds memory access
;; run: same 64 => trap: out of bounds memory access
;; run: steps 5 => i32:5
;; run: over 0x80000064 0x11223344 0x55667788 => i32:1719109700
;; run: round 0x80000064 0x11223344 0x55667788 => i32:287454020
;; run: wider 0x80000064 0x11223344 0x55667788 => i32:0
;; run: touch 100 0x11223344 0x55667788 => i32:-2011024572
;; run: next 100 0x11223344 0x55667788 => i32:287454020
;; run: reach 100 0x11223344 0x55667788 => i32:0
;; run: short 100 0x11223344 0x55667788 => i32:287454020
;; run: under 100 0x11223344 0x55667788 => i64:6153737367135073092
;; run: two32 9 23 => i32:25185

(module
  (type $A (array (mut i32)))
  (memory $m i64 1)
  (memory $n 1)
  (data (memory $m) (i64.const 0) "\51\52")
  (data (memory $n) (i32.const 0) "\61\62")
  (global $sp (mut i64) (i64.const 4096))

  (func (export "past") (param $p i64) (param $x i64) (result i64)
    (i64.store (i64.add (local.get $p) (i64.const 8)) (local.get $x))
    (i64.store (local.get $p) (i64.const 1))
    (i64.load offset=0x7fffffffffffffff (i64.add (local.get $p) (i64.const 8))))

  (func (export "below") (param $p i64) (param $x i64) (result i64)
    (i64.store (local.get $p) (local.get $x))
    (i64.store (i64.sub (local.get $p) (i64.const -0x8000000000000000)) (i64.const 1))
    (i64.load (local.get $p)))

  (func (export "apart") (param $p i64) (param $x i64) (result i64)
    (i64.store offset=0x7ffffffffffffff8 (local.get $p) (local.get $x))
    (i64.store (i64.add (local.get $p) (i64.const -0x7ffffffffffffff8)) (i64.const 1))
    (i64.load offset=0x7ffffffffffffff8 (local.get $p)))

  (func (export "half") (param $p i64) (param $x i64) (result i64)
    (i64.store offset=0x8000000000000000 (local.get $p) (local.get $x))
    (i64.store (local.get $p) (i64.const 1))
    (i64.load offset=0x8000000000000000 (local.get $p)))

  (func (export "carried") (param $p i64) (param $n i32) (result i64)
    (loop $l
      (i64.store (local.get $p) (i64.add (i64.load (local.get $p)) (i64.const 3)))
      (i64.store offset=0x8000000000000000 (local.get $p) (i64.const 1))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.load (local.get $p)))

  (func $beyond (param $x i64) (local $t i64)
    (local.set $t (global.get $sp))
    (i64.store (i64.add (local.get $t) (i64.const 0x7fffffffffffffff)) (local.get $x))
    (i64.store offset=8 (i64.add (local.get $t) (i64.const 0x7fffffffffffffff)) (local.get $x)))
  (func (export "calls") (param $x i64) (result i64)
    (call $beyond (local.get $x))
    (i64.load (i64.const 8)))

  ;; too large to be made part of its caller, which calls it twice
  (func $fill (param $x i64) (local $b i64)
    (local.set $b (i64.sub (global.get $sp) (i64.const 512)))
    (i64.store offset=0 (local.get $b) (i64.add (local.get $x) (i64.const 0)))
    (i64.store offset=8 (local.get $b) (i64.add (local.get $x) (i64.const 1)))
    (i64.store offset=16 (local.get $b) (i64.add (local.get $x) (i64.const 2)))
    (i64.store offset=24 (local.get $b) (i64.add (local.get $x) (i64.const 3)))
    (i64.store offset=32 (local.get $b) (i64.add (local.get $x) (i64.const 4)))
    (i64.store offset=40 (local.get $b) (i64.add (local.get $x) (i64.const 5)))
    (i64.store offset=48 (local.get $b) (i64.add (local.get $x) (i64.const 6)))
    (i64.store offset=56 (local.get $b) (i64.add (local.get $x) (i64.const 7)))
    (i64.store offset=64 (local.get $b) (i64.add (local.get $x) (i64.const 8)))
    (i64.store offset=72 (local.get $b) (i64.add (local.get $x) (i64.const 9)))
    (i64.store offset=80 (local.get $b) (i64.add (local.get $x) (i64.const 10)))
    (i64.store offset=88 (local.get $b) (i64.add (local.get $x) (i64.const 11)))
    (i64.store offset=96 (local.get $b) (i64.add (local.get $x) (i64.const 12)))
    (i64.store offset=104 (local.get $b) (i64.add (local.get $x) (i64.const 13)))
    (i64.store offset=112 (local.get $b) (i64.add (local.get $x) (i64.const 14)))
    (i64.store offset=120 (local.get $b) (i64.add (local.get $x) (i64.const 15)))
    (i64.store offset=128 (local.get $b) (i64.add (local.get $x) (i64.const 16)))
    (i64.store offset=136 (local.get $b) (i64.add (local.get $x) (i64.const 17)))
    (i64.store offset=144 (local.get $b) (i64.add (local.get $x) (i64.const 18)))
    (i64.store offset=152 (local.get $b) (i64.add (local.get $x) (i64.const 19)))
    (i64.store offset=160 (local.get $b) (i64.add (local.get $x) (i64.const 20)))
    (i64.store offset=168 (local.get $b) (i64.add (local.get $x) (i64.const 21)))
    (i64.store offset=176 (local.get $b) (i64.add (local.get $x) (i64.const 22)))
    (i64.store offset=184 (local.get $b) (i64.add (local.get $x) (i64.const 23)))
    (i64.store offset=192 (local.get $b) (i64.add (local.get $x) (i64.const 24)))
    (i64.store offset=200 (local.get $b) (i64.add (local.get $x) (i64.const 25)))
    (i64.store offset=208 (local.get $b) (i64.add (local.get $x) (i64.const 26)))
    (i64.store offset=216 (local.get $b) (i64.add (local.get $x) (i64.const 27)))
    (i64.store offset=224 (local.get $b) (i64.add (local.get $x) (i64.const 28)))
    (i64.store offset=232 (local.get $b) (i64.add (local.get $x) (i64.const 29)))
    (i64.store offset=240 (local.get $b) (i64.add (local.get $x) (i64.const 30)))
    (i64.store offset=248 (local.get $b) (i64.add (local.get $x) (i64.const 31)))
    (i64.store offset=256 (local.get $b) (i64.add (local.get $x) (i64.const 32)))
    (i64.store offset=264 (local.get $b) (i64.add (local.get $x) (i64.const 33)))
    (i64.store offset=272 (local.get $b) (i64.add (local.get $x) (i64.const 34)))
    (i64.store offset=280 (local.get $b) (i64.add (local.get $x) (i64.const 35)))
    (i64.store offset=288 (local.get $b) (i64.add (local.get $x) (i64.const 36)))
    (i64.store offset=296 (local.get $b) (i64.add (local.get $x) (i64.const 37)))
    (i64.store offset=304 (local.get $b) (i64.add (local.get $x) (i64.const 38)))
    (i64.store offset=312 (local.get $b) (i64.add (local.get $x) (i64.const 39)))
    (i64.store offset=320 (local.get $b) (i64.add (local.get $x) (i64.const 40)))
    (i64.store offset=328 (local.get $b) (i64.add (local.get $x) (i64.const 41)))
    (i64.store offset=336 (local.get $b) (i64.add (local.get $x) (i64.const 42)))
    (i64.store offset=344 (local.get $b) (i64.add (local.get $x) (i64.const 43)))
    (i64.store offset=352 (local.get $b) (i64.add (local.get $x) (i64.const 44)))
    (i64.store offset=360 (local.get $b) (i64.add (local.get $x) (i64.const 45)))
    (i64.store offset=368 (local.get $b) (i64.add (local.get $x) (i64.const 46)))
    (i64.store offset=376 (local.get $b) (i64.add (local.get $x) (i64.const 47))))
  (func $frame (export "frame") (param $n i32) (result i64)
    (local $t i64) (local $b i64) (local $s i64)
    (local.set $t (global.get $sp))
    (local.set $b (i64.add (local.get $t) (i64.const -16)))
    (global.set $sp (local.get $b))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load offset=0x7ffffffffffffff8 (local.get $t))))
      (call $fill (local.get $s))
      (call $fill (i64.add (local.get $s) (i64.const 1)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (global.set $sp (i64.add (local.get $b) (i64.const 16)))
    (local.get $s))

  (func $clear (export "clear") (param $n i32) (result i64)
    (local $t i64) (local $b i64) (local $s i64)
    (local.set $t (global.get $sp))
    (local.set $b (i64.sub (local.get $t) (i64.const 256)))
    (i64.store offset=16 (local.get $b) (i64.const 5))
    (global.set $sp (local.get $b))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load offset=16 (local.get $b))))
      (call $fill (local.get $s))
      (call $fill (i64.add (local.get $s) (i64.const 1)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (global.set $sp (local.get $t))
    (local.get $s))

  (func $inside (export "inside") (param $n i32) (result i64)
    (local $t i64) (local $b i64) (local $s i64)
    (local.set $t (global.get $sp))
    (local.set $b (i64.sub (local.get $t) (i64.const 256)))
    (i64.store (i64.sub (local.get $b) (i64.const 512)) (i64.const 5))
    (global.set $sp (local.get $b))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.load (i64.sub (local.get $b) (i64.const 512)))))
      (call $fill (local.get $s))
      (call $fill (i64.add (local.get $s) (i64.const 1)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (global.set $sp (local.get $t))
    (local.get $s))

  (func (export "own") (param $p i64) (result i32)
    (i32.or
      (i32.load8_u offset=8 (i64.add (local.get $p) (i64.const 0x7fffffffffffffff)))
      (i32.shl (i32.load8_u offset=9 (i64.add (local.get $p) (i64.const 0x7fffffffffffffff))) (i32.const 8))))

  (func (export "two") (param $p i64) (param $q i64) (result i32)
    (i32.or
      (i32.load8_u (i64.add (i64.add (local.get $p) (i64.const 0x7ffffffffffffff0))
                            (i64.add (local.get $q) (i64.const 0x7ffffffffffffff0))))
      (i32.shl (i32.load8_u offset=1 (i64.add (i64.add (local.get $p) (i64.const 0x7ffffffffffffff0))
                                              (i64.add (local.get $q) (i64.const 0x7ffffffffffffff0))))
               (i32.const 8))))

  (func (export "off") (param $p i64) (result i32)
    (i32.or
      (i32.load8_u (i64.sub (local.get $p) (i64.const -0x8000000000000000)))
      (i32.shl (i32.load8_u offset=1 (i64.sub (local.get $p) (i64.const -0x8000000000000000))) (i32.const 8))))

  (func (export "ends") (param $p i64) (result i32)
    (i32.or
      (i32.load8_u (i64.add (local.get $p) (i64.const -0x7fffffffffffffff)))
      (i32.shl (i32.load8_u (i64.add (local.get $p) (i64.const 0x7fffffffffffffff))) (i32.const 8))))

  (func (export "same") (param $p i64) (result i32)
    (i32.or
      (i32.load8_u offset=0x20 (i64.add (local.get $p) (i64.const 0x7ffffffffffffff0)))
      (i32.shl (i32.load8_u offset=1 (i64.add (local.get $p) (i64.const -0x7ffffffffffffff0))) (i32.const 8))))

  (func (export "steps") (param $x i32) (result i32) (local $a (ref null $A)) (local $j i64)
    (local.set $a (array.new_default $A (i32.const 100)))
    (loop $l
      (array.set $A (local.get $a) (i32.wrap_i64 (local.get $j)) (local.get $x))
      (br_if $l (i64.le_s (local.tee $j (i64.add (local.get $j) (i64.const 8)))
                          (i64.const -0x7fffffffffffffff))))
    (array.get $A (local.get $a) (i32.const 0)))

  (func (export "over") (param $p i32) (param $x i32) (param $y i32) (result i32)
    (i32.store $n (i32.add (local.get $p) (i32.const 0x7fffffff)) (local.get $x))
    (i32.store $n (i32.add (local.get $p) (i32.const 0x80000000)) (local.get $y))
    (i32.load $n (i32.add (local.get $p) (i32.const 0x7fffffff))))

  (func (export "round") (param $p i32) (param $x i32) (param $y i32) (result i32)
    (i32.store $n (i32.add (local.get $p) (i32.const 0x7ffffffc)) (local.get $x))
    (i32.store $n (i32.add (local.get $p) (i32.const 0x80000000)) (local.get $y))
    (i32.load $n (i32.add (local.get $p) (i32.const 0x7ffffffc))))

  (func (export "wider") (param $p i32) (param $x i32) (param $y i32) (result i32)
    (i32.store $n (i32.add (local.get $p) (i32.const 0x80000000)) (local.get $x))
    (i64.store $n (i32.add (local.get $p) (i32.const 0x7ffffffc)) (i64.extend_i32_u (local.get $y)))
    (i32.load $n (i32.add (local.get $p) (i32.const 0x80000000))))

  (func (export "touch") (param $p i32) (param $x i32) (param $y i32) (result i32)
    (i32.store $n (local.get $p) (local.get $x))
    (i32.store $n offset=3 (local.get $p) (local.get $y))
    (i32.load $n (local.get $p)))

  (func (export "next") (param $p i32) (param $x i32) (param $y i32) (result i32)
    (i32.store $n (local.get $p) (local.get $x))
    (i32.store $n offset=4 (local.get $p) (local.get $y))
    (i32.load $n (local.get $p)))

  (func (export "reach") (param $p i32) (param $x i32) (param $y i32) (result i32)
    (i32.store $n offset=4 (local.get $p) (local.get $x))
    (i64.store $n (local.get $p) (i64.extend_i32_u (local.get $y)))
    (i32.load $n offset=4 (local.get $p)))

  (func (export "short") (param $p i32) (param $x i32) (param $y i32) (result i32)
    (i32.store $n offset=8 (local.get $p) (local.get $x))
    (i64.store $n (local.get $p) (i64.extend_i32_u (local.get $y)))
    (i32.load $n offset=8 (local.get $p)))

  (func (export "under") (param $p i32) (param $x i32) (param $y i32) (result i64)
    (i64.store $n (local.get $p) (i64.extend_i32_u (local.get $x)))
    (i32.store $n offset=4 (local.get $p) (local.get $y))
    (i64.load $n (local.get $p)))

  (func (export "two32") (param $p i32) (param $q i32) (result i32)
    (i32.or
      (i32.load8_u $n (i32.add (i32.add (local.get $p) (i32.const 0x7ffffff0))
                               (i32.add (local.get $q) (i32.const 0x7ffffff0))))
      (i32.shl (i32.load8_u $n offset=1 (i32.add (i32.add (local.get $p) (i32.const 0x7ffffff0))
                                                 (i32.add (local.get $q) (i32.const 0x7ffffff0))))
               (i32.const 8))))
)

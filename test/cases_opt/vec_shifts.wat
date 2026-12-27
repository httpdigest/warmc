;; Loops that shift or rotate every word of an array by one number, made
;; vector loops (opt.c v_build): OPwidth_amount, by nothing, by one, by one
;; less than the word's width, by the width, one past it and twice the
;; width.  A rotate is two shifts of the lanes, and by nothing it is the word
;; as it is: a rotate right by 0 is no shift left by all of a lane's bits.
;; Folding takes a shift or rotate by nothing away, so they are compiled
;; without it too.  From test/gen_vec_shifts.py, which works out the answers.
;;
;; stats -O2 -fno-fold a64: vectorised=60
;; flags: -O2 -fno-fold
;;
;; run: shl32_0 21 => i64:-1011041566019045277
;; run: shl32_1 21 => i64:-4874749149606612794
;; run: shl32_31 21 => i64:4705803795005702144
;; run: shl32_32 21 => i64:-1011041566019045277
;; run: shl32_33 21 => i64:-4874749149606612794
;; run: shl32_64 21 => i64:-1011041566019045277
;; run: shr_u32_0 21 => i64:-1011041566019045277
;; run: shr_u32_1 21 => i64:6895113866048070503
;; run: shr_u32_31 21 => i64:-7386637145109346195
;; run: shr_u32_32 21 => i64:-1011041566019045277
;; run: shr_u32_33 21 => i64:6895113866048070503
;; run: shr_u32_64 21 => i64:-1011041566019045277
;; run: shr_s32_0 21 => i64:-1011041566019045277
;; run: shr_s32_1 21 => i64:-797448991625551001
;; run: shr_s32_31 21 => i64:-553221148407318637
;; run: shr_s32_32 21 => i64:-1011041566019045277
;; run: shr_s32_33 21 => i64:-797448991625551001
;; run: shr_s32_64 21 => i64:-1011041566019045277
;; run: rotl32_0 21 => i64:-1011041566019045277
;; run: rotl32_1 21 => i64:-5836454110241588277
;; run: rotl32_31 21 => i64:-9169807493962243225
;; run: rotl32_32 21 => i64:-1011041566019045277
;; run: rotl32_33 21 => i64:-5836454110241588277
;; run: rotl32_64 21 => i64:-1011041566019045277
;; run: rotr32_0 21 => i64:-1011041566019045277
;; run: rotr32_1 21 => i64:-9169807493962243225
;; run: rotr32_31 21 => i64:-5836454110241588277
;; run: rotr32_32 21 => i64:-1011041566019045277
;; run: rotr32_33 21 => i64:-9169807493962243225
;; run: rotr32_64 21 => i64:-1011041566019045277
;; run: shl64_0 21 => i64:2197968117209520677
;; run: shl64_1 21 => i64:4395936234419041354
;; run: shl64_63 21 => i64:-9223372036854775808
;; run: shl64_64 21 => i64:2197968117209520677
;; run: shl64_65 21 => i64:4395936234419041354
;; run: shl64_128 21 => i64:2197968117209520677
;; run: shr_u64_0 21 => i64:2197968117209520677
;; run: shr_u64_1 21 => i64:2137591211590338121
;; run: shr_u64_63 21 => i64:257003591863894366
;; run: shr_u64_64 21 => i64:2197968117209520677
;; run: shr_u64_65 21 => i64:2137591211590338121
;; run: shr_u64_128 21 => i64:2197968117209520677
;; run: shr_s64_0 21 => i64:2197968117209520677
;; run: shr_s64_1 21 => i64:2137591211590338121
;; run: shr_s64_63 21 => i64:257003591863894366
;; run: shr_s64_64 21 => i64:2197968117209520677
;; run: shr_s64_65 21 => i64:2137591211590338121
;; run: shr_s64_128 21 => i64:2197968117209520677
;; run: rotl64_0 21 => i64:2197968117209520677
;; run: rotl64_1 21 => i64:-2489314434543769352
;; run: rotl64_63 21 => i64:-7085780825264437687
;; run: rotl64_64 21 => i64:2197968117209520677
;; run: rotl64_65 21 => i64:-2489314434543769352
;; run: rotl64_128 21 => i64:2197968117209520677
;; run: rotr64_0 21 => i64:2197968117209520677
;; run: rotr64_1 21 => i64:-7085780825264437687
;; run: rotr64_63 21 => i64:-2489314434543769352
;; run: rotr64_64 21 => i64:2197968117209520677
;; run: rotr64_65 21 => i64:-7085780825264437687
;; run: rotr64_128 21 => i64:2197968117209520677
(module
  (memory 1)
  (data (i32.const 1024) "\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\80\ff\ff\ff\ff\ff\ff\ff\ff\00\00\00\80\00\00\00\00\01\00\00\00\00\00\00\80\00\00\00\80\ff\ff\ff\7f\ef\cd\ab\89\67\45\23\01\06\8d\d8\20\12\54\84\53\3d\09\82\a1\cb\cd\bb\f1\28\b5\4f\22\85\47\f3\8f\47\31\39\a3\3e\c1\2a\2e\72\bd\e2\23\f8\3a\62\cc\69\39\ac\ac\b1\b4\99\6a\84\a4\19\2d\6b\2e\d1\08\b3\20\c3\ad\24\a8\08\a7\ae\ac\8c\2e\de\21\40\45\c5\28\76\af\97\9b\77\e3\f0\d4\23\28\51\15\af\81\ef\50\ed\a8\0a\8f\e6\1f\1a\dc\56\29\c4\08\1e\be\31\58\00\aa\7d\82\55\5c\2c\c4\cd\2a\37\fc\8c\fa\5b\40\b7\ab\f0\75\c4\98\76\cc\60\34\aa\ef\fb\36\6d\48\2a\b5\63\69\33\d5\98\f7\97\35\1d\e3\6a\73\b7\73\41\b6\d6\5c\a2\11\a2\ff\0a\37\90\d6\d9\af\d9\7b\f4\b7\49\50\11\4e\f4\e7\a1\30\03\ca\48\ec\e3\63\6b\b1\bc\43\80\8a\1e\ef\d4\31\76\bd\b7\28")
  (func (export "shl32_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl32_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl32_31") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 31)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl32_32") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 32)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl32_33") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 33)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl32_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u32_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_u (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u32_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_u (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u32_31") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_u (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 31)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u32_32") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_u (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 32)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u32_33") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_u (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 33)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u32_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_u (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s32_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_s (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s32_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_s (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s32_31") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_s (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 31)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s32_32") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_s (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 32)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s32_33") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_s (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 33)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s32_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.shr_s (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl32_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl32_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl32_31") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 31)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl32_32") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 32)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl32_33") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 33)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl32_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotl (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr32_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotr (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr32_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotr (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr32_31") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotr (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 31)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr32_32") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotr (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 32)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr32_33") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotr (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 33)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr32_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i32.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))
        (i32.rotr (i32.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.extend_i32_u (i32.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 2)))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl64_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl64_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl64_63") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 63)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl64_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl64_65") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 65)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shl64_128") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 128)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u64_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_u (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u64_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_u (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u64_63") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_u (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 63)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u64_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_u (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u64_65") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_u (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 65)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_u64_128") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_u (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 128)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s64_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_s (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s64_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_s (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s64_63") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_s (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 63)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s64_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_s (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s64_65") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_s (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 65)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "shr_s64_128") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.shr_s (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 128)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl64_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl64_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl64_63") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 63)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl64_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl64_65") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 65)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotl64_128") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotl (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 128)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr64_0") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotr (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr64_1") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotr (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 1)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr64_63") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotr (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 63)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr64_64") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotr (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 64)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr64_65") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotr (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 65)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func (export "rotr64_128") (param $n i32) (result i64) (local $i i32) (local $h i64)
    (loop $l
      (i64.store (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))
        (i64.rotr (i64.load (i32.add (i32.const 1024) (i32.shl (local.get $i) (i32.const 3)))) (i64.const 128)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (i64.mul (i64.xor (local.get $h) (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))) (i64.const 1099511628211)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h)))

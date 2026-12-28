;; What is asked ahead of a loop in vectors when the program runs, and what need
;; not be (opt.c vectorize_one): the code, where no answer would tell.
;;
;;   same_place  b[i] = a[i] + 1: where a is b it is no harm, and nothing asks
;;   ahead       b[i] = a[i + 4] + 1: the same, every element read before it is
;;               written
;;   behind      b[i + 4] = a[i] + 1: no more than a vector apart where they are
;;               one, which is asked, so that a round may be four vectors
;;   moved moved_dn
;;               b[i] = a[i + p], references: one array.copy unless a is b and a
;;               round reads what one before it wrote; so the places are asked
;;               for, not only the arrays (refs makes such an array: the runtime
;;               is told of the types whose arrays the module makes).  A loop too
;;               short for the call is known by three instructions: how far the
;;               tests let it go and what the call needs is behind the function's
;;               end, and no value has a register the callee keeps because of it
;;   once both   an array that may be none, read and written, and two of them,
;;               a[i] += b[i]: each asked for once
;;   known       one whose length is read ahead of the loop: there, and no more
;;   dropped     one that is b or none, in bounds by b's length and read for
;;               nothing: asked for ahead, and loaded in no round
;;   beside      an i64 counter, and a test of one of 32 bits: the rounds that
;;               lets pass, up to 2^32, are no number below 0
;;   front       d[i] = k going down, and a[i - 196] = 3 if the last i is no less
;;               than 196, which the loop asks in every round with -fno-licm:
;;               d, of another type, lies right ahead of a, and vectors that read
;;               and write back what is ahead of a undo what they wrote to d
;;
;; shape: same_place \sc?cmp\s+x=0
;; shape: ahead \sc?cmp\s+x=0
;; shape: behind \sc?cmp\s+x=2
;; shape: behind \sldp\s+q=2
;; shape: moved \sccmp\s+w\d+, w\d+, #0x2, eq$=1
;; shape: moved_dn \sccmp\s+w\d+, w\d+, #0x0, eq$=1
;; shape: moved \scsel\s=2
;; late: moved \scsel\s=2
;; shape: moved_dn \scsel\s=2
;; late: moved_dn \scsel\s=2
;; shape: moved \sst[pr]\s+x2[4-8]=0
;; shape: moved_dn \sst[pr]\s+x2[4-8]=0
;; shape: moved \smovk\s=0
;; shape: once \scbz\s+x=1
;; shape: both \sccmp\s+x=0
;; shape: known \scbz\s+x=1
;; shape: dropped \s(ldr|ldp)\s+q=0
;; shape: beside \ssxtw=0
;; stats -O2: vectorised=15 ref_moves=2
;; flags: -O2 -fno-licm
;;
;; run: dropped_run 90 1 => i32:4005
;; run: dropped_run 90 0 => trap: null reference
;; run: dropped_run 0 0 => i32:0
;; run: beside_run 1000 5000 => i32:498884
;; run: beside_run 5000 1000 => i32:498884
;; run: front 0 7 => i32:1400
;; run: front 100 7 => i32:700
;; run: front 190 7 => i32:70
;; run: front 196 7 => i32:40
(module
  (type $i32s (array (mut i32)))
  (type $f32s (array (mut f32)))
  (type $box (struct (field i32)))
  (type $refs (array (mut (ref null $box))))
  (func (export "refs") (param $n i32) (result i32) (array.len (array.new_default $refs (local.get $n))))
  (func $same_place (export "same_place") (param $a (ref $i32s)) (param $b (ref $i32s)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i32s (local.get $b) (local.get $i) (i32.add (array.get $i32s (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))))
  (func $ahead (export "ahead") (param $a (ref $i32s)) (param $b (ref $i32s)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 4)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i32s (local.get $b) (local.get $i) (i32.add (array.get $i32s (local.get $a) (i32.add (local.get $i) (i32.const 4))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))))
  (func $behind (export "behind") (param $a (ref $i32s)) (param $b (ref $i32s)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 4)) (array.len (local.get $b))))
      (array.set $i32s (local.get $b) (i32.add (local.get $i) (i32.const 4)) (i32.add (array.get $i32s (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))))
  (func $moved (export "moved") (param $a (ref $refs)) (param $b (ref $refs)) (param $p i32) (param $i i32) (param $n i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))))
  (func $moved_dn (export "moved_dn") (param $a (ref $refs)) (param $b (ref $refs)) (param $p i32) (param $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.ge_s (local.get $i) (i32.const 0))))))
  (func $once (export "once") (param $a (ref null $i32s)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (array.set $i32s (local.get $a) (local.get $i) (i32.add (array.get $i32s (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))))
  (func $both (export "both") (param $a (ref null $i32s)) (param $b (ref null $i32s)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i32s (local.get $a) (local.get $i)
        (i32.add (array.get $i32s (local.get $a) (local.get $i)) (array.get $i32s (local.get $b) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))))
  (func $known (export "known") (param $a (ref null $i32s)) (local $i i32) (local $n i32)
    (local.set $n (array.len (local.get $a)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (array.set $i32s (local.get $a) (local.get $i) (i32.add (array.get $i32s (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func $dropped (export "dropped") (param $b (ref null $i32s)) (param $z i32) (local $a (ref null $i32s)) (local $n i32) (local $i i32)
    (if (local.get $z) (then (local.set $a (local.get $b))))
    (local.set $n (array.len (local.get $b)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (drop (array.get $i32s (local.get $a) (local.get $i)))
      (array.set $i32s (local.get $b) (local.get $i) (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "dropped_run") (param $n i32) (param $z i32) (result i32) (local $b (ref $i32s)) (local $i i32) (local $s i32)
    (local.set $b (array.new_default $i32s (local.get $n)))
    (call $dropped (local.get $b) (local.get $z))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $i32s (local.get $b) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func $beside (export "beside") (param $n i64) (param $m i32) (result i32) (local $j i64) (local $i i32) (local $s i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $m)))
      (local.set $s (i32.add (local.get $s) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i64.lt_u (local.tee $j (i64.add (local.get $j) (i64.const 1))) (local.get $n)))))
    (i32.xor (local.get $s) (local.get $i)))
  (func (export "beside_run") (param $n i32) (param $m i32) (result i32)
    (call $beside (i64.extend_i32_u (local.get $n)) (local.get $m)))
  (func $front (param $a (ref $f32s)) (param $d (ref $i32s)) (param $lo i32) (param $k i32) (local $i i32)
    (if (i32.gt_u (array.len (local.get $d)) (array.len (local.get $a))) (then (return)))
    (if (i32.lt_s (local.get $lo) (i32.const 0)) (then (return)))
    (local.set $i (i32.sub (array.len (local.get $d)) (i32.const 1)))
    (block $x (loop $l
      (br_if $x (i32.lt_s (local.get $i) (local.get $lo)))
      (array.set $i32s (local.get $d) (local.get $i) (local.get $k))
      (if (i32.ge_s (local.get $lo) (i32.const 196))
        (then (array.set $f32s (local.get $a) (i32.sub (local.get $i) (i32.const 196)) (f32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "front") (param $lo i32) (param $k i32) (result i32) (local $d (ref $i32s)) (local $a (ref $f32s)) (local $i i32) (local $s i32)
    (local.set $d (array.new_default $i32s (i32.const 200)))
    (local.set $a (array.new_default $f32s (i32.const 200)))
    (call $front (local.get $a) (local.get $d) (local.get $lo) (local.get $k))
    (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (array.get $i32s (local.get $d) (local.get $i))
        (i32.trunc_f32_s (array.get $f32s (local.get $a) (local.get $i))))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 200))))
    (local.get $s))
)

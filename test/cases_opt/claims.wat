;; A value's reference type is a claim every pass may read off it -- that it
;; is no null, that it is a $Q -- so a conversion to such a type, which what
;; stands before it proves (a branch on the null test, a cast's check), may
;; go to a loop's preheader only where it is proven there too (opt.c
;; gc_claim_holds_at).  LICM moved one off a reference the loop never
;; changes, past the test that says it is no null; the reads behind the test
;; followed, needing no check of a value whose type takes no null, and the
;; program read address 24 where the loop has nothing to do or has to trap.
;;
;; The reference is null where p is 0, a $Q holding 40 where it is 1, for
;; those of an unknown type a $P, which is no $Q, where it is 2 and an $R,
;; which is one, where it is 3; n counts the rounds.
;;
;;   onnull     br_on_null ahead of the reads
;;   nonnull    br_on_non_null to them
;;   isnull     ref.is_null, a branch
;;   asnonnull  ref.as_non_null in the odd rounds: it traps, and in a call of
;;              no odd round it does not
;;   always     ref.as_non_null in every round
;;   nested     two loops, neither changing the reference
;;   oncast     br_on_cast to the reads
;;   castfail   br_on_cast_fail ahead of them
;;   castodd    ref.cast in the odd rounds: it traps
;;   castnever  ref.cast in a round that never comes
;;   arrlen     an array's length for the object's field
;;   arrget     an array's element, the index the same in every round
;;   phi        the reference a loop's param that another loop fills
;;   castall    ref.cast in every round, and the $Q's 2 read: the check goes
;;              to the preheader, and the conversion and the read, which it
;;              proves there, with it
;;   castcall   the same and then a call, which keeps the loop one: the
;;              $Q's fixed field is read once, ahead
;;   castahead  the check made ahead of the loop, the $Q read in the odd
;;              rounds: nothing of it stays in the loop
;;   wrongtype  a reference known to be no null, cast in the odd rounds: it
;;              traps where it is no $Q, and does not in a call of none
;;   castnull   the cast is to a type that takes a null, which proves none:
;;              ref.as_non_null in the odd rounds, a trap
;;   castother  the cast is of another reference, the $Q read in the odd
;;              rounds where it is no null
;;   pickodd    a select typed to take no null of a $Q and an $R, each made
;;              non-null just before it, in the odd rounds: it traps where
;;              they are null, and does not in a call of none
;;   pickmerge  the same of two $Qs, each by way of a block whose type takes
;;              no null, and which goes, as it has the one value on every way
;;   pickhalf   the $Q made non-null ahead of the loop and the $R, null
;;              where p is 4, in the odd rounds
;;   pickahead  the two made non-null ahead of the loop: nothing of the
;;              select stays in it
;;   extodd     by way of such a block to an externref and back, tested for
;;              an $R and cast to a $Q, in the odd rounds
;;   extahead   the same with the trap on null ahead: neither conversion
;;              stays in the loop
;;
;; and where the claim is the field's of an object made a value (pass_escape),
;; which is null, whatever the field's type says, while there is no object:
;;
;;   access root trap typedcast typedtest
;;              what a call that gives no null gave, held in a local that
;;              may: read, read past a cast that takes a null, made
;;              non-null, cast or tested past a test that takes a null --
;;              nothing asks for a null again
;;   guarded    an element read in a loop behind its own bounds test: ahead
;;              of the loop it may be out of bounds, null or not
;;
;;   walk       a list whose nodes are cast in every round, and the uncast
;;              reference compared after: one register holds both, and no
;;              move makes the one of the other (codegen.c free_converts)
;;
;;   missing    made anew each round, read in the next: the first has none
;;   once       made ahead of the loop where p is not 0
;;   onceodd    read in the odd rounds, a trap where there is none
;;   inner      its field read past the null test, and that field's object in
;;              the odd rounds of a loop
;;   kept       the same past a trap on null, which leaves the merge: the
;;              field is no null again, so the read goes to the preheader
;;
;; Answers worked out by hand: 40 a round that reads the $Q, in missing 40 or
;; 2, by the round before.
;;
;; shape: access cbz=0
;; shape: root cbz=0
;; shape: trap cbz=0
;; shape: typedcast ldr\sw\d+,\s\[x\d+\]=1
;; shape: typedtest ldr\sw\d+,\s\[x\d+\]=1
;; loop: walk mov\sx\d,\sx\d$=0
;; shape: missing warmc_struct_new=0
;; shape: once warmc_struct_new=0
;; shape: onceodd warmc_struct_new=0
;; shape: inner warmc_struct_new=0
;; loop: castall ldr=0
;; loop: castcall ldr=0
;; loop: castahead ldr=0
;; loop: kept ldr=0
;; loop: inner ldr=0
;; loop: pickahead csel=0
;; loop: pickahead ldr=0
;; loop: extahead bl=0
;;
;; run: onnull 0 3 => i32:0
;; run: onnull 1 3 => i32:120
;; run: nonnull 0 3 => i32:0
;; run: nonnull 1 3 => i32:120
;; run: isnull 0 3 => i32:0
;; run: isnull 1 3 => i32:120
;; run: asnonnull 0 3 => trap: null reference
;; run: asnonnull 0 0 => i32:0
;; run: asnonnull 1 3 => i32:80
;; run: always 0 3 => trap: null reference
;; run: always 1 3 => i32:120
;; run: nested 0 3 => i32:0
;; run: nested 1 3 => i32:480
;; run: oncast 0 3 => i32:0
;; run: oncast 1 3 => i32:120
;; run: oncast 2 3 => i32:0
;; run: oncast 3 3 => i32:120
;; run: castfail 0 3 => i32:0
;; run: castfail 1 3 => i32:120
;; run: castfail 2 3 => i32:0
;; run: castfail 3 3 => i32:120
;; run: castodd 0 3 => trap: cast failure
;; run: castodd 1 3 => i32:80
;; run: castodd 2 3 => trap: cast failure
;; run: castodd 3 3 => i32:80
;; run: castnever 0 3 => i32:0
;; run: castnever 1 3 => i32:0
;; run: castnever 2 3 => i32:0
;; run: arrlen 0 3 => i32:0
;; run: arrlen 1 3 => i32:27
;; run: arrget 0 3 => i32:0
;; run: arrget 1 3 => i32:15
;; run: phi 0 3 => i32:0
;; run: phi 1 3 => i32:120
;; run: castall 0 3 => trap: cast failure
;; run: castall 1 3 => i32:6
;; run: castall 2 3 => trap: cast failure
;; run: castall 3 3 => i32:6
;; run: castcall 0 1 => trap: cast failure
;; run: castcall 1 3 => i32:8
;; run: castcall 2 1 => trap: cast failure
;; run: castcall 3 2 => i32:5
;; run: castahead 0 0 => trap: cast failure
;; run: castahead 1 3 => i32:4
;; run: castahead 2 0 => trap: cast failure
;; run: castahead 3 1 => i32:2
;; run: wrongtype 0 0 => trap: null reference
;; run: wrongtype 1 3 => i32:4
;; run: wrongtype 2 0 => i32:0
;; run: wrongtype 2 2 => trap: cast failure
;; run: wrongtype 3 3 => i32:4
;; run: castnull 0 2 => trap: null reference
;; run: castnull 0 0 => i32:0
;; run: castnull 1 3 => i32:4
;; run: castnull 2 2 => trap: cast failure
;; run: pickodd 0 0 => i32:0
;; run: pickodd 0 3 => trap: null reference
;; run: pickodd 1 3 => i32:80
;; run: pickodd 2 3 => i32:4
;; run: pickmerge 0 0 => i32:0
;; run: pickmerge 0 3 => trap: null reference
;; run: pickmerge 1 3 => i32:80
;; run: pickmerge 2 3 => i32:4
;; run: pickhalf 0 0 => trap: null reference
;; run: pickhalf 1 3 => i32:80
;; run: pickhalf 2 3 => i32:4
;; run: pickhalf 4 0 => i32:0
;; run: pickhalf 4 3 => trap: null reference
;; run: pickahead 0 0 => trap: null reference
;; run: pickahead 1 3 => i32:120
;; run: pickahead 2 3 => i32:6
;; run: extodd 0 0 => i32:0
;; run: extodd 0 3 => trap: null reference
;; run: extodd 1 3 => i32:80
;; run: extodd 2 3 => i32:18
;; run: extahead 0 0 => trap: null reference
;; run: extahead 1 3 => i32:120
;; run: extahead 2 3 => i32:27
;; run: castother 0 3 => i32:6
;; run: castother 1 3 => i32:10
;; run: access 5 => i32:2
;; run: root 1 => i32:2
;; run: root 2 => trap: cast failure
;; run: trap 5 => i32:0
;; run: typedcast 1 => i32:2
;; run: typedcast 2 => i32:-1
;; run: typedcast 3 => i32:2
;; run: typedtest 1 => i32:1
;; run: typedtest 2 => i32:-1
;; run: guarded 2 3 => i32:15
;; run: guarded 3 3 => i32:0
;; run: guarded -1 3 => i32:0
;; run: guarded 1000000000 3 => i32:0
;; run: walk 0 => i32:0
;; run: walk 4 => i32:110
;; run: missing 1 => i32:0
;; run: missing 4 => i32:44
;; run: once 0 3 => i32:0
;; run: once 1 3 => i32:120
;; run: onceodd 0 2 => trap: unreachable executed
;; run: onceodd 0 0 => i32:0
;; run: onceodd 1 3 => i32:80
;; run: inner 0 3 => i32:-1
;; run: inner 1 3 => i32:80
;; run: kept 0 0 => trap: null reference
;; run: kept 1 0 => i32:0
;; run: kept 1 3 => i32:80
(module
  (type $K (struct (field $k i32)))
  (type $any (sub (struct)))
  (type $P (sub final $any (struct (field $k (ref $K)))))
  (type $Q (sub $any (struct (field $h (mut i32)) (field $w i32) (field $k (ref $K)))))
  (type $R (sub final $Q (struct (field $h (mut i32)) (field $w i32) (field $k (ref $K)) (field $r (ref $K)))))
  (type $I (array (mut i32)))
  (type $N (sub final $any (struct (field $next (ref null $any)) (field $v i32))))
  (global $K0 (ref $K) (struct.new $K (i32.const 40)))
  (global $K1 (ref $K) (struct.new $K (i32.const 2)))
  (func $mkq (param $p i32) (result (ref null $Q))
    (if (result (ref null $Q)) (local.get $p)
      (then (struct.new $Q (i32.const 1) (i32.const 2) (global.get $K0)))
      (else (ref.null $Q))))
  (func $mk (param $p i32) (result (ref null $any))
    (if (i32.eq (local.get $p) (i32.const 1))
      (then (return (struct.new $Q (i32.const 1) (i32.const 2) (global.get $K0)))))
    (if (i32.eq (local.get $p) (i32.const 2))
      (then (return (struct.new $P (global.get $K0)))))
    (if (i32.eq (local.get $p) (i32.const 3))
      (then (return (struct.new $R (i32.const 1) (i32.const 2) (global.get $K0) (struct.new $K (i32.const 7))))))
    (ref.null $any))
  ;; a $Q holding 40 where p is 1, an $R, which is one too, holding 2 where
  ;; it is 2, null where it is 0; never inlined
  (func $someq (param $p i32) (result (ref null $Q))
    (if (i32.gt_s (local.get $p) (i32.const 9))
      (then (return (call $someq (i32.sub (local.get $p) (i32.const 1))))))
    (if (i32.eq (local.get $p) (i32.const 2)) (then (return (call $somer (local.get $p)))))
    (call $mkq (local.get $p)))
  (func $somer (param $p i32) (result (ref null $R))
    (if (i32.gt_s (local.get $p) (i32.const 9))
      (then (return (call $somer (i32.sub (local.get $p) (i32.const 1))))))
    (if (result (ref null $R)) (local.get $p)
      (then (struct.new $R (i32.const 1) (i32.const 2) (global.get $K1) (struct.new $K (i32.const 7))))
      (else (ref.null $R))))
  ;; $mk by way of itself, so that it is never inlined
  (func $far (param $p i32) (result (ref null $any))
    (if (i32.gt_s (local.get $p) (i32.const 9))
      (then (return (call $far (i32.sub (local.get $p) (i32.const 1))))))
    (call $mk (local.get $p)))
  (func $mki (param $p i32) (result (ref null $I))
    (if (result (ref null $I)) (local.get $p)
      (then (array.new $I (i32.const 5) (i32.const 9)))
      (else (ref.null $I))))

  (func $onnull (export "onnull") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $s i32)
    (local.set $q (call $mkq (local.get $p)))
    (loop $L
      (block $none
        (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k (br_on_null $none (local.get $q)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $nonnull (export "nonnull") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $s i32)
    (local.set $q (call $mkq (local.get $p)))
    (loop $L
      (block $out
        (local.set $s (i32.add
          (struct.get $K $k (struct.get $Q $k
            (block $some (result (ref $Q))
              (br_on_non_null $some (local.get $q))
              (br $out))))
          (local.get $s))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $isnull (export "isnull") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $s i32)
    (local.set $q (call $mkq (local.get $p)))
    (loop $L
      (if (i32.eqz (ref.is_null (local.get $q)))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k (local.get $q)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $asnonnull (export "asnonnull") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $s i32)
    (local.set $q (call $mkq (local.get $p)))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k (ref.as_non_null (local.get $q))))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $always (export "always") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $s i32)
    (local.set $q (call $mkq (local.get $p)))
    (loop $L
      (local.set $s (i32.add (local.get $s)
        (struct.get $K $k (struct.get $Q $k (ref.as_non_null (local.get $q))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $nested (export "nested") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $s i32) (local $i i32)
    (local.set $q (call $mkq (local.get $p)))
    (loop $L
      (local.set $i (i32.const 4))
      (loop $M
        (block $none
          (local.set $s (i32.add (local.get $s)
            (struct.get $K $k (struct.get $Q $k (br_on_null $none (local.get $q)))))))
        (br_if $M (local.tee $i (i32.sub (local.get $i) (i32.const 1)))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $oncast (export "oncast") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $s i32)
    (local.set $o (call $mk (local.get $p)))
    (loop $L
      (block $out
        (local.set $s (i32.add
          (struct.get $K $k (struct.get $Q $k
            (block $some (result (ref $Q))
              (drop (br_on_cast $some (ref null $any) (ref $Q) (local.get $o)))
              (br $out))))
          (local.get $s))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $castfail (export "castfail") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $s i32)
    (local.set $o (call $mk (local.get $p)))
    (loop $L
      (drop (block $other (result (ref null $any))
        (local.set $s (i32.add
          (struct.get $K $k (struct.get $Q $k
            (br_on_cast_fail $other (ref null $any) (ref $Q) (local.get $o))))
          (local.get $s)))
        (local.get $o)))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $castodd (export "castodd") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $s i32)
    (local.set $o (call $mk (local.get $p)))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k (ref.cast (ref $Q) (local.get $o))))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $castnever (export "castnever") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $s i32)
    (local.set $o (call $mk (local.get $p)))
    (loop $L
      (if (i32.gt_s (local.get $n) (i32.const 100))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k (ref.cast (ref $Q) (local.get $o))))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $pickodd (export "pickodd") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $r (ref null $R)) (local $s i32)
    (local.set $q (call $someq (local.get $p)))
    (local.set $r (call $somer (local.get $p)))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k
            (select (result (ref $Q))
              (ref.as_non_null (local.get $q)) (ref.as_non_null (local.get $r))
              (i32.eq (local.get $p) (i32.const 1)))))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $pickmerge (export "pickmerge") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $r (ref null $Q)) (local $s i32)
    (local.set $q (call $someq (local.get $p)))
    (local.set $r (call $somer (local.get $p)))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k
            (select (result (ref $Q))
              (block $a (result (ref $Q))
                (br_if $a (ref.as_non_null (local.get $q)) (i32.eq (local.get $n) (i32.const 3)))
                (drop) (ref.as_non_null (local.get $q)))
              (block $b (result (ref $Q))
                (br_if $b (ref.as_non_null (local.get $r)) (i32.eq (local.get $n) (i32.const 3)))
                (drop) (ref.as_non_null (local.get $r)))
              (i32.eq (local.get $p) (i32.const 1)))))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $pickhalf (export "pickhalf") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $r (ref null $R)) (local $s i32)
    (local.set $q (ref.as_non_null (call $someq (local.get $p))))
    (local.set $r (call $somer (i32.and (local.get $p) (i32.const 3))))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k
            (select (result (ref $Q))
              (ref.as_non_null (local.get $q)) (ref.as_non_null (local.get $r))
              (i32.eq (local.get $p) (i32.const 1)))))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $pickahead (export "pickahead") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $r (ref null $R)) (local $s i32)
    (local.set $q (ref.as_non_null (call $someq (local.get $p))))
    (local.set $r (ref.as_non_null (call $somer (local.get $p))))
    (loop $L
      (local.set $s (i32.add (local.get $s)
        (struct.get $K $k (struct.get $Q $k
          (select (result (ref $Q))
            (ref.as_non_null (local.get $q)) (ref.as_non_null (local.get $r))
            (i32.eq (local.get $p) (i32.const 1)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  ;; what the reference holds, and 7 besides where it is an $R
  (func $extodd (export "extodd") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $o anyref) (local $s i32)
    (local.set $q (call $someq (local.get $p)))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then
          (local.set $o (any.convert_extern (extern.convert_any
            (block $a (result (ref $Q))
              (br_if $a (ref.as_non_null (local.get $q)) (i32.eq (local.get $n) (i32.const 3)))
              (drop) (ref.as_non_null (local.get $q))))))
          (if (ref.test (ref $R) (local.get $o))
            (then (local.set $s (i32.add (local.get $s)
              (struct.get $K $k (struct.get $R $r (ref.cast (ref $R) (local.get $o))))))))
          (local.set $s (i32.add (local.get $s)
            (struct.get $K $k (struct.get $Q $k (ref.cast (ref $Q) (local.get $o))))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $extahead (export "extahead") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $o anyref) (local $s i32)
    (local.set $q (ref.as_non_null (call $someq (local.get $p))))
    (loop $L
      (local.set $o (any.convert_extern (extern.convert_any
        (block $a (result (ref $Q))
          (br_if $a (ref.as_non_null (local.get $q)) (i32.eq (local.get $n) (i32.const 3)))
          (drop) (ref.as_non_null (local.get $q))))))
      (if (ref.test (ref $R) (local.get $o))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $R $r (ref.cast (ref $R) (local.get $o))))))))
      (local.set $s (i32.add (local.get $s)
        (struct.get $K $k (struct.get $Q $k (ref.cast (ref $Q) (local.get $o))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $arrlen (export "arrlen") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $I)) (local $s i32)
    (local.set $q (call $mki (local.get $p)))
    (loop $L
      (block $none
        (local.set $s (i32.add (local.get $s) (array.len (br_on_null $none (local.get $q))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $arrget (export "arrget") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $I)) (local $s i32)
    (local.set $q (call $mki (local.get $p)))
    (loop $L
      (block $none
        (local.set $s (i32.add (local.get $s)
          (array.get $I (br_on_null $none (local.get $q)) (i32.const 3)))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $phi (export "phi") (param $p i32) (param $n i32) (result i32)
    (local $q (ref null $Q)) (local $s i32) (local $i i32)
    ;; one round of three sets it, where p is not 0
    (local.set $i (i32.const 3))
    (loop $F
      (if (i32.and (i32.eq (local.get $i) (i32.const 2)) (local.get $p))
        (then (local.set $q (struct.new $Q (i32.const 1) (local.get $i) (global.get $K0)))))
      (br_if $F (local.tee $i (i32.sub (local.get $i) (i32.const 1)))))
    (loop $L
      (if (i32.eqz (ref.is_null (local.get $q)))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k (local.get $q)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $castall (export "castall") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $s i32)
    (local.set $o (call $far (local.get $p)))
    (loop $L
      (local.set $s (i32.add (local.get $s)
        (struct.get $Q $w (ref.cast (ref $Q) (local.get $o)))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))

  (func $castcall (export "castcall") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $s i32) (local $t i32)
    (local.set $o (call $far (local.get $p)))
    (loop $L
      (local.set $s (i32.add (i32.add (local.get $s) (local.get $t))
        (struct.get $Q $w (ref.cast (ref $Q) (local.get $o)))))
      (local.set $t (ref.is_null (call $far (i32.const 0))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $castahead (export "castahead") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $s i32)
    (local.set $o (call $far (local.get $p)))
    (drop (ref.cast (ref $Q) (local.get $o)))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $Q $w (ref.cast (ref $Q) (local.get $o)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $wrongtype (export "wrongtype") (param $p i32) (param $n i32) (result i32)
    (local $o (ref $any)) (local $s i32)
    (local.set $o (ref.as_non_null (call $far (local.get $p))))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $Q $w (ref.cast (ref $Q) (local.get $o)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $castnull (export "castnull") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $q (ref null $Q)) (local $s i32)
    (local.set $o (call $far (local.get $p)))
    (loop $L
      (local.set $q (ref.cast (ref null $Q) (local.get $o)))
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $Q $w (ref.as_non_null (local.get $q)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $castother (export "castother") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $any)) (local $q (ref null $any)) (local $s i32)
    (local.set $o (call $far (i32.const 3)))
    (local.set $q (call $far (local.get $p)))
    (loop $L
      (local.set $s (i32.add (local.get $s)
        (struct.get $Q $w (ref.cast (ref $Q) (local.get $o)))))
      (if (i32.and (local.get $n) (i32.const 1))
        (then (if (i32.eqz (ref.is_null (local.get $q)))
          (then (local.set $s (i32.add (local.get $s)
            (struct.get $Q $w (ref.cast (ref $Q) (local.get $q)))))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))

  (func $missing (export "missing") (param $n i32) (result i32)
    (local $o (ref null $Q)) (local $s i32)
    (loop $L
      (if (i32.eqz (ref.is_null (local.get $o)))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k (local.get $o)))))))
      (local.set $o (struct.new $Q (i32.const 1) (local.get $n)
        (if (result (ref $K)) (i32.and (local.get $n) (i32.const 1))
          (then (global.get $K0))
          (else (global.get $K1)))))
      (br_if $L (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $s))
  (func $once (export "once") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $Q)) (local $s i32)
    (if (local.get $p)
      (then (local.set $o (struct.new $Q (i32.const 1) (local.get $n) (global.get $K0)))))
    (loop $L
      (if (i32.eqz (ref.is_null (local.get $o)))
        (then (local.set $s (i32.add (local.get $s)
          (struct.get $K $k (struct.get $Q $k (local.get $o)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $onceodd (export "onceodd") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $Q)) (local $s i32)
    (if (local.get $p)
      (then (local.set $o (struct.new $Q (i32.const 1) (local.get $n) (global.get $K0)))))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then
          (if (ref.is_null (local.get $o)) (then (unreachable)))
          (local.set $s (i32.add (local.get $s)
            (struct.get $K $k (struct.get $Q $k (local.get $o)))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $inner (export "inner") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $Q)) (local $k (ref null $K)) (local $s i32)
    (if (local.get $p)
      (then (local.set $o (struct.new $Q (i32.const 1) (local.get $n) (global.get $K0)))))
    (if (ref.is_null (local.get $o)) (then (return (i32.const -1))))
    (local.set $k (struct.get $Q $k (local.get $o)))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s) (struct.get $K $k (local.get $k))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $kept (export "kept") (param $p i32) (param $n i32) (result i32)
    (local $o (ref null $Q)) (local $k (ref null $K)) (local $s i32)
    (local.set $o (call $mkq (local.get $p)))
    (local.set $k (struct.get $Q $k (ref.as_non_null (local.get $o))))
    (loop $L
      (if (i32.and (local.get $n) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s) (struct.get $K $k (local.get $k))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  ;; what each gives is no null, by its type, and by way of itself, so that
  ;; none is inlined
  (func $fara (param $p i32) (result (ref $any))
    (if (i32.gt_s (local.get $p) (i32.const 9))
      (then (return (call $fara (i32.sub (local.get $p) (i32.const 1))))))
    (ref.as_non_null (call $mk (local.get $p))))
  (func $farq (param $p i32) (result (ref $Q))
    (if (i32.gt_s (local.get $p) (i32.const 1))
      (then (return (call $farq (i32.sub (local.get $p) (i32.const 1))))))
    (struct.new $Q (i32.const 1) (i32.const 2) (global.get $K0)))
  (func $fari (param $p i32) (result (ref $I))
    (if (i32.gt_s (local.get $p) (i32.const 3))
      (then (return (call $fari (i32.sub (local.get $p) (i32.const 1))))))
    (array.new $I (i32.const 5) (local.get $p)))
  (func $access (export "access") (param $p i32) (result i32)
    (local $q (ref null $Q))
    (local.set $q (call $farq (local.get $p)))
    (struct.get $Q $w (local.get $q)))
  (func $castread (param $o (ref null $any)) (result i32)
    (struct.get $Q $w (ref.cast (ref null $Q) (local.get $o))))
  (func $root (export "root") (param $p i32) (result i32)
    (call $castread (call $fara (local.get $p))))
  (func $trap (export "trap") (param $p i32) (result i32)
    (local $q (ref null $Q))
    (local.set $q (call $farq (local.get $p)))
    (ref.eq (ref.as_non_null (local.get $q)) (global.get $K1)))
  (func $typedcast (export "typedcast") (param $p i32) (result i32)
    (local $o (ref null $any))
    (local.set $o (call $fara (local.get $p)))
    (if (ref.test (ref null $Q) (local.get $o))
      (then (return (struct.get $Q $w (ref.cast (ref $Q) (local.get $o))))))
    (i32.const -1))
  (func $typedtest (export "typedtest") (param $p i32) (result i32)
    (local $o (ref null $any))
    (local.set $o (call $fara (local.get $p)))
    (if (ref.test (ref null $Q) (local.get $o))
      (then (return (ref.test (ref $Q) (local.get $o)))))
    (i32.const -1))
  (func $guarded (export "guarded") (param $i i32) (param $n i32) (result i32)
    (local $a (ref null $I)) (local $s i32)
    (local.set $a (call $fari (i32.const 3)))
    (loop $L
      (if (i32.lt_u (local.get $i) (array.len (local.get $a)))
        (then (local.set $s (i32.add (local.get $s) (array.get $I (local.get $a) (local.get $i))))))
      (br_if $L (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 1))) (i32.const 0))))
    (local.get $s))
  (func $list (param $n i32) (result (ref null $any))
    (if (i32.eqz (local.get $n)) (then (return (ref.null $any))))
    (struct.new $N (call $list (i32.sub (local.get $n) (i32.const 1))) (local.get $n)))
  ;; 1 + 2 + ... + n, and 100 for the first node
  (func $walk (export "walk") (param $n i32) (result i32)
    (local $o (ref null $any)) (local $first (ref null $any)) (local $s i32)
    (local.set $o (local.tee $first (call $list (local.get $n))))
    (block $end
      (loop $L
        (br_if $end (ref.is_null (local.get $o)))
        (local.set $s (i32.add (local.get $s) (struct.get $N $v (ref.cast (ref $N) (local.get $o)))))
        (local.set $s (i32.add (local.get $s)
          (i32.mul (i32.const 100) (ref.eq (local.get $o) (local.get $first)))))
        (local.set $o (struct.get $N $next (ref.cast (ref $N) (local.get $o))))
        (br $L)))
    (local.get $s))
)

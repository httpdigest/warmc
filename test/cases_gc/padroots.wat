;; What only a handler reads.  Each value a landing pad takes is in a stack
;; slot of the pad's since before the call that raises (isel_core.inc
;; emit_eh_stores), and not live across it: the call's own way on reads none
;; of it.  A reference among them is a root of the call's all the same
;; (note_safepoint).  Its slot was in no stack map, so the collector neither
;; kept the object during the call nor told the slot where it had gone, and
;; the handler read what had become of its memory.
;;
;; A handler is handed a value where more than one call raises to it: each
;; case has two, with other objects at the second.  The first raises in the
;; odd rounds, the second in the others.  Every callee goes through a table,
;; so that none is inlined, and churns before it throws or returns: it makes
;; and drops k arrays of an eighth of a page, twelve of which use up the page
;; an object is on.  Each export runs n rounds and traps where a handler sees
;; other values than the ones at hand.
;;
;;   one         one call, whose handler reads the value itself
;;   two         an object
;;   nested      two handlers of each call, by what is thrown, each with an
;;               object of its own
;;   many        twelve references, more than there are registers to keep
;;               them in, an i64, an f64 and an i32, which are none
;;   maybe       null at the first call
;;   carried     what the loop carries, the handler in the loop
;;   payload     the exception's own object beside a local one
;;   again       caught by reference and thrown on to an outer handler, for
;;               an object the inner one does not read
;;   elements    an array, of whose objects nobody else knows
;;   both        read behind the call as well as in the handler
;;   convert     cast ahead of the call, to a type of the handler's own
(module
  (type $C (sub (struct (field $n (mut i32)) (field $m (mut i32)))))
  (type $D (sub $C (struct (field $n (mut i32)) (field $m (mut i32)) (field $d i64))))
  (type $J (array (mut i32)))
  (type $A (array (mut (ref null $C))))
  (type $t (func (param i32) (result i32)))
  (type $mk (func (param i32) (result (ref $C))))
  (type $mka (func (param i32) (result (ref $A))))
  (tag $e)
  (tag $e2 (param i32))
  (tag $ec (param (ref $C) i32))
  (global $k (mut i32) (i32.const 0))
  (global $junk (mut (ref null $J)) (ref.null $J))
  (table $tab 8 8 funcref)
  (elem (table $tab) (i32.const 0) func $id $work $thr $thr2 $thrc $mkc $mkd $mkarr)

  (func $id (type $t) (local.get 0))
  (func $churn (local $i i32)
    (local.set $i (global.get $k))
    (loop $q
      (global.set $junk (array.new $J (i32.const 0x55555555) (i32.const 1950)))
      (br_if $q (local.tee $i (i32.sub (local.get $i) (i32.const 1))))))
  (func $work (type $t) (call $churn) (local.get 0))
  (func $thr (type $t) (call $churn) (throw $e))
  (func $thr2 (type $t) (call $churn) (throw $e2 (local.get 0)))
  (func $thrc (type $t)
    (local $c (ref $C))
    (local.set $c (struct.new $C (local.get 0) (i32.const 77)))
    (call $churn)
    (throw $ec (local.get $c) (local.get 0)))
  (func $mkc (type $mk) (struct.new $C (local.get 0) (i32.xor (local.get 0) (i32.const -1))))
  (func $mkd (type $mk)
    (struct.new $D (local.get 0) (i32.xor (local.get 0) (i32.const -1)) (i64.const 9)))
  (func $mkarr (type $mka) (local $a (ref $A)) (local $i i32)
    (local.set $a (array.new_default $A (i32.const 5)))
    (loop $l
      (array.set $A (local.get $a) (local.get $i)
        (call $mkc (i32.add (local.get 0) (local.get $i))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 5))))
    (local.get $a))
  (func $new (param $x i32) (result (ref $C))
    (call_indirect $tab (type $mk) (local.get $x) (i32.const 5)))
  ;; traps unless c holds x
  (func $is (param $c (ref null $C)) (param $x i32)
    (if (i32.or
          (i32.ne (struct.get $C $n (local.get $c)) (local.get $x))
          (i32.ne (struct.get $C $m (local.get $c)) (i32.xor (local.get $x) (i32.const -1))))
      (then (unreachable))))
  ;; n + a in the odd rounds, else n + b
  (func $pick (param $n i32) (param $a i32) (param $b i32) (result i32)
    (i32.add (local.get $n)
      (select (local.get $a) (local.get $b) (i32.and (local.get $n) (i32.const 1)))))
  (func $holds (param $c (ref null $C)) (param $n i32) (param $a i32) (param $b i32)
    (call $is (local.get $c) (call $pick (local.get $n) (local.get $a) (local.get $b))))
  ;; what to call for a throw in the odd rounds
  (func $odd (param $n i32) (result i32)
    (i32.add (i32.const 1) (i32.and (local.get $n) (i32.const 1))))
  ;; and for one of $e in two rounds of four, of $e2 in the others
  (func $tag (param $n i32) (result i32)
    (i32.add (i32.const 2) (i32.and (i32.shr_u (local.get $n) (i32.const 1)) (i32.const 1))))

  (func (export "one") (param $n i32) (param $k i32) (local $c (ref $C))
    (global.set $k (local.get $k))
    (loop $l
      (local.set $c (call $new (local.get $n)))
      (block $h
        (try_table (catch $e $h) (drop (call_indirect $tab (type $t) (i32.const 1) (i32.const 2))))
        (unreachable))
      (call $is (local.get $c) (local.get $n))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  (func (export "two") (param $n i32) (param $k i32) (local $c (ref $C))
    (global.set $k (local.get $k))
    (loop $l
      (local.set $c (call $new (local.get $n)))
      (block $h
        (try_table (catch $e $h)
          (drop (call_indirect $tab (type $t) (i32.const 1) (call $odd (local.get $n))))
          (local.set $c (call $new (i32.add (local.get $n) (i32.const 1000))))
          (drop (call_indirect $tab (type $t) (i32.const 1) (i32.const 2))))
        (unreachable))
      (call $holds (local.get $c) (local.get $n) (i32.const 0) (i32.const 1000))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  (func (export "nested") (param $n i32) (param $k i32) (local $a (ref $C)) (local $b (ref $C)) (local $x i32)
    (global.set $k (local.get $k))
    (loop $l
      (local.set $a (call $new (local.get $n)))
      (local.set $b (call $new (i32.add (local.get $n) (i32.const 500))))
      (block $done
        (block $outer (result i32)
          (try_table (catch $e2 $outer)
            (block $inner
              (try_table (catch $e $inner)
                (drop (call_indirect $tab (type $t) (local.get $n)
                  (select (call $tag (local.get $n)) (i32.const 1) (i32.and (local.get $n) (i32.const 1)))))
                (local.set $a (call $new (i32.add (local.get $n) (i32.const 1000))))
                (local.set $b (call $new (i32.add (local.get $n) (i32.const 1500))))
                (drop (call_indirect $tab (type $t) (local.get $n) (call $tag (local.get $n)))))
              (unreachable))
            (if (i32.and (local.get $n) (i32.const 2)) (then (unreachable)))
            (call $holds (local.get $a) (local.get $n) (i32.const 0) (i32.const 1000))
            (br $done))
          (unreachable))
        (local.set $x)
        (if (i32.eqz (i32.and (local.get $n) (i32.const 2))) (then (unreachable)))
        (if (i32.ne (local.get $x) (local.get $n)) (then (unreachable)))
        (call $holds (local.get $b) (local.get $n) (i32.const 500) (i32.const 1500)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  (func (export "many") (param $n i32) (param $k i32)
    (local $c0 (ref $C)) (local $c1 (ref $C)) (local $c2 (ref $C)) (local $c3 (ref $C))
    (local $c4 (ref $C)) (local $c5 (ref $C)) (local $c6 (ref $C)) (local $c7 (ref $C))
    (local $c8 (ref $C)) (local $c9 (ref $C)) (local $ca (ref $C)) (local $cb (ref $C))
    (local $i i64) (local $f f64) (local $x i32)
    (global.set $k (local.get $k))
    (loop $l
      (local.set $c0 (call $new (local.get $n)))
      (local.set $c1 (call $new (i32.add (local.get $n) (i32.const 1))))
      (local.set $c2 (call $new (i32.add (local.get $n) (i32.const 2))))
      (local.set $c3 (call $new (i32.add (local.get $n) (i32.const 3))))
      (local.set $c4 (call $new (i32.add (local.get $n) (i32.const 4))))
      (local.set $c5 (call $new (i32.add (local.get $n) (i32.const 5))))
      (local.set $c6 (call $new (i32.add (local.get $n) (i32.const 6))))
      (local.set $c7 (call $new (i32.add (local.get $n) (i32.const 7))))
      (local.set $c8 (call $new (i32.add (local.get $n) (i32.const 8))))
      (local.set $c9 (call $new (i32.add (local.get $n) (i32.const 9))))
      (local.set $ca (call $new (i32.add (local.get $n) (i32.const 10))))
      (local.set $cb (call $new (i32.add (local.get $n) (i32.const 11))))
      (local.set $x (call_indirect $tab (type $t) (local.get $n) (i32.const 0)))
      (local.set $i (i64.mul (i64.extend_i32_u (local.get $x)) (i64.const 0x100000001)))
      (local.set $f (f64.convert_i32_u (local.get $x)))
      (block $h
        (try_table (catch $e $h)
          (drop (call_indirect $tab (type $t) (i32.const 1) (call $odd (local.get $n))))
          (local.set $c0 (call $new (i32.add (local.get $n) (i32.const 1000))))
          (local.set $c1 (call $new (i32.add (local.get $n) (i32.const 1001))))
          (local.set $c2 (call $new (i32.add (local.get $n) (i32.const 1002))))
          (local.set $c3 (call $new (i32.add (local.get $n) (i32.const 1003))))
          (local.set $c4 (call $new (i32.add (local.get $n) (i32.const 1004))))
          (local.set $c5 (call $new (i32.add (local.get $n) (i32.const 1005))))
          (local.set $c6 (call $new (i32.add (local.get $n) (i32.const 1006))))
          (local.set $c7 (call $new (i32.add (local.get $n) (i32.const 1007))))
          (local.set $c8 (call $new (i32.add (local.get $n) (i32.const 1008))))
          (local.set $c9 (call $new (i32.add (local.get $n) (i32.const 1009))))
          (local.set $ca (call $new (i32.add (local.get $n) (i32.const 1010))))
          (local.set $cb (call $new (i32.add (local.get $n) (i32.const 1011))))
          (local.set $x (call_indirect $tab (type $t) (i32.add (local.get $n) (i32.const 1000)) (i32.const 0)))
          (local.set $i (i64.mul (i64.extend_i32_u (local.get $x)) (i64.const 0x100000001)))
          (local.set $f (f64.convert_i32_u (local.get $x)))
          (drop (call_indirect $tab (type $t) (i32.const 1) (i32.const 2))))
        (unreachable))
      (call $holds (local.get $c0) (local.get $n) (i32.const 0) (i32.const 1000))
      (call $holds (local.get $c1) (local.get $n) (i32.const 1) (i32.const 1001))
      (call $holds (local.get $c2) (local.get $n) (i32.const 2) (i32.const 1002))
      (call $holds (local.get $c3) (local.get $n) (i32.const 3) (i32.const 1003))
      (call $holds (local.get $c4) (local.get $n) (i32.const 4) (i32.const 1004))
      (call $holds (local.get $c5) (local.get $n) (i32.const 5) (i32.const 1005))
      (call $holds (local.get $c6) (local.get $n) (i32.const 6) (i32.const 1006))
      (call $holds (local.get $c7) (local.get $n) (i32.const 7) (i32.const 1007))
      (call $holds (local.get $c8) (local.get $n) (i32.const 8) (i32.const 1008))
      (call $holds (local.get $c9) (local.get $n) (i32.const 9) (i32.const 1009))
      (call $holds (local.get $ca) (local.get $n) (i32.const 10) (i32.const 1010))
      (call $holds (local.get $cb) (local.get $n) (i32.const 11) (i32.const 1011))
      (if (i32.ne (local.get $x) (call $pick (local.get $n) (i32.const 0) (i32.const 1000))) (then (unreachable)))
      (if (i64.ne (local.get $i) (i64.mul (i64.extend_i32_u (call $pick (local.get $n) (i32.const 0) (i32.const 1000))) (i64.const 0x100000001)))
        (then (unreachable)))
      (if (f64.ne (local.get $f) (f64.convert_i32_u (call $pick (local.get $n) (i32.const 0) (i32.const 1000)))) (then (unreachable)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  (func (export "maybe") (param $n i32) (param $k i32) (local $c (ref null $C))
    (global.set $k (local.get $k))
    (loop $l
      (local.set $c (ref.null $C))
      (block $h
        (try_table (catch $e $h)
          (drop (call_indirect $tab (type $t) (i32.const 1) (call $odd (local.get $n))))
          (local.set $c (call $new (i32.add (local.get $n) (i32.const 1000))))
          (drop (call_indirect $tab (type $t) (i32.const 1) (i32.const 2))))
        (unreachable))
      (if (i32.and (local.get $n) (i32.const 1))
        (then (if (i32.eqz (ref.is_null (local.get $c))) (then (unreachable))))
        (else (call $is (local.get $c) (i32.add (local.get $n) (i32.const 1000)))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  ;; every third round both calls return and the loop goes on with a new one
  (func (export "carried") (param $n i32) (param $k i32) (local $c (ref $C)) (local $x i32)
    (global.set $k (local.get $k))
    (local.set $x (i32.const 7777))
    (local.set $c (call $new (i32.const 7777)))
    (loop $l
      (block $done
        (block $h
          (try_table (catch $e $h)
            (drop (call_indirect $tab (type $t) (i32.const 1)
              (i32.add (i32.const 1) (i32.eq (i32.rem_u (local.get $n) (i32.const 3)) (i32.const 1)))))
            (local.set $c (call $new (local.get $n)))
            (local.set $x (local.get $n))
            (drop (call_indirect $tab (type $t) (i32.const 1)
              (i32.add (i32.const 1) (i32.eq (i32.rem_u (local.get $n) (i32.const 3)) (i32.const 2)))))
            (local.set $c (call $new (i32.add (local.get $n) (i32.const 1000))))
            (local.set $x (i32.add (local.get $n) (i32.const 1000))))
          (br $done))
        (call $is (local.get $c) (local.get $x)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (call $is (local.get $c) (local.get $x)))

  (func (export "payload") (param $n i32) (param $k i32) (local $c (ref $C)) (local $p (ref $C)) (local $x i32)
    (global.set $k (local.get $k))
    (loop $l
      (local.set $c (call $new (local.get $n)))
      (block $h (result (ref $C) i32)
        (try_table (catch $ec $h)
          (drop (call_indirect $tab (type $t) (i32.add (local.get $n) (i32.const 3))
            (select (i32.const 4) (i32.const 1) (i32.and (local.get $n) (i32.const 1)))))
          (local.set $c (call $new (i32.add (local.get $n) (i32.const 1000))))
          (drop (call_indirect $tab (type $t) (i32.add (local.get $n) (i32.const 3)) (i32.const 4))))
        (unreachable))
      (local.set $x)
      (local.set $p)
      (call $churn)
      (call $holds (local.get $c) (local.get $n) (i32.const 0) (i32.const 1000))
      (if (i32.or (i32.ne (local.get $x) (i32.add (local.get $n) (i32.const 3)))
                  (i32.or (i32.ne (struct.get $C $n (local.get $p)) (local.get $x))
                          (i32.ne (struct.get $C $m (local.get $p)) (i32.const 77))))
        (then (unreachable)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  (func (export "again") (param $n i32) (param $k i32) (local $a (ref $C)) (local $b (ref $C)) (local $r exnref)
    (global.set $k (local.get $k))
    (loop $l
      (local.set $a (call $new (local.get $n)))
      (local.set $b (call $new (i32.add (local.get $n) (i32.const 40))))
      (block $outer
        (try_table (catch $e $outer)
          (block $inner (result exnref)
            (try_table (catch_all_ref $inner)
              (drop (call_indirect $tab (type $t) (i32.const 1) (call $odd (local.get $n))))
              (local.set $a (call $new (i32.add (local.get $n) (i32.const 1000))))
              (local.set $b (call $new (i32.add (local.get $n) (i32.const 1040))))
              (drop (call_indirect $tab (type $t) (i32.const 1) (i32.const 2))))
            (unreachable))
          (local.set $r)
          (drop (call_indirect $tab (type $t) (i32.const 1) (i32.const 1)))
          (call $holds (local.get $a) (local.get $n) (i32.const 0) (i32.const 1000))
          (throw_ref (local.get $r)))
        (unreachable))
      (call $holds (local.get $b) (local.get $n) (i32.const 40) (i32.const 1040))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  (func (export "elements") (param $n i32) (param $k i32) (local $a (ref $A)) (local $i i32)
    (global.set $k (local.get $k))
    (loop $l
      (local.set $a (call_indirect $tab (type $mka) (local.get $n) (i32.const 7)))
      (block $h
        (try_table (catch $e $h)
          (drop (call_indirect $tab (type $t) (i32.const 1) (call $odd (local.get $n))))
          (local.set $a (call_indirect $tab (type $mka) (i32.add (local.get $n) (i32.const 1000)) (i32.const 7)))
          (drop (call_indirect $tab (type $t) (i32.const 1) (i32.const 2))))
        (unreachable))
      (local.set $i (i32.const 0))
      (loop $x
        (call $is (array.get $A (local.get $a) (local.get $i)) (i32.add (local.get $i) (call $pick (local.get $n) (i32.const 0) (i32.const 1000))))
        (br_if $x (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 5))))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  (func (export "both") (param $n i32) (param $k i32) (local $c (ref $C)) (local $d (ref $C))
    (global.set $k (local.get $k))
    (loop $l
      (local.set $c (call $new (local.get $n)))
      (block $done
        (block $h
          (try_table (catch $e $h)
            (drop (call_indirect $tab (type $t) (i32.const 1) (call $odd (local.get $n))))
            (local.set $d (local.get $c))
            (local.set $c (call $new (i32.add (local.get $n) (i32.const 1000))))
            (drop (call_indirect $tab (type $t) (i32.const 1)
              (i32.add (i32.const 1) (i32.eq (i32.and (local.get $n) (i32.const 3)) (i32.const 2)))))
            (call $is (local.get $d) (local.get $n))
            (call $is (local.get $c) (i32.add (local.get $n) (i32.const 1000))))
          (br $done))
        (call $holds (local.get $c) (local.get $n) (i32.const 0) (i32.const 1000)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))

  (func (export "convert") (param $n i32) (param $k i32) (local $d (ref $D))
    (global.set $k (local.get $k))
    (loop $l
      (local.set $d (ref.cast (ref $D) (call_indirect $tab (type $mk) (local.get $n) (i32.const 6))))
      (block $h
        (try_table (catch $e $h)
          (drop (call_indirect $tab (type $t) (i32.const 1) (call $odd (local.get $n))))
          (local.set $d (ref.cast (ref $D) (call_indirect $tab (type $mk) (i32.add (local.get $n) (i32.const 1000)) (i32.const 6))))
          (drop (call_indirect $tab (type $t) (i32.const 1) (i32.const 2))))
        (unreachable))
      (call $holds (local.get $d) (local.get $n) (i32.const 0) (i32.const 1000))
      (if (i64.ne (struct.get $D $d (local.get $d)) (i64.const 9)) (then (unreachable)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1))))))
)

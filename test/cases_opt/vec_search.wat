;; Searches for one element, sixteen bytes at a time (opt.c vs_match,
;; vs_match_unrolled, vs_emit).  The loop's test is at its bottom, so a bound
;; below the start ends it after a single round, and the vector loop's guard
;; has to find that out by the comparison the loop makes: a bound of -5 is
;; below a start of 0 for a signed one and four billion above it for an
;; unsigned one, and vectors looked at past the bound find what the loop
;; never reads, or run on to the memory's end.  Each function takes the
;; address of element 0, the first element to look at and the bound, and
;; answers the place it found the 7 at, the one there is, or with bit 32 the
;; place it ended at.  From test/gen_vec_search.py, which works out every
;; answer.
;;
;;   s1 s2 s4 u1 u2 u4
;;             elements of 1, 2 and 4 bytes, the test signed and unsigned
;;   *x2 *x4 *x16
;;             as many bytes looked at a round, as compilers unroll the loop
;;   sz1       from a constant 0
;;   sm1 sm1x4 the bound the test's first operand
;;   ne1 ne1x4 until the counter is the bound, all the way round if it must
;;   rows      a search in every other row of 40 bytes from p up to end: under
;;             an if in a loop that one value goes round as well, in which the
;;             search's ways out stay (vs_unmark); a number made of the places
;;             found
;;
;; stats -O2: vectorised=18
;; flags: -O2 -fexact-trap
;;
;; run: s1 2032 0 -5 => i64:4294967297
;; run: s1 2032 0 16 => i64:4294967312
;; run: s1 2016 0 32 => i64:4294967328
;; run: s1 2032 0 17 => i64:16
;; run: s1 2000 0 200 => i64:48
;; run: s1 2031 1 0 => i64:4294967298
;; run: s1 2016 0 -2147483648 => i64:4294967297
;; run: s1 65496 0 -1 => i64:4294967297
;; run: s1 2064 -32 5 => i64:4294967280
;; run: s1 2096 -64 -16 => i64:4294967248
;; run: u1 2032 0 -5 => i64:16
;; run: u1 2032 0 16 => i64:4294967312
;; run: u1 2016 0 32 => i64:4294967328
;; run: u1 2032 0 17 => i64:16
;; run: u1 2000 0 200 => i64:48
;; run: u1 2031 1 0 => i64:4294967298
;; run: s2 2032 0 -5 => i64:4294967297
;; run: s2 2032 0 8 => i64:4294967304
;; run: s2 2016 0 16 => i64:4294967312
;; run: s2 2032 0 9 => i64:8
;; run: s2 2000 0 200 => i64:24
;; run: s2 2030 1 0 => i64:4294967298
;; run: s2 2016 0 -2147483648 => i64:4294967297
;; run: s2 65496 0 -1 => i64:4294967297
;; run: s2 2064 -16 5 => i64:4294967288
;; run: s2 2096 -32 -8 => i64:4294967272
;; run: u2 2032 0 -5 => i64:8
;; run: u2 2032 0 8 => i64:4294967304
;; run: u2 2016 0 16 => i64:4294967312
;; run: u2 2032 0 9 => i64:8
;; run: u2 2000 0 200 => i64:24
;; run: u2 2030 1 0 => i64:4294967298
;; run: s4 2032 0 -5 => i64:4294967297
;; run: s4 2032 0 4 => i64:4294967300
;; run: s4 2016 0 8 => i64:4294967304
;; run: s4 2032 0 5 => i64:4
;; run: s4 2000 0 200 => i64:12
;; run: s4 2028 1 0 => i64:4294967298
;; run: s4 2016 0 -2147483648 => i64:4294967297
;; run: s4 65496 0 -1 => i64:4294967297
;; run: s4 2064 -8 5 => i64:4294967292
;; run: s4 2096 -16 -4 => i64:4294967284
;; run: u4 2032 0 -5 => i64:4
;; run: u4 2032 0 4 => i64:4294967300
;; run: u4 2016 0 8 => i64:4294967304
;; run: u4 2032 0 5 => i64:4
;; run: u4 2000 0 200 => i64:12
;; run: u4 2028 1 0 => i64:4294967298
;; run: s1x2 2032 0 -5 => i64:4294967298
;; run: s1x2 2032 0 16 => i64:4294967312
;; run: s1x2 2016 0 32 => i64:4294967328
;; run: s1x2 2032 0 17 => i64:16
;; run: s1x2 2000 0 200 => i64:48
;; run: s1x2 2030 2 1 => i64:4294967300
;; run: s1x2 2016 0 -2147483648 => i64:4294967298
;; run: s1x2 65496 0 -1 => i64:4294967298
;; run: s1x2 2064 -32 5 => i64:4294967280
;; run: s1x2 2096 -64 -16 => i64:4294967248
;; run: s1x2 -2147481584 2147483616 -2147483616 => i64:6442450914
;; run: s1x2 -2147481632 -2147483648 2147483647 => i64:2147483680
;; run: s1x2 -2147481616 -2147483648 5 => i64:2147483664
;; run: u1x2 2032 0 -5 => i64:16
;; run: u1x2 2032 0 16 => i64:4294967312
;; run: u1x2 2016 0 32 => i64:4294967328
;; run: u1x2 2032 0 17 => i64:16
;; run: u1x2 2000 0 200 => i64:48
;; run: u1x2 2030 2 1 => i64:4294967300
;; run: u1x2 -2147481584 2147483616 -2147483616 => i64:2147483632
;; run: u1x2 -2147481632 -2147483648 2147483647 => i64:6442450946
;; run: u1x2 -2147481616 -2147483648 5 => i64:6442450946
;; run: s1x4 2032 0 -5 => i64:4294967300
;; run: s1x4 2032 0 16 => i64:4294967312
;; run: s1x4 2016 0 32 => i64:4294967328
;; run: s1x4 2032 0 17 => i64:16
;; run: s1x4 2000 0 200 => i64:48
;; run: s1x4 2028 4 3 => i64:4294967304
;; run: s1x4 2016 0 -2147483648 => i64:4294967300
;; run: s1x4 65496 0 -1 => i64:4294967300
;; run: s1x4 2064 -32 5 => i64:4294967280
;; run: s1x4 2096 -64 -16 => i64:4294967248
;; run: s1x4 -2147481584 2147483616 -2147483616 => i64:6442450916
;; run: s1x4 -2147481632 -2147483648 2147483647 => i64:2147483680
;; run: s1x4 -2147481616 -2147483648 5 => i64:2147483664
;; run: u1x4 2032 0 -5 => i64:16
;; run: u1x4 2032 0 16 => i64:4294967312
;; run: u1x4 2016 0 32 => i64:4294967328
;; run: u1x4 2032 0 17 => i64:16
;; run: u1x4 2000 0 200 => i64:48
;; run: u1x4 2028 4 3 => i64:4294967304
;; run: u1x4 -2147481584 2147483616 -2147483616 => i64:2147483632
;; run: u1x4 -2147481632 -2147483648 2147483647 => i64:6442450948
;; run: u1x4 -2147481616 -2147483648 5 => i64:6442450948
;; run: s1x16 2032 0 -5 => i64:4294967312
;; run: s1x16 2032 0 16 => i64:4294967312
;; run: s1x16 2016 0 32 => i64:4294967328
;; run: s1x16 2032 0 17 => i64:16
;; run: s1x16 2000 0 200 => i64:48
;; run: s1x16 2016 16 15 => i64:4294967328
;; run: s1x16 2016 0 -2147483648 => i64:4294967312
;; run: s1x16 65496 0 -1 => i64:4294967312
;; run: s1x16 2064 -32 5 => i64:4294967280
;; run: s1x16 2096 -64 -16 => i64:4294967248
;; run: s1x16 -2147481584 2147483616 -2147483616 => i64:6442450928
;; run: s1x16 -2147481632 -2147483648 2147483647 => i64:2147483680
;; run: s1x16 -2147481616 -2147483648 5 => i64:2147483664
;; run: u1x16 2032 0 -5 => i64:16
;; run: u1x16 2032 0 16 => i64:4294967312
;; run: u1x16 2016 0 32 => i64:4294967328
;; run: u1x16 2032 0 17 => i64:16
;; run: u1x16 2000 0 200 => i64:48
;; run: u1x16 2016 16 15 => i64:4294967328
;; run: u1x16 -2147481584 2147483616 -2147483616 => i64:2147483632
;; run: u1x16 -2147481632 -2147483648 2147483647 => i64:6442450960
;; run: u1x16 -2147481616 -2147483648 5 => i64:6442450960
;; run: sz1 2032 0 -5 => i64:4294967297
;; run: sz1 2032 0 16 => i64:4294967312
;; run: sz1 2016 0 32 => i64:4294967328
;; run: sz1 2032 0 17 => i64:16
;; run: sz1 2000 0 200 => i64:48
;; run: sz1 2016 0 -2147483648 => i64:4294967297
;; run: sz1 65496 0 -1 => i64:4294967297
;; run: sm1 2032 0 -5 => i64:4294967297
;; run: sm1 2032 0 16 => i64:4294967312
;; run: sm1 2016 0 32 => i64:4294967328
;; run: sm1 2032 0 17 => i64:16
;; run: sm1 2000 0 200 => i64:48
;; run: sm1 2031 1 0 => i64:4294967298
;; run: sm1 2016 0 -2147483648 => i64:4294967297
;; run: sm1 65496 0 -1 => i64:4294967297
;; run: sm1 2064 -32 5 => i64:4294967280
;; run: sm1 2096 -64 -16 => i64:4294967248
;; run: sm1x4 2032 0 -5 => i64:4294967300
;; run: sm1x4 2032 0 16 => i64:4294967312
;; run: sm1x4 2016 0 32 => i64:4294967328
;; run: sm1x4 2032 0 17 => i64:16
;; run: sm1x4 2000 0 200 => i64:48
;; run: sm1x4 2028 4 3 => i64:4294967304
;; run: sm1x4 2016 0 -2147483648 => i64:4294967300
;; run: sm1x4 65496 0 -1 => i64:4294967300
;; run: sm1x4 2064 -32 5 => i64:4294967280
;; run: sm1x4 2096 -64 -16 => i64:4294967248
;; run: sm1x4 -2147481584 2147483616 -2147483616 => i64:6442450916
;; run: sm1x4 -2147481632 -2147483648 2147483647 => i64:2147483680
;; run: sm1x4 -2147481616 -2147483648 5 => i64:2147483664
;; run: ne1 2032 0 48 => i64:16
;; run: ne1 2024 8 24 => i64:4294967320
;; run: ne1 2024 8 40 => i64:24
;; run: ne1 1996 32 0 => i64:52
;; run: ne1x4 2032 0 48 => i64:16
;; run: ne1x4 2024 8 24 => i64:4294967320
;; run: ne1x4 2024 8 37 => i64:24
;; run: ne1x4 1996 32 0 => i64:52
;; run: rows 2048 2048 => i32:0
;; run: rows 2056 2048 => i32:40
;; run: rows 2011 2049 => i32:37
;; run: rows 2013 2049 => i32:35
;; run: rows 1951 2088 => i32:1657
;; run: rows 2008 2048 => i32:40
;; run: rows 1872 1948 => i32:40
(module
  (memory 1)
  (data (i32.const 2048) "\07")
  (func (export "s1") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (if (i32.eq (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "u1") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (if (i32.eq (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "s2") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (if (i32.eq (i32.load16_u (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1)))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "u2") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (if (i32.eq (i32.load16_u (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 1)))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "s4") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (if (i32.eq (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "u4") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (if (i32.eq (i32.load (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 2)))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "s1x2") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (local.set $q (i32.add (local.get $p) (local.get $i)))
      (if (i32.eq (i32.load8_u (local.get $q)) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 1))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 1))))))
      (local.set $i (i32.add (local.get $i) (i32.const 2)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "u1x2") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (local.set $q (i32.add (local.get $p) (local.get $i)))
      (if (i32.eq (i32.load8_u (local.get $q)) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 1))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 1))))))
      (local.set $i (i32.add (local.get $i) (i32.const 2)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "s1x4") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (local.set $q (i32.add (local.get $p) (local.get $i)))
      (if (i32.eq (i32.load8_u (local.get $q)) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 1))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 1))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 2))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 2))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 3))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "u1x4") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (local.set $q (i32.add (local.get $p) (local.get $i)))
      (if (i32.eq (i32.load8_u (local.get $q)) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 1))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 1))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 2))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 2))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 3))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "s1x16") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (local.set $q (i32.add (local.get $p) (local.get $i)))
      (if (i32.eq (i32.load8_u (local.get $q)) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 1))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 1))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 2))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 2))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 3))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 3))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 4))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 4))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 5))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 5))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 6))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 6))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 7))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 7))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 8))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 8))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 9))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 9))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 10))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 10))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 11))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 11))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 12))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 12))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 13))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 13))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 14))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 14))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 15))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 15))))))
      (local.set $i (i32.add (local.get $i) (i32.const 16)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "u1x16") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (local.set $q (i32.add (local.get $p) (local.get $i)))
      (if (i32.eq (i32.load8_u (local.get $q)) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 1))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 1))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 2))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 2))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 3))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 3))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 4))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 4))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 5))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 5))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 6))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 6))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 7))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 7))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 8))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 8))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 9))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 9))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 10))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 10))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 11))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 11))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 12))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 12))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 13))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 13))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 14))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 14))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 15))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 15))))))
      (local.set $i (i32.add (local.get $i) (i32.const 16)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "sz1") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (local.set $i (i32.const 0))
    (loop $l
      (if (i32.eq (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "sm1") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (if (i32.eq (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $n) (local.get $i))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "sm1x4") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (local.set $q (i32.add (local.get $p) (local.get $i)))
      (if (i32.eq (i32.load8_u (local.get $q)) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 1))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 1))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 2))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 2))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 3))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br_if $l (i32.gt_s (local.get $n) (local.get $i))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "ne1") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (if (i32.eq (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "ne1x4") (param $p i32) (param $i i32) (param $n i32) (result i64) (local $q i32)
    (loop $l
      (local.set $q (i32.add (local.get $p) (local.get $i)))
      (if (i32.eq (i32.load8_u (local.get $q)) (i32.const 7)) (then (return (i64.extend_i32_u (local.get $i)))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 1))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 1))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 2))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 2))))))
      (if (i32.eq (i32.load8_u (i32.add (local.get $q) (i32.const 3))) (i32.const 7)) (then (return (i64.extend_i32_u (i32.add (local.get $i) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br_if $l (i32.ne (local.get $i) (local.get $n))))
    (i64.or (i64.extend_i32_u (local.get $i)) (i64.const 0x100000000)))
  (func (export "rows") (param $p i32) (param $end i32) (result i32) (local $i i32)
    (loop $o
      (if (i32.and (local.get $p) (i32.const 8))
        (then
          (local.set $i (i32.const 0))
          (block $hit
            (loop $l
              (br_if $hit (i32.eq (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const 7)))
              (br_if $l (i32.lt_s (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 40)))))
          (i32.store (i32.const 0) (i32.add (i32.mul (i32.load (i32.const 0)) (i32.const 41)) (local.get $i)))))
      (br_if $o (i32.lt_u (local.tee $p (i32.add (local.get $p) (i32.const 40))) (local.get $end))))
    (i32.load (i32.const 0))))

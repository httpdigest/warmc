;; What a merge does ahead of a field read stands when the read finds a null:
;; the read is made at the end of a way into the merge, which would be ahead of
;; the write, only of an object that is no null there (opt.c rle_pre).  A
;; global set in g, a store in m, an array's element in e, a table's in t, a
;; memory.grow in w; the calls of $cold are counted.
;; run: g:0,0 gv calls => trap 1 1
;; run: m:0,0 mv => trap 2
;; run: e:0,0 ev => trap 3
;; run: t:0,0 tv => trap 4
;; run: w:0,0 wv => trap 2
;; run: g:0,1 gv g:1,1 calls => 5 1 10 1
;; run: m:0,1 mv m:1,1 => 5 2 10
(module
  (type $S (struct (field $x (mut i32)) (field $y (mut i32))))
  (type $A (array (mut i32)))
  (memory 1)
  (table $t 1 i31ref)
  (global $a (ref $A) (array.new_default $A (i32.const 2)))
  (global $g (mut i32) (i32.const 0))
  (global $h (mut i32) (i32.const 0))
  (global $p (mut (ref null $S)) (ref.null $S))
  (func $cold (global.set $h (i32.add (global.get $h) (i32.const 1))))
  (func $set (param $o i32)
    (global.set $p
      (if (result (ref null $S)) (local.get $o)
        (then (struct.new $S (i32.const 5) (i32.const 6))) (else (ref.null $S)))))
  (func (export "gv") (result i32) (global.get $g))
  (func (export "mv") (result i32) (i32.load (i32.const 8)))
  (func (export "ev") (result i32) (array.get $A (global.get $a) (i32.const 1)))
  (func (export "tv") (result i32)
    (if (result i32) (ref.is_null (table.get $t (i32.const 0)))
      (then (i32.const 0)) (else (i31.get_s (table.get $t (i32.const 0))))))
  (func (export "wv") (result i32) (memory.size))
  (func (export "calls") (result i32) (global.get $h))

  (func (export "g") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (global.set $g (i32.const 1))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "m") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (i32.store (i32.const 8) (i32.const 2))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "e") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (array.set $A (global.get $a) (i32.const 1) (i32.const 3))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "t") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (table.set $t (i32.const 0) (ref.i31 (i32.const 4)))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))

  (func (export "w") (param $c i32) (param $o i32) (result i32)
    (local $p (ref null $S)) (local $s i32)
    (call $set (local.get $o))
    (local.set $p (global.get $p))
    (@metadata.code.branch_hint "\01")
    (if (local.get $c)
      (then (local.set $s (struct.get $S $x (local.get $p))))
      (else (call $cold)))
    (drop (memory.grow (i32.const 1)))
    (i32.add (local.get $s) (struct.get $S $x (local.get $p))))
)

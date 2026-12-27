;; The start of a callee too big to take in whole, taken into its caller
;; (inline.c pinl_build), where it makes a class initializer's call: where the
;; start is cut the callee is called from its beginning, after the initializer
;; has run, so the call may stand in it only if what the start does ahead of
;; the call is no other after it (pinl_once_ok, opt.c opt_once_keeps).  Each
;; callee does one thing, calls the initializer through its global, returns if
;; c is 1 -- the start -- and else makes four calls and returns what it read.
;;
;;   glob     reads a global the initializer writes: no start
;;   glob2    one it leaves alone: a start
;;   high     past the 64 globals a call's effects are kept of, one the
;;   high2      initializer writes, and one it leaves alone (a start)
;;   any      the initializer calls through a table, and may write any
;;   fld      reads a field it writes
;;   fld2     another field of that object (a start)
;;   fixed    a field nothing writes, at the offset of one it writes (a start)
;;   konst    a field through a constant global the initializer reads (a start)
;;   elem     reads an array's element, and it writes one
;;   elem2      and it writes none (a start)
;;   mem      a word of memory, and it writes memory
;;   mem2       and it writes none (a start)
;;   size     the size of a memory it grows
;;   tab      a table's element
;;   tabsize    and a table's size, which no call's effects tell of
;;   write    writes a field the initializer writes after it: the callee,
;;              run again, would write it back
;;   write2   writes a field the initializer leaves alone (a start)
;;   above    the read in a block before the call's, where the start ends
;;   aside    the read in a block that calls, which the start leaves out
;;   after    reads what the initializer writes past the call, in its block
;;              and in the next (a start)
;;   two      two initializers' calls in a row (a start)
;;   between    and what both write read between them
;;   twice    the initializer read once and called again past the cut, where
;;              run again the callee reads the empty function
;;   merge    the same where it is one of two that meet there
;;   ret      the same where the caller calls what the callee returns
;; stats -O2: inl_partial=13
;;
;; run: glob 0 => i32:5
;; run: glob 1 => i32:5
;; run: glob2 0 => i32:5
;; run: glob2 1 => i32:5
;; run: high 0 => i32:5
;; run: high 1 => i32:5
;; run: high2 0 => i32:5
;; run: high2 1 => i32:5
;; run: any 0 => i32:5
;; run: any 1 => i32:5
;; run: fld 0 => i32:5
;; run: fld 1 => i32:5
;; run: fld2 0 => i32:5
;; run: fld2 1 => i32:5
;; run: fixed 0 => i32:5
;; run: fixed 1 => i32:5
;; run: konst 0 => i32:5
;; run: konst 1 => i32:5
;; run: elem 0 => i32:5
;; run: elem 1 => i32:5
;; run: elem2 0 => i32:5
;; run: elem2 1 => i32:5
;; run: mem 0 => i32:5
;; run: mem 1 => i32:5
;; run: mem2 0 => i32:5
;; run: mem2 1 => i32:5
;; run: size 0 => i32:1
;; run: size 1 => i32:1
;; run: tab 0 => i32:1
;; run: tab 1 => i32:1
;; run: tabsize 0 => i32:1
;; run: tabsize 1 => i32:1
;; run: write 0 => i32:7
;; run: write 1 => i32:7
;; run: write2 0 => i32:0
;; run: write2 1 => i32:1
;; run: above 0 => i32:5
;; run: above 1 => i32:5
;; run: above 2 => i32:9
;; run: aside 0 => i32:0
;; run: aside 1 => i32:0
;; run: aside 2 => i32:5
;; run: after 0 => i32:7
;; run: after 1 => i32:7
;; run: two 0 => i32:9
;; run: two 1 => i32:9
;; run: between 0 => i32:7
;; run: between 1 => i32:7
;; run: twice 0 => i32:19
;; run: twice 1 => i32:0
;; run: merge 0 => i32:19
;; run: merge 1 => i32:0
;; run: merge 2 => i32:12
;; run: ret 0 => i32:19
;; run: ret 1 => i32:12
(module
  (type $v (func))
  (type $P (struct (field $x (mut i32)) (field $y (mut i32)) (field $z i32)))
  (type $Q (struct (field i32) (field i32) (field (mut i32))))
  (type $A (array (mut i32)))
  (memory 1)
  (table $t 1 4 (ref null $P))
  (table $f funcref (elem $n7))
  (data (i32.const 16) "\05")
  (global $n (mut i32) (i32.const 5))
  (global $k (mut i32) (i32.const 5))
  (global $w (mut i32) (i32.const 0))
  (global $p (ref $P) (struct.new $P (i32.const 5) (i32.const 5) (i32.const 5)))
  (global $q (ref $Q) (struct.new $Q (i32.const 5) (i32.const 5) (i32.const 5)))
  (global $a (ref $A) (array.new_fixed $A 2 (i32.const 5) (i32.const 5)))
  (global $glob (mut (ref null $v)) (ref.func $glob_init))
  (global $glob2 (mut (ref null $v)) (ref.func $glob2_init))
  (global $high (mut (ref null $v)) (ref.func $high_init))
  (global $high2 (mut (ref null $v)) (ref.func $high2_init))
  (global $any (mut (ref null $v)) (ref.func $any_init))
  (global $fld (mut (ref null $v)) (ref.func $fld_init))
  (global $fld2 (mut (ref null $v)) (ref.func $fld2_init))
  (global $fixed (mut (ref null $v)) (ref.func $fixed_init))
  (global $konst (mut (ref null $v)) (ref.func $konst_init))
  (global $elem (mut (ref null $v)) (ref.func $elem_init))
  (global $elem2 (mut (ref null $v)) (ref.func $elem2_init))
  (global $mem (mut (ref null $v)) (ref.func $mem_init))
  (global $mem2 (mut (ref null $v)) (ref.func $mem2_init))
  (global $size (mut (ref null $v)) (ref.func $size_init))
  (global $tab (mut (ref null $v)) (ref.func $tab_init))
  (global $tabsize (mut (ref null $v)) (ref.func $tabsize_init))
  (global $write (mut (ref null $v)) (ref.func $write_init))
  (global $write2 (mut (ref null $v)) (ref.func $write2_init))
  (global $above (mut (ref null $v)) (ref.func $above_init))
  (global $aside (mut (ref null $v)) (ref.func $aside_init))
  (global $after (mut (ref null $v)) (ref.func $after_init))
  (global $two (mut (ref null $v)) (ref.func $two_init))
  (global $between (mut (ref null $v)) (ref.func $between_init))
  (global $twice (mut (ref null $v)) (ref.func $twice_init))
  (global $merge (mut (ref null $v)) (ref.func $merge_init))
  (global $ret (mut (ref null $v)) (ref.func $ret_init))
  (global $two_a (mut (ref null $v)) (ref.func $two_a_init))
  (global $between_a (mut (ref null $v)) (ref.func $between_a_init))
  ;; $far is the 65th
  (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0))
  (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0))
  (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0))
  (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0))
  (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0))
  (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0))
  (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0)) (global i32 (i32.const 0))
  (global i32 (i32.const 0)) (global i32 (i32.const 0))
  (global $far (mut i32) (i32.const 5))
  (elem declare func $empty $glob_init $glob2_init $high_init $high2_init $any_init
    $fld_init $fld2_init $fixed_init $konst_init $elem_init
    $elem2_init $mem_init $mem2_init $size_init $tab_init
    $tabsize_init $write_init $write2_init $above_init $aside_init
    $after_init $two_init $between_init $twice_init $merge_init
    $ret_init $two_a_init $between_a_init)

  (func $empty (type $v))
  (func $n7 (type $v) (global.set $n (i32.const 7)))
  (func $slow (param $i i32)
    (if (local.get $i) (then
      (global.set $w (i32.add (global.get $w) (local.get $i)))
      (call $slow (i32.sub (local.get $i) (i32.const 1))))))
  (func $s (call $slow (i32.const 2)))

  (func $glob_init (type $v) (global.set $glob (ref.func $empty))
    (global.set $n (i32.const 7)))
  (func $glob_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (global.get $n))
    (call_ref $v (global.get $glob))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "glob") (param $c i32) (result i32) (call $glob_get (global.get $p) (local.get $c)))

  (func $glob2_init (type $v) (global.set $glob2 (ref.func $empty))
    (global.set $n (i32.const 7)))
  (func $glob2_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (global.get $k))
    (call_ref $v (global.get $glob2))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "glob2") (param $c i32) (result i32) (call $glob2_get (global.get $p) (local.get $c)))

  (func $high_init (type $v) (global.set $high (ref.func $empty))
    (global.set $far (i32.const 7)))
  (func $high_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (global.get $far))
    (call_ref $v (global.get $high))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "high") (param $c i32) (result i32) (call $high_get (global.get $p) (local.get $c)))

  (func $high2_init (type $v) (global.set $high2 (ref.func $empty))
    (global.set $n (i32.const 7)))
  (func $high2_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (global.get $far))
    (call_ref $v (global.get $high2))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "high2") (param $c i32) (result i32) (call $high2_get (global.get $p) (local.get $c)))

  (func $any_init (type $v) (global.set $any (ref.func $empty))
    (call_indirect $f (type $v) (i32.const 0)))
  (func $any_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (global.get $n))
    (call_ref $v (global.get $any))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "any") (param $c i32) (result i32) (call $any_get (global.get $p) (local.get $c)))

  (func $fld_init (type $v) (global.set $fld (ref.func $empty))
    (struct.set $P $x (global.get $p) (i32.const 7)))
  (func $fld_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (struct.get $P $x (local.get $o)))
    (call_ref $v (global.get $fld))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "fld") (param $c i32) (result i32) (call $fld_get (global.get $p) (local.get $c)))

  (func $fld2_init (type $v) (global.set $fld2 (ref.func $empty))
    (struct.set $P $x (global.get $p) (i32.const 7)))
  (func $fld2_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (struct.get $P $y (local.get $o)))
    (call_ref $v (global.get $fld2))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "fld2") (param $c i32) (result i32) (call $fld2_get (global.get $p) (local.get $c)))

  (func $fixed_init (type $v) (global.set $fixed (ref.func $empty))
    (struct.set $Q 2 (global.get $q) (i32.const 7)))
  (func $fixed_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (struct.get $P $z (local.get $o)))
    (call_ref $v (global.get $fixed))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "fixed") (param $c i32) (result i32) (call $fixed_get (global.get $p) (local.get $c)))

  (func $konst_init (type $v) (global.set $konst (ref.func $empty))
    (struct.set $P $x (global.get $p) (i32.const 7)))
  (func $konst_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (struct.get $P $y (global.get $p)))
    (call_ref $v (global.get $konst))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "konst") (param $c i32) (result i32) (call $konst_get (global.get $p) (local.get $c)))

  (func $elem_init (type $v) (global.set $elem (ref.func $empty))
    (array.set $A (global.get $a) (i32.const 1) (i32.const 7)))
  (func $elem_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (array.get $A (global.get $a) (i32.const 1)))
    (call_ref $v (global.get $elem))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "elem") (param $c i32) (result i32) (call $elem_get (global.get $p) (local.get $c)))

  (func $elem2_init (type $v) (global.set $elem2 (ref.func $empty))
    (global.set $n (i32.const 7)))
  (func $elem2_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (array.get $A (global.get $a) (i32.const 1)))
    (call_ref $v (global.get $elem2))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "elem2") (param $c i32) (result i32) (call $elem2_get (global.get $p) (local.get $c)))

  (func $mem_init (type $v) (global.set $mem (ref.func $empty))
    (i32.store (i32.const 16) (i32.const 7)))
  (func $mem_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (i32.load (i32.const 16)))
    (call_ref $v (global.get $mem))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "mem") (param $c i32) (result i32) (call $mem_get (global.get $p) (local.get $c)))

  (func $mem2_init (type $v) (global.set $mem2 (ref.func $empty))
    (global.set $n (i32.const 7)))
  (func $mem2_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (i32.load (i32.const 16)))
    (call_ref $v (global.get $mem2))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "mem2") (param $c i32) (result i32) (call $mem2_get (global.get $p) (local.get $c)))

  (func $size_init (type $v) (global.set $size (ref.func $empty))
    (drop (memory.grow (i32.const 1))))
  (func $size_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (memory.size))
    (call_ref $v (global.get $size))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "size") (param $c i32) (result i32) (call $size_get (global.get $p) (local.get $c)))

  (func $tab_init (type $v) (global.set $tab (ref.func $empty))
    (table.set $t (i32.const 0) (global.get $p)))
  (func $tab_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (ref.is_null (table.get $t (i32.const 0))))
    (call_ref $v (global.get $tab))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "tab") (param $c i32) (result i32) (call $tab_get (global.get $p) (local.get $c)))

  (func $tabsize_init (type $v) (global.set $tabsize (ref.func $empty))
    (drop (table.grow $t (ref.null $P) (i32.const 1))))
  (func $tabsize_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (table.size $t))
    (call_ref $v (global.get $tabsize))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "tabsize") (param $c i32) (result i32) (call $tabsize_get (global.get $p) (local.get $c)))

  (func $write_init (type $v) (global.set $write (ref.func $empty))
    (struct.set $P $x (global.get $p) (i32.const 7)))
  (func $write_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (struct.set $P $x (local.get $o) (local.get $c))
    (call_ref $v (global.get $write))
    (if (local.get $c) (then (return (struct.get $P $x (local.get $o)))))
    (call $s) (call $s) (call $s) (call $s)
    (struct.get $P $x (local.get $o)))
  (func (export "write") (param $c i32) (result i32) (call $write_get (global.get $p) (local.get $c)))

  (func $write2_init (type $v) (global.set $write2 (ref.func $empty))
    (struct.set $P $x (global.get $p) (i32.const 7)))
  (func $write2_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (struct.set $P $y (local.get $o) (local.get $c))
    (call_ref $v (global.get $write2))
    (if (local.get $c) (then (return (struct.get $P $y (local.get $o)))))
    (call $s) (call $s) (call $s) (call $s)
    (struct.get $P $y (local.get $o)))
  (func (export "write2") (param $c i32) (result i32) (call $write2_get (global.get $p) (local.get $c)))

  (func $above_init (type $v) (global.set $above (ref.func $empty))
    (global.set $n (i32.const 7)))
  (func $above_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (local.set $r (global.get $n))
    (if (i32.eq (local.get $c) (i32.const 2)) (then (return (i32.const 9))))
    (call_ref $v (global.get $above))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "above") (param $c i32) (result i32) (call $above_get (global.get $p) (local.get $c)))

  (func $aside_init (type $v) (global.set $aside (ref.func $empty))
    (global.set $n (i32.const 7)))
  (func $aside_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (if (i32.eq (local.get $c) (i32.const 2)) (then (call $s) (local.set $r (global.get $n))))
    (call_ref $v (global.get $aside))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "aside") (param $c i32) (result i32) (call $aside_get (global.get $p) (local.get $c)))

  (func $after_init (type $v) (global.set $after (ref.func $empty))
    (global.set $n (i32.const 7)))
  (func $after_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (call_ref $v (global.get $after)) (local.set $r (global.get $n))
    (if (local.get $c) (then (return (global.get $n))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "after") (param $c i32) (result i32) (call $after_get (global.get $p) (local.get $c)))

  (func $two_a_init (type $v) (global.set $two_a (ref.func $empty)) (global.set $n (i32.const 7)))
  (func $two_init (type $v) (global.set $two (ref.func $empty))
    (global.set $k (i32.const 9)))
  (func $two_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (call_ref $v (global.get $two_a))
    (call_ref $v (global.get $two)) (local.set $r (global.get $k))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "two") (param $c i32) (result i32) (call $two_get (global.get $p) (local.get $c)))

  (func $between_a_init (type $v) (global.set $between_a (ref.func $empty)) (global.set $n (i32.const 7)))
  (func $between_init (type $v) (global.set $between (ref.func $empty))
    (global.set $n (i32.const 9)))
  (func $between_get (param $o (ref $P)) (param $c i32) (result i32) (local $r i32)
    (call_ref $v (global.get $between_a))
    (local.set $r (global.get $n))
    (call_ref $v (global.get $between))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $r))
  (func (export "between") (param $c i32) (result i32) (call $between_get (global.get $p) (local.get $c)))

  (func $twice_init (type $v) (global.set $twice (ref.func $empty))
    (global.set $n (i32.add (global.get $n) (i32.const 7))))
  (func $twice_get (param $o (ref $P)) (param $c i32) (result i32)
    (local $r i32) (local $f (ref null $v))
    (local.set $f (global.get $twice))
    (call_ref $v (local.get $f))
    (if (local.get $c) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (call_ref $v (local.get $f)) (global.get $n))
  (func (export "twice") (param $c i32) (result i32) (call $twice_get (global.get $p) (local.get $c)))

  (func $merge_init (type $v) (global.set $merge (ref.func $empty))
    (global.set $n (i32.add (global.get $n) (i32.const 7))))
  (func $merge_get (param $o (ref $P)) (param $c i32) (result i32)
    (local $r i32) (local $f (ref null $v))
    (local.set $f (global.get $merge))
    (call_ref $v (local.get $f))
    (if (i32.eq (local.get $c) (i32.const 1)) (then (return (local.get $r))))
    (call $s) (call $s) (call $s) (call $s)
    (if (local.get $c) (then (local.set $f (ref.func $empty))))
    (call_ref $v (local.get $f)) (global.get $n))
  (func (export "merge") (param $c i32) (result i32) (call $merge_get (global.get $p) (local.get $c)))

  (func $ret_init (type $v) (global.set $ret (ref.func $empty))
    (global.set $n (i32.add (global.get $n) (i32.const 7))))
  (func $ret_get (param $o (ref $P)) (param $c i32) (result (ref null $v))
    (local $r i32) (local $f (ref null $v))
    (local.set $f (global.get $ret))
    (call_ref $v (local.get $f))
    (if (local.get $c) (then (return (ref.null $v))))
    (call $s) (call $s) (call $s) (call $s)
    (local.get $f))
  (func (export "ret") (param $c i32) (result i32) (local $f (ref null $v))
    (local.set $f (call $ret_get (global.get $p) (local.get $c)))
    (if (i32.eqz (ref.is_null (local.get $f))) (then (call_ref $v (local.get $f))))
    (global.get $n)))

;; What a collection waits for and which thread runs it (rt/rt.c gc_pace,
;; gc_look, gc_collect_here): run_gc.sh reads the runtime's statistics.
;;
;; garbage makes n objects, the last 64 of them alive in a ring.  There is
;; little to mark: a cycle is over on the program's thread sooner than
;; another thread could be woken, and the heap stays small.
;;
;; build makes a list of n nodes and nothing that dies: each early look at
;; the heap finds more alive than it may mark, and is given up.
;;
;; grow makes m objects of garbage and then a list of n nodes: the cycle
;; after the last cheap one starts on the program's thread, comes upon the
;; list and is left to the collector's.
;;
;; both makes the list first and keeps it while it makes the garbage; wide
;; keeps an array of n references instead, one of them no null: more than a
;; cycle may read on the program's thread, in one object.  table keeps a
;; table of n in the array's place, before any object; table_full one with an
;; object in every slot, which takes many times as long to look through.
;;
;; later adds up m numbers before it makes the list.
;;
;; read makes m objects of garbage and for each reads the object that an
;; array of n references names in every place: next to nothing to mark, and
;; n loads that find a stale reference after every cycle.  The object is a
;; small one that every cycle moves, whose loads call the runtime; in
;; read_big a large one that none does, beside a small one, whose loads heal
;; the reference inline.  read_first reads for an eighth of m only, drops the
;; array and makes m objects of garbage: no load heals a reference any more.
;;
;; trees makes k complete trees of 2^d - 1 objects, one after the other, and
;; then m objects of garbage.  With each go two objects more: 32 bytes over a
;; power of two in all, so that where 2^d objects have been made for the k-th
;; time the k-th tree is all but whole, and a few KB later garbage.
;;
;; hide keeps two arrays of n objects each, makes m objects of garbage,
;; swaps what the arrays hold and makes ten times the garbage, for which the
;; cycle has to end and the pages it freed are used again.  Where the first
;; cycle comes with the last of the garbage before the swap, has read one
;; array on the program's thread and is left to the collector's (run_gc.sh
;; has that sleep first), the other's references are then only where the
;; cycle does not look again: it knows of them by the loads' barrier alone,
;; which does nothing for a reference that wears the mark's colour already.
;; They were made between the looks before the cycle and not touched since,
;; each array's on pages of their own, which are free where the cycle knows
;; of none.
;;
;; turns makes the two so many times over, dropping the list each time: cycles
;; start now on the one thread and now on the other.
;;
;; Each looks at every value it kept, and ends in unreachable where one is
;; not what it was.
(module
  (type $n (struct (field $v (mut i32)) (field $next (mut (ref null $n)))))
  (type $ring (array (mut (ref null $n))))
  (global $kept (mut (ref null $ring)) (ref.null $ring))
  (type $t (struct (field $l (ref null $t)) (field $r (ref null $t))))
  (global $root (mut (ref null $t)) (ref.null $t))
  (type $big (array (mut i32)))
  (type $bigs (array (mut (ref null $big))))
  (global $bigs (mut (ref null $bigs)) (ref.null $bigs))
  (global $list (mut (ref null $n)) (ref.null $n))
  (global $a (mut (ref null $ring)) (ref.null $ring))
  (global $b (mut (ref null $ring)) (ref.null $ring))

  (func $garbage (export "garbage") (param $n i32)
    (local $i i32) (local $r (ref $ring))
    (local.set $r (array.new_default $ring (i32.const 64)))
    (global.set $kept (local.get $r))
    (loop $make
      (array.set $ring (local.get $r) (i32.and (local.get $i) (i32.const 63))
        (struct.new $n (local.get $i) (ref.null $n)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $make (i32.lt_u (local.get $i) (local.get $n))))
    (local.set $i (select (i32.sub (local.get $n) (i32.const 64)) (i32.const 0)
                          (i32.gt_u (local.get $n) (i32.const 64))))
    (loop $look
      (if (i32.ne (local.get $i)
            (struct.get $n $v (array.get $ring (local.get $r)
              (i32.and (local.get $i) (i32.const 63)))))
        (then (unreachable)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $look (i32.lt_u (local.get $i) (local.get $n)))))

  (func $build (export "build") (param $n i32)
    (local $i i32) (local $p (ref null $n))
    (loop $make
      (local.set $p (struct.new $n (local.get $i) (local.get $p)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $make (i32.lt_u (local.get $i) (local.get $n))))
    (global.set $list (local.get $p))
    (loop $look
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (if (i32.ne (struct.get $n $v (local.get $p)) (local.get $i))
        (then (unreachable)))
      (local.set $p (struct.get $n $next (local.get $p)))
      (br_if $look (local.get $i)))
    (if (i32.eqz (ref.is_null (local.get $p))) (then (unreachable))))

  (func $grow (export "grow") (param $m i32) (param $n i32)
    (call $garbage (local.get $m))
    (call $build (local.get $n)))

  (func (export "both") (param $n i32) (param $m i32)
    (call $build (local.get $n))
    (call $garbage (local.get $m)))

  (func (export "wide") (param $n i32) (param $m i32)
    (local $a (ref $ring))
    (local.set $a (array.new_default $ring (local.get $n)))
    (array.set $ring (local.get $a) (i32.const 7)
      (struct.new $n (local.get $m) (ref.null $n)))
    (call $garbage (local.get $m))
    (if (i32.ne (local.get $m)
          (struct.get $n $v (array.get $ring (local.get $a) (i32.const 7))))
      (then (unreachable))))

  (table $tab 0 (ref null $n))
  (func $tabled (param $all (ref null $n)) (param $n i32) (param $m i32)
    (if (i32.eq (i32.const -1) (table.grow $tab (local.get $all) (local.get $n)))
      (then (unreachable)))
    (table.set $tab (i32.const 7) (struct.new $n (local.get $m) (ref.null $n)))
    (call $garbage (local.get $m))
    (if (i32.ne (local.get $m)
          (struct.get $n $v (table.get $tab (i32.const 7))))
      (then (unreachable))))

  (func (export "table") (param $n i32) (param $m i32)
    (call $tabled (ref.null $n) (local.get $n) (local.get $m)))

  (func (export "table_full") (param $n i32) (param $m i32)
    (call $tabled (struct.new $n (i32.const 1) (ref.null $n))
                  (local.get $n) (local.get $m)))

  (func (export "later") (param $m i32) (param $n i32)
    (local $x i32)
    (loop $l
      (local.set $x (i32.add (i32.mul (local.get $x) (i32.const 1664525)) (local.get $m)))
      (local.set $m (i32.sub (local.get $m) (i32.const 1)))
      (br_if $l (local.get $m)))
    (if (i32.eq (local.get $x) (i32.const 1)) (then (unreachable)))
    (call $build (local.get $n)))

  (func (export "hide") (param $n i32) (param $m i32)
    (local $i i32) (local $x (ref null $n))
    (global.set $a (array.new_default $ring (local.get $n)))
    (global.set $b (array.new_default $ring (local.get $n)))
    (loop $make
      (array.set $ring (global.get $a) (local.get $i)
        (struct.new $n (local.get $i) (ref.null $n)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $make (i32.lt_u (local.get $i) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $more
      (array.set $ring (global.get $b) (local.get $i)
        (struct.new $n (i32.sub (i32.const -1) (local.get $i)) (ref.null $n)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $more (i32.lt_u (local.get $i) (local.get $n))))
    (call $garbage (local.get $m))
    (local.set $i (i32.const 0))
    (loop $swap
      (local.set $x (array.get $ring (global.get $a) (local.get $i)))
      (array.set $ring (global.get $a) (local.get $i)
        (array.get $ring (global.get $b) (local.get $i)))
      (array.set $ring (global.get $b) (local.get $i) (local.get $x))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $swap (i32.lt_u (local.get $i) (local.get $n))))
    (call $garbage (i32.mul (local.get $m) (i32.const 10)))
    (local.set $i (i32.const 0))
    (loop $look
      (if (i32.ne (local.get $i)
            (struct.get $n $v (array.get $ring (global.get $b) (local.get $i))))
        (then (unreachable)))
      (if (i32.ne (i32.sub (i32.const -1) (local.get $i))
            (struct.get $n $v (array.get $ring (global.get $a) (local.get $i))))
        (then (unreachable)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $look (i32.lt_u (local.get $i) (local.get $n)))))

  (func $read (export "read") (param $n i32) (param $m i32)
    (local $i i32) (local $j i32) (local $sum i32)
    (global.set $a (array.new $ring (struct.new $n (i32.const 3) (ref.null $n)) (local.get $n)))
    (loop $l
      (global.set $list (struct.new $n (local.get $i) (ref.null $n)))
      (local.set $sum (i32.add (local.get $sum)
        (struct.get $n $v (array.get $ring (global.get $a) (local.get $j)))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (if (i32.eq (local.get $j) (local.get $n)) (then (local.set $j (i32.const 0))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $m))))
    (if (i32.ne (local.get $sum) (i32.mul (local.get $m) (i32.const 3)))
      (then (unreachable))))

  (func (export "read_first") (param $n i32) (param $m i32)
    (call $read (local.get $n) (i32.div_u (local.get $m) (i32.const 8)))
    (global.set $a (ref.null $ring))
    (call $garbage (local.get $m)))

  (func (export "read_big") (param $n i32) (param $m i32)
    (local $i i32) (local $j i32) (local $sum i32)
    (global.set $a (array.new $ring (struct.new $n (i32.const 3) (ref.null $n)) (i32.const 1)))
    (global.set $bigs (array.new $bigs (array.new $big (i32.const 3) (i32.const 100000)) (local.get $n)))
    (loop $l
      (global.set $list (struct.new $n (local.get $i) (ref.null $n)))
      (local.set $sum (i32.add (local.get $sum)
        (array.get $big (array.get $bigs (global.get $bigs) (local.get $j)) (local.get $j))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (if (i32.eq (local.get $j) (local.get $n)) (then (local.set $j (i32.const 0))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $m))))
    (if (i32.ne (local.get $sum) (i32.mul (local.get $m) (i32.const 3)))
      (then (unreachable))))

  (func $tree (param $d i32) (result (ref null $t))
    (if (result (ref null $t)) (local.get $d)
      (then (struct.new $t
        (call $tree (i32.sub (local.get $d) (i32.const 1)))
        (call $tree (i32.sub (local.get $d) (i32.const 1)))))
      (else (ref.null $t))))

  (func $count (param $t (ref null $t)) (result i32)
    (if (result i32) (ref.is_null (local.get $t))
      (then (i32.const 0))
      (else (i32.add (i32.const 1) (i32.add
        (call $count (struct.get $t $l (local.get $t)))
        (call $count (struct.get $t $r (local.get $t))))))))

  (func (export "trees") (param $d i32) (param $k i32) (param $m i32)
    (loop $l
      (global.set $list
        (struct.new $n (local.get $k) (struct.new $n (local.get $k) (ref.null $n))))
      (global.set $root (call $tree (local.get $d)))
      (if (i32.ne (call $count (global.get $root))
            (i32.sub (i32.shl (i32.const 1) (local.get $d)) (i32.const 1)))
        (then (unreachable)))
      (global.set $root (ref.null $t))
      (local.set $k (i32.sub (local.get $k) (i32.const 1)))
      (br_if $l (local.get $k)))
    (call $garbage (local.get $m)))

  (func (export "turns") (param $m i32) (param $n i32) (param $times i32)
    (loop $l
      (call $grow (local.get $m) (local.get $n))
      (global.set $list (ref.null $n))
      (local.set $times (i32.sub (local.get $times) (i32.const 1)))
      (br_if $l (local.get $times))))
)

;; What a call through a function reference can do (opt.c ref_effects): what
;; the functions can that the module itself refers to, where no reference
;; crosses its boundary, and anything where one does.  Each module here lets
;; references cross one way, by which a function of the next module's comes
;; to be called: $two gives what $g is ahead of the call, times 1000, and
;; what it is after, and the function called adds 10 to it.

;; an export's argument
(module $param
  (type $f (func))
  (global $g (export "g") (mut i32) (i32.const 1))
  (func (export "two") (param $r (ref $f)) (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (local.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(register "param" $param)
(module
  (type $f (func))
  (import "param" "g" (global $g (mut i32)))
  (import "param" "two" (func $two (param (ref $f)) (result i32)))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "run") (result i32) (call $two (ref.func $add))))
(assert_return (invoke "run") (i32.const 1011))

;; what an import returns
(module $adder
  (type $f (func))
  (global $g (export "g") (mut i32) (i32.const 1))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "add") (result (ref $f)) (ref.func $add)))
(register "adder" $adder)
(module
  (type $f (func))
  (import "adder" "g" (global $g (mut i32)))
  (import "adder" "add" (func $add (result (ref $f))))
  (func $two (param $r (ref $f)) (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (local.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g)))
  (func (export "run") (result i32) (call $two (call $add))))
(assert_return (invoke "run") (i32.const 1011))

;; an imported global
(module $global
  (type $f (func))
  (global $g (export "g") (mut i32) (i32.const 1))
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (global $r (export "r") (ref $f) (ref.func $add)))
(register "global" $global)
(module
  (type $f (func))
  (import "global" "g" (global $g (mut i32)))
  (import "global" "r" (global $r (ref $f)))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (global.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(assert_return (invoke "run") (i32.const 1011))

;; an imported table's element
(module $elem
  (type $f (func))
  (global $g (export "g") (mut i32) (i32.const 1))
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (table (export "t") (ref null $f) (elem (ref.func $add))))
(register "elem" $elem)
(module
  (type $f (func))
  (import "elem" "g" (global $g (mut i32)))
  (import "elem" "t" (table $t 1 (ref null $f)))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (table.get $t (i32.const 0)))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(assert_return (invoke "run") (i32.const 1011))

;; the payload of an imported tag
(module $thrower
  (type $f (func))
  (global $g (export "g") (mut i32) (i32.const 1))
  (tag $e (export "e") (param (ref $f)))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "throw") (throw $e (ref.func $add))))
(register "thrower" $thrower)
(module
  (type $f (func))
  (import "thrower" "g" (global $g (mut i32)))
  (import "thrower" "e" (tag $e (param (ref $f))))
  (import "thrower" "throw" (func $throw))
  (func $two (param $r (ref $f)) (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (local.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g)))
  (func (export "run") (result i32)
    (block $h (result (ref $f))
      (try_table (catch $e $h) (call $throw))
      (return (i32.const 0)))
    (call $two)))
(assert_return (invoke "run") (i32.const 1011))

;; what an import writes in an object it is given
(module $filler
  (type $f (func)) (type $s (struct (field (mut (ref null $f)))))
  (global $g (export "g") (mut i32) (i32.const 1))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "fill") (param (ref $s)) (struct.set $s 0 (local.get 0) (ref.func $add))))
(register "filler" $filler)
(module
  (type $f (func)) (type $s (struct (field (mut (ref null $f)))))
  (import "filler" "g" (global $g (mut i32)))
  (import "filler" "fill" (func $fill (param (ref $s))))
  (global $o (ref $s) (struct.new $s (ref.null $f)))
  (func (export "run") (result i32) (local $x i32)
    (call $fill (global.get $o))
    (local.set $x (global.get $g)) (call_ref $f (struct.get $s 0 (global.get $o)))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(assert_return (invoke "run") (i32.const 1011))

;; an extern one, which is an object that holds the function
(module $extern
  (type $f (func)) (type $s (struct (field (ref $f))))
  (global $g (export "g") (mut i32) (i32.const 1))
  (func $two (param $r (ref $f)) (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (local.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g)))
  (func (export "f") (param externref) (result i32)
    (call $two (struct.get $s 0 (ref.cast (ref $s) (any.convert_extern (local.get 0)))))))
(register "extern" $extern)
(module
  (type $f (func)) (type $s (struct (field (ref $f))))
  (import "extern" "g" (global $g (mut i32)))
  (import "extern" "f" (func $f (param externref) (result i32)))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "run") (result i32)
    (call $f (extern.convert_any (struct.new $s (ref.func $add))))))
(assert_return (invoke "run") (i32.const 1011))

;; an exported table's element
(module $table
  (type $f (func))
  (global $g (export "g") (mut i32) (i32.const 1))
  (table $t (export "t") 1 (ref null $f))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (table.get $t (i32.const 0)))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(register "table" $table)
(module
  (type $f (func))
  (import "table" "g" (global $g (mut i32)))
  (import "table" "t" (table $t 1 (ref null $f)))
  (elem (table $t) (i32.const 0) (ref null $f) (ref.func $add))
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10)))))
(assert_return (invoke $table "run") (i32.const 1011))

;; an exported global that can be set
(module $set
  (type $f (func))
  (global $g (export "g") (mut i32) (i32.const 1))
  (global $r (export "r") (mut (ref null $f)) (ref.null $f))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (global.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(register "set" $set)
(module
  (type $f (func))
  (import "set" "g" (global $g (mut i32)))
  (import "set" "r" (global $r (mut (ref null $f))))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "put") (global.set $r (ref.func $add))))
(invoke "put")
(assert_return (invoke $set "run") (i32.const 1011))

;; one that cannot, of an object whose field can
(module $object
  (type $f (func)) (type $s (struct (field (mut (ref null $f)))))
  (global $g (export "g") (mut i32) (i32.const 1))
  (global $o (export "o") (ref $s) (struct.new $s (ref.null $f)))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (struct.get $s 0 (global.get $o)))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(register "object" $object)
(module
  (type $f (func)) (type $s (struct (field (mut (ref null $f)))))
  (import "object" "g" (global $g (mut i32)))
  (import "object" "o" (global $o (ref $s)))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "put") (struct.set $s 0 (global.get $o) (ref.func $add))))
(invoke "put")
(assert_return (invoke $object "run") (i32.const 1011))

;; or of an array
(module $array
  (type $f (func)) (type $a (array (mut (ref null $f))))
  (global $g (export "g") (mut i32) (i32.const 1))
  (global $o (export "o") (ref $a) (array.new_default $a (i32.const 1)))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (array.get $a (global.get $o) (i32.const 0)))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(register "array" $array)
(module
  (type $f (func)) (type $a (array (mut (ref null $f))))
  (import "array" "g" (global $g (mut i32)))
  (import "array" "o" (global $o (ref $a)))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "put") (array.set $a (global.get $o) (i32.const 0) (ref.func $add))))
(invoke "put")
(assert_return (invoke $array "run") (i32.const 1011))

;; an object that an export gives out
(module $result
  (type $f (func)) (type $s (struct (field (mut (ref null $f)))))
  (global $g (export "g") (mut i32) (i32.const 1))
  (global $o (ref $s) (struct.new $s (ref.null $f)))
  (func (export "o") (result (ref $s)) (global.get $o))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (struct.get $s 0 (global.get $o)))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(register "result" $result)
(module
  (type $f (func)) (type $s (struct (field (mut (ref null $f)))))
  (import "result" "g" (global $g (mut i32)))
  (import "result" "o" (func $o (result (ref $s))))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "put") (struct.set $s 0 (call $o) (ref.func $add))))
(invoke "put")
(assert_return (invoke $result "run") (i32.const 1011))

;; a function that one gives out, which keeps what it is called with
(module $handed
  (type $f (func)) (type $h (func (param (ref $f))))
  (global $g (export "g") (mut i32) (i32.const 1))
  (global $r (mut (ref null $f)) (ref.null $f))
  (elem declare func $keep)
  (func $keep (type $h) (param $r (ref $f)) (global.set $r (local.get $r)))
  (func (export "keep") (result (ref $h)) (ref.func $keep))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (global.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(register "handed" $handed)
(module
  (type $f (func)) (type $h (func (param (ref $f))))
  (import "handed" "g" (global $g (mut i32)))
  (import "handed" "keep" (func $keep (result (ref $h))))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "put") (call_ref $h (ref.func $add) (call $keep))))
(invoke "put")
(assert_return (invoke $handed "run") (i32.const 1011))

;; and a continuation, which keeps what it is resumed with
(module $cont
  (type $f (func)) (type $h (func (param (ref $f)))) (type $c (cont $h))
  (global $g (export "g") (mut i32) (i32.const 1))
  (global $r (mut (ref null $f)) (ref.null $f))
  (elem declare func $keep)
  (func $keep (type $h) (param $r (ref $f)) (global.set $r (local.get $r)))
  (func (export "keep") (result (ref $c)) (cont.new $c (ref.func $keep)))
  (func (export "run") (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (global.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g))))
(register "cont" $cont)
(module
  (type $f (func)) (type $h (func (param (ref $f)))) (type $c (cont $h))
  (import "cont" "g" (global $g (mut i32)))
  (import "cont" "keep" (func $keep (result (ref $c))))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "put") (resume $c (ref.func $add) (call $keep))))
(invoke "put")
(assert_return (invoke $cont "run") (i32.const 1011))

;; what a handler of an exported tag resumes with
(module $answer
  (type $f (func))
  (global $g (export "g") (mut i32) (i32.const 1))
  (tag $ask (export "ask") (result (ref $f)))
  (func $two (param $r (ref $f)) (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (local.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g)))
  (func (export "two") (result i32) (call $two (suspend $ask))))
(register "answer" $answer)
(module
  (type $f (func)) (type $i (func (result i32))) (type $c (cont $i))
  (type $h (func (param (ref $f)) (result i32))) (type $d (cont $h))
  (import "answer" "g" (global $g (mut i32)))
  (import "answer" "ask" (tag $ask (result (ref $f))))
  (import "answer" "two" (func $two (result i32)))
  (elem declare func $add $two)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func (export "run") (result i32) (local $k (ref null $d))
    (local.set $k
      (block $asked (result (ref $d))
        (return (resume $c (on $ask $asked) (cont.new $c (ref.func $two))))))
    (resume $d (ref.func $add) (local.get $k))))
(assert_return (invoke "run") (i32.const 1011))

;; the payload of one, thrown by a function of the third module's that the
;; first calls
(module $caller
  (type $f (func))
  (table $t (export "t") 1 (ref null $f))
  (func (export "call") (call_ref $f (table.get $t (i32.const 0)))))
(register "caller" $caller)
(module $tag
  (type $f (func))
  (import "caller" "call" (func $call))
  (global $g (export "g") (mut i32) (i32.const 1))
  (tag $e (export "e") (param (ref $f)))
  (func $two (param $r (ref $f)) (result i32) (local $x i32)
    (local.set $x (global.get $g)) (call_ref $f (local.get $r))
    (i32.add (i32.mul (local.get $x) (i32.const 1000)) (global.get $g)))
  (func (export "run") (result i32)
    (block $h (result (ref $f))
      (try_table (catch $e $h) (call $call))
      (return (i32.const 0)))
    (call $two)))
(register "tag" $tag)
(module
  (type $f (func))
  (import "tag" "g" (global $g (mut i32)))
  (import "tag" "e" (tag $e (param (ref $f))))
  (import "caller" "t" (table $t 1 (ref null $f)))
  (elem (table $t) (i32.const 0) (ref null $f) (ref.func $throw))
  (elem declare func $add)
  (func $add (type $f) (global.set $g (i32.add (global.get $g) (i32.const 10))))
  (func $throw (type $f) (throw $e (ref.func $add))))
(assert_return (invoke $tag "run") (i32.const 1011))

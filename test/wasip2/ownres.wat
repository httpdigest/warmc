;; A handle of one kind of resource, where a call takes one of another.
;;
;; A handle is a number, and core code can pass any number where a handle
;; goes; what a call is given is looked at -- the entry must hold a resource
;; of the kind the call takes -- and the call traps on any other.  That
;; holds between the host's kinds and the ones a component defines itself,
;; in both directions: the representation of a component's own resource is
;; a number the component chose, which the host must never take for one of
;; its own (it would read through it), and the representation of a host's
;; is the host's alone to see.
;;
;; The component defines two resources, $a and $b, makes one of each and has
;; the host make a pollable; each is used as what it is.  Then, by the
;; second argument's first letter:
;;   none       nothing more
;;   host-call  pollable.ready of the handle of $b
;;   host-drop  the pollable's drop, of the handle of $b
;;   rep        $b's representation asked of the pollable's handle
;;   drop       $b's drop, of the pollable's handle
;;   another    $b's representation asked of the handle of $a
;; Each of the five traps, on this host and on wasmtime.  (What the argument
;; is read by is its first letter, or its sixth where that is a `host-`
;; one's.)
(component
  (type $ty-env
    (instance
      (type (list string))
      (type (func (result 0)))
      (export "get-arguments" (func (type 1)))))
  (import "wasi:cli/environment@0.2.0" (instance $env (type $ty-env)))
  (type $ty-poll
    (instance
      (export "pollable" (type (sub resource)))
      (type (borrow 0))
      (type (func (param "self" 1) (result bool)))
      (export "[method]pollable.ready" (func (type 2)))))
  (import "wasi:io/poll@0.2.0" (instance $poll (type $ty-poll)))
  (alias export $poll "pollable" (type $pollable))
  (type $ty-clock
    (instance
      (alias outer 1 $pollable (type))
      (type (own 0))
      (type (func (param "when" u64) (result 1)))
      (export "subscribe-duration" (func (type 2)))))
  (import "wasi:clocks/monotonic-clock@0.2.0" (instance $clock (type $ty-clock)))

  (type $a (resource (rep i32)))
  (type $b (resource (rep i32)))
  (core func $new-a (canon resource.new $a))
  (core func $new-b (canon resource.new $b))
  (core func $rep-a (canon resource.rep $a))
  (core func $rep-b (canon resource.rep $b))
  (core func $drop-a (canon resource.drop $a))
  (core func $drop-b (canon resource.drop $b))
  (core func $drop-pollable (canon resource.drop $pollable))

  (core module $mem
    (memory (export "memory") 1 1)
    (global $top (mut i32) (i32.const 4096))
    (func (export "cabi_realloc") (param $old i32) (param $old-size i32) (param $align i32)
                                  (param $size i32) (result i32)
      (local $at i32)
      (local.set $at
        (i32.and (i32.add (global.get $top) (i32.sub (local.get $align) (i32.const 1)))
                 (i32.sub (i32.const 0) (local.get $align))))
      (if (i32.gt_u (i32.add (local.get $at) (local.get $size)) (i32.const 32768))
        (then unreachable))
      (memory.copy (local.get $at) (local.get $old) (local.get $old-size))
      (global.set $top (i32.add (local.get $at) (local.get $size)))
      (local.get $at)))
  (core instance $mem-i (instantiate $mem))
  (alias core export $mem-i "memory" (core memory $memory))
  (alias core export $mem-i "cabi_realloc" (core func $realloc))

  (alias export $env "get-arguments" (func $get-arguments))
  (core func $get-arguments-l
    (canon lower (func $get-arguments) (memory $memory) (realloc $realloc) string-encoding=utf8))
  (alias export $poll "[method]pollable.ready" (func $ready))
  (core func $ready-l (canon lower (func $ready)))
  (alias export $clock "subscribe-duration" (func $subscribe))
  (core func $subscribe-l (canon lower (func $subscribe)))

  (core module $main
    (import "mem" "memory" (memory 1 1))
    (import "host" "get-arguments" (func $args (param i32)))
    (import "host" "new-a" (func $new-a (param i32) (result i32)))
    (import "host" "new-b" (func $new-b (param i32) (result i32)))
    (import "host" "rep-a" (func $rep-a (param i32) (result i32)))
    (import "host" "rep-b" (func $rep-b (param i32) (result i32)))
    (import "host" "drop-a" (func $drop-a (param i32)))
    (import "host" "drop-b" (func $drop-b (param i32)))
    (import "host" "subscribe" (func $subscribe (param i64) (result i32)))
    (import "host" "ready" (func $ready (param i32) (result i32)))
    (import "host" "drop-pollable" (func $drop-pollable (param i32)))
    (func (export "run") (result i32)
      (local $case i32) (local $a i32) (local $b i32) (local $p i32)
      ;; the arguments, a list of strings at 16; the second's first byte
      (call $args (i32.const 16))
      (if (i32.lt_u (i32.load (i32.const 20)) (i32.const 2)) (then (return (i32.const 1))))
      (local.set $case
        (i32.load8_u (i32.load (i32.add (i32.load (i32.const 16)) (i32.const 8)))))
      (if (i32.eq (local.get $case) (i32.const 104))   ;; h of host-: c or d
        (then (local.set $case
          (i32.add (i32.const 256)
            (i32.load8_u offset=5
              (i32.load (i32.add (i32.load (i32.const 16)) (i32.const 8))))))))
      ;; each as what it is.  $b's representation is where the host would
      ;; read, were the handle taken for one of its own
      (local.set $a (call $new-a (i32.const 7)))
      (local.set $b (call $new-b (i32.const 0x41414141)))
      (local.set $p (call $subscribe (i64.const 0)))
      (if (i32.ne (call $rep-a (local.get $a)) (i32.const 7)) (then (return (i32.const 1))))
      (if (i32.ne (call $rep-b (local.get $b)) (i32.const 0x41414141))
        (then (return (i32.const 1))))
      (drop (call $ready (local.get $p)))
      ;; and as what it is not
      (if (i32.eq (local.get $case) (i32.const 355))   ;; host-call
        (then (drop (call $ready (local.get $b)))))
      (if (i32.eq (local.get $case) (i32.const 356))   ;; host-drop
        (then (call $drop-pollable (local.get $b))))
      (if (i32.eq (local.get $case) (i32.const 114))   ;; rep
        (then (drop (call $rep-b (local.get $p)))))
      (if (i32.eq (local.get $case) (i32.const 100))   ;; drop
        (then (call $drop-b (local.get $p))))
      (if (i32.eq (local.get $case) (i32.const 97))    ;; another
        (then (drop (call $rep-b (local.get $a)))))
      (call $drop-a (local.get $a))
      (call $drop-b (local.get $b))
      (call $drop-pollable (local.get $p))
      (i32.const 0)))
  (core instance $host
    (export "get-arguments" (func $get-arguments-l))
    (export "new-a" (func $new-a))
    (export "new-b" (func $new-b))
    (export "rep-a" (func $rep-a))
    (export "rep-b" (func $rep-b))
    (export "drop-a" (func $drop-a))
    (export "drop-b" (func $drop-b))
    (export "subscribe" (func $subscribe-l))
    (export "ready" (func $ready-l))
    (export "drop-pollable" (func $drop-pollable)))
  (core instance $main-i (instantiate $main
    (with "mem" (instance $mem-i))
    (with "host" (instance $host))))

  (type $run-result (result))
  (type $run-type (func (result $run-result)))
  (alias core export $main-i "run" (core func $run-core))
  (func $run (type $run-type) (canon lift (core func $run-core)))
  (instance $run-i (export "run" (func $run)))
  (export "wasi:cli/run@0.2.0" (instance $run-i)))

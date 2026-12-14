;; What the host asks of a component's cabi_realloc, and what it holds the
;; answer to.
;;
;; The canonical ABI asks the allocator for whatever is lowered into the
;; memory -- a list of nothing too, whose pointer is then the allocator's to
;; choose -- and traps where the pointer it gets is not aligned as asked, or
;; where what was asked for would not lie inside the memory.  This
;; component's allocator answers a request for no bytes as the second
;; argument's first letter says:
;;   e  with 30576: the list of the environment's variables, of which the
;;      suite gives none, has to be there, and the allocator has to have
;;      been asked for it exactly once
;;   z  with 65536, the memory's end: nothing lies past it, and the list is
;;      there
;;   m  with 30577, which is not aligned to the four the list asks for
;;   o  with 65540, past the memory's end
;; The first two come back, 0; the other two trap, here and under wasmtime.
;; A run that comes back 1 has seen something else than it says above.
(component
  (type $ty-env
    (instance
      (type (list string))
      (type (func (result 0)))
      (export "get-arguments" (func (type 1)))
      (type (tuple string string))
      (type (list 2))
      (type (func (result 3)))
      (export "get-environment" (func (type 4)))))
  (import "wasi:cli/environment@0.2.0" (instance $env (type $ty-env)))

  ;; The memory, and what allocates in it: from 4096 up.  The letter is at
  ;; 8, and at 12 how often no bytes were asked for.
  (core module $mem
    (memory (export "memory") 1 1)
    (global $top (mut i32) (i32.const 4096))
    (func (export "cabi_realloc") (param $old i32) (param $old-size i32) (param $align i32)
                                  (param $size i32) (result i32)
      (local $at i32)
      (if (i32.eqz (local.get $size))
        (then
          (i32.store (i32.const 12) (i32.add (i32.load (i32.const 12)) (i32.const 1)))
          (if (i32.eq (i32.load (i32.const 8)) (i32.const 122))   ;; z
            (then (return (i32.const 65536))))
          (if (i32.eq (i32.load (i32.const 8)) (i32.const 109))   ;; m
            (then (return (i32.const 30577))))
          (if (i32.eq (i32.load (i32.const 8)) (i32.const 111))   ;; o
            (then (return (i32.const 65540))))
          (return (i32.const 30576))))
      (local.set $at
        (i32.and (i32.add (global.get $top) (i32.sub (local.get $align) (i32.const 1)))
                 (i32.sub (i32.const 0) (local.get $align))))
      (if (i32.gt_u (i32.add (local.get $at) (local.get $size)) (i32.const 30000))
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
  (alias export $env "get-environment" (func $get-environment))
  (core func $get-environment-l
    (canon lower (func $get-environment) (memory $memory) (realloc $realloc)
                 string-encoding=utf8))

  (core module $main
    (import "mem" "memory" (memory 1 1))
    (import "host" "get-arguments" (func $args (param i32)))
    (import "host" "get-environment" (func $environ (param i32)))
    (func (export "run") (result i32)
      ;; the arguments, a list of strings at 16; the second's first byte
      (call $args (i32.const 16))
      (if (i32.lt_u (i32.load (i32.const 20)) (i32.const 2)) (then (return (i32.const 1))))
      (i32.store (i32.const 8)
        (i32.load8_u (i32.load (i32.add (i32.load (i32.const 16)) (i32.const 8)))))
      (i32.store (i32.const 12) (i32.const 0))
      ;; the environment, a list of pairs of strings at 32: none
      (call $environ (i32.const 32))
      (if (i32.ne (i32.load (i32.const 36)) (i32.const 0)) (then (return (i32.const 1))))
      (if (i32.ne (i32.load (i32.const 12)) (i32.const 1)) (then (return (i32.const 1))))
      (if (i32.eq (i32.load (i32.const 8)) (i32.const 122))
        (then (return (i32.ne (i32.load (i32.const 32)) (i32.const 65536)))))
      (i32.ne (i32.load (i32.const 32)) (i32.const 30576))))
  (core instance $host
    (export "get-arguments" (func $get-arguments-l))
    (export "get-environment" (func $get-environment-l)))
  (core instance $main-i (instantiate $main
    (with "mem" (instance $mem-i))
    (with "host" (instance $host))))

  (type $run-result (result))
  (type $run-type (func (result $run-result)))
  (alias core export $main-i "run" (core func $run-core))
  (func $run (type $run-type) (canon lift (core func $run-core)))
  (instance $run-i (export "run" (func $run)))
  (export "wasi:cli/run@0.2.0" (instance $run-i)))

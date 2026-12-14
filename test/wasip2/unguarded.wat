;; A pointer a guest hands the host, where nothing stands behind the memory.
;;
;; A program's first memory has a guard region behind it, and a read or a
;; write past its end faults there and traps, as the host's own look at the
;; pointer would have made it.  A memory that is not the first, of a module
;; compiled below -O2, has none: it ends where its last page does.  This
;; component has such a one -- its first core instance is a memory nobody
;; uses, which takes the guarded place, and the memory the calls are lowered
;; with is the second's, of one page and no more -- so that the host's own
;; check is all there is between the guest's pointer and what lies past the
;; memory.  The suite builds it with -O1.
;;
;; The second argument's first letter says which pointer is past the end:
;;   n  none: every call is made with what it takes inside the memory
;;   r  a result: get-arguments told to write at 65532, eight bytes
;;   l  a list: poll of two handles at 65532, the second of them outside
;;   s  a string: remove-directory-at of eight bytes at 65534
;; Each of the three traps, out of bounds, before the host has read or
;; written a byte.  wasmtime runs the component too, and traps where this
;; host does.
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
      (type (list 1))
      (type (list u32))
      (type (func (param "in" 2) (result 3)))
      (export "poll" (func (type 4)))))
  (import "wasi:io/poll@0.2.0" (instance $poll (type $ty-poll)))
  (type $ty-fs
    (instance
      (export "descriptor" (type (sub resource)))
      (type (enum "access" "would-block" "already" "bad-descriptor" "busy" "deadlock"
                  "quota" "exist" "file-too-large" "illegal-byte-sequence" "in-progress"
                  "interrupted" "invalid" "io" "is-directory" "loop" "too-many-links"
                  "message-size" "name-too-long" "no-device" "no-entry" "no-lock"
                  "insufficient-memory" "insufficient-space" "not-directory" "not-empty"
                  "not-recoverable" "unsupported" "no-tty" "no-such-device" "overflow"
                  "not-permitted" "pipe" "read-only" "invalid-seek" "text-file-busy"
                  "cross-device"))
      (export "error-code" (type (eq 1)))
      (type (borrow 0))
      (type (result (error 2)))
      (type (func (param "self" 3) (param "path" string) (result 4)))
      (export "[method]descriptor.remove-directory-at" (func (type 5)))))
  (import "wasi:filesystem/types@0.2.0" (instance $fs (type $ty-fs)))
  (alias export $fs "descriptor" (type $descriptor))
  (type $ty-pre
    (instance
      (alias outer 1 $descriptor (type))
      (type (own 0))
      (type (tuple 1 string))
      (type (list 2))
      (type (func (result 3)))
      (export "get-directories" (func (type 4)))))
  (import "wasi:filesystem/preopens@0.2.0" (instance $pre (type $ty-pre)))

  ;; the memory that takes the guarded place
  (core module $first (memory 1))
  (core instance $first-i (instantiate $first))

  ;; the memory the calls are lowered with, and what allocates in it: from
  ;; 4096 up, never past the page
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
  (alias export $poll "poll" (func $poll-f))
  (core func $poll-l (canon lower (func $poll-f) (memory $memory) (realloc $realloc)))
  (alias export $pre "get-directories" (func $get-directories))
  (core func $get-directories-l
    (canon lower (func $get-directories) (memory $memory) (realloc $realloc) string-encoding=utf8))
  (alias export $fs "[method]descriptor.remove-directory-at" (func $remove-directory-at))
  (core func $remove-directory-at-l
    (canon lower (func $remove-directory-at) (memory $memory) string-encoding=utf8))

  (core module $main
    (import "mem" "memory" (memory 1 1))
    (import "host" "get-arguments" (func $args (param i32)))
    (import "host" "poll" (func $poll (param i32 i32 i32)))
    (import "host" "get-directories" (func $dirs (param i32)))
    (import "host" "remove-directory-at" (func $rmdir (param i32 i32 i32 i32)))
    (data (i32.const 256) "absent/x")
    (func (export "run") (result i32)
      (local $case i32)
      ;; the arguments, a list of strings at 16; the second's first byte
      (call $args (i32.const 16))
      (if (i32.lt_u (i32.load (i32.const 20)) (i32.const 2)) (then (return (i32.const 1))))
      (local.set $case
        (i32.load8_u (i32.load (i32.add (i32.load (i32.const 16)) (i32.const 8)))))
      ;; every call with what it takes inside the memory: a list of no
      ;; handle would trap of its own, so poll is not among them
      (call $dirs (i32.const 32))
      (if (i32.eqz (i32.load (i32.const 36))) (then (return (i32.const 1))))
      (call $rmdir (i32.load (i32.load (i32.const 32))) (i32.const 256) (i32.const 8)
                   (i32.const 48))
      ;; "absent/x" is no directory to remove: no-entry, 20
      (if (i32.or (i32.ne (i32.load8_u (i32.const 48)) (i32.const 1))
                  (i32.ne (i32.load8_u (i32.const 49)) (i32.const 20)))
        (then (return (i32.const 1))))
      (if (i32.eq (local.get $case) (i32.const 114))   ;; r
        (then (call $args (i32.const 65532))))
      (if (i32.eq (local.get $case) (i32.const 108))   ;; l
        (then (call $poll (i32.const 65532) (i32.const 2) (i32.const 64))))
      (if (i32.eq (local.get $case) (i32.const 115))   ;; s
        (then (call $rmdir (i32.load (i32.load (i32.const 32))) (i32.const 65534)
                           (i32.const 8) (i32.const 48))))
      (i32.const 0)))
  (core instance $host
    (export "get-arguments" (func $get-arguments-l))
    (export "poll" (func $poll-l))
    (export "get-directories" (func $get-directories-l))
    (export "remove-directory-at" (func $remove-directory-at-l)))
  (core instance $main-i (instantiate $main
    (with "mem" (instance $mem-i))
    (with "host" (instance $host))))

  (type $run-result (result))
  (type $run-type (func (result $run-result)))
  (alias core export $main-i "run" (core func $run-core))
  (func $run (type $run-type) (canon lift (core func $run-core)))
  (instance $run-i (export "run" (func $run)))
  (export "wasi:cli/run@0.2.0" (instance $run-i)))

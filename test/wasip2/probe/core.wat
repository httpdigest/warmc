;; The wasi:* calls no program of the suites makes, made by hand.
;;
;; The host binds calls that no Go or Rust program of the suites enters.  They
;; are not dead surface -- they are what a guest with its own event loop, one
;; that closes what it opens, or one that asks the time of day or whether it
;; may write would reach.  So this is a guest written to call them, rather
;; than a program that happens to.
;;
;; It is a core module: warmc's text format assembles core wasm, not component
;; text, so run_wasip2.sh puts it through `wasm-tools component embed` against
;; the same WIT tree TinyGo builds against and then `component new`.  Every
;; import below is spelled in the lowered canonical ABI, which is what
;; --dump-link prints for a component that imports it.  The interfaces are
;; named at 0.2.0 here; run_wasip2.sh writes the version of that WIT tree in
;; its place, since a component is made only of the version its world names.
;;
;; What is printed is one digit per check, in order, and every one must be 1.
;; The digits are: there is no directory the component starts in, a fresh
;; timer is not ready, it is ready after block, poll returns exactly the index
;; of the one pollable it was given, a read that waits answers the three bytes
;; asked of it, a stream subscribe answers a handle, flush succeeds,
;; symlink-at then readlink-at round-trip a target, a directory is synced and
;; has no size to set, the wall
;; clock is a time of day, and each descriptor's flags are what it was opened
;; for.

(module
  (import "wasi:cli/stdout@0.2.0" "get-stdout" (func $stdout (result i32)))
  (import "wasi:cli/stdin@0.2.0" "get-stdin" (func $stdin (result i32)))
  (import "wasi:cli/environment@0.2.0" "initial-cwd" (func $cwd (param i32)))
  (import "wasi:io/streams@0.2.0" "[method]input-stream.blocking-read"
    (func $bread (param i32 i64 i32)))
  (import "wasi:io/streams@0.2.0" "[method]output-stream.blocking-flush"
    (func $flush (param i32 i32)))
  (import "wasi:io/streams@0.2.0" "[method]output-stream.write"
    (func $swrite (param i32 i32 i32 i32)))
  (import "wasi:io/streams@0.2.0" "[method]output-stream.check-write"
    (func $checkw (param i32 i32)))
  (import "wasi:cli/terminal-stdin@0.2.0" "get-terminal-stdin"
    (func $tstdin (param i32)))
  (import "wasi:cli/terminal-stdout@0.2.0" "get-terminal-stdout"
    (func $tstdout (param i32)))
  (import "wasi:cli/terminal-stderr@0.2.0" "get-terminal-stderr"
    (func $tstderr (param i32)))
  (import "wasi:cli/terminal-input@0.2.0" "[resource-drop]terminal-input"
    (func $tidrop (param i32)))
  (import "wasi:cli/terminal-output@0.2.0" "[resource-drop]terminal-output"
    (func $todrop (param i32)))
  (import "wasi:io/streams@0.2.0" "[method]output-stream.subscribe"
    (func $osub (param i32) (result i32)))
  (import "wasi:io/streams@0.2.0" "[method]input-stream.subscribe"
    (func $isub (param i32) (result i32)))
  (import "wasi:io/streams@0.2.0" "[resource-drop]output-stream"
    (func $odrop (param i32)))
  (import "wasi:io/streams@0.2.0" "[resource-drop]input-stream"
    (func $idrop (param i32)))
  (import "wasi:io/error@0.2.0" "[resource-drop]error" (func $edrop (param i32)))
  (import "wasi:io/poll@0.2.0" "[method]pollable.ready" (func $ready (param i32) (result i32)))
  (import "wasi:io/poll@0.2.0" "[method]pollable.block" (func $block (param i32)))
  (import "wasi:io/poll@0.2.0" "poll" (func $poll (param i32 i32 i32)))
  (import "wasi:io/poll@0.2.0" "[resource-drop]pollable" (func $pdrop (param i32)))
  (import "wasi:clocks/monotonic-clock@0.2.0" "subscribe-duration"
    (func $subdur (param i64) (result i32)))
  (import "wasi:clocks/monotonic-clock@0.2.0" "subscribe-instant"
    (func $subinst (param i64) (result i32)))
  (import "wasi:clocks/monotonic-clock@0.2.0" "now" (func $now (result i64)))
  (import "wasi:clocks/wall-clock@0.2.0" "now" (func $wall (param i32)))
  (import "wasi:filesystem/preopens@0.2.0" "get-directories" (func $preopens (param i32)))
  (import "wasi:filesystem/types@0.2.0" "[method]descriptor.symlink-at"
    (func $symlink (param i32 i32 i32 i32 i32 i32)))
  (import "wasi:filesystem/types@0.2.0" "[method]descriptor.readlink-at"
    (func $readlink (param i32 i32 i32 i32)))
  (import "wasi:filesystem/types@0.2.0" "[method]descriptor.sync-data"
    (func $syncdata (param i32 i32)))
  (import "wasi:filesystem/types@0.2.0" "[method]descriptor.set-size"
    (func $setsize (param i32 i64 i32)))
  (import "wasi:filesystem/types@0.2.0" "[method]descriptor.get-flags"
    (func $getflags (param i32 i32)))
  (import "wasi:filesystem/types@0.2.0" "[method]descriptor.open-at"
    (func $openat (param i32 i32 i32 i32 i32 i32 i32)))
  (import "wasi:filesystem/types@0.2.0" "[resource-drop]descriptor"
    (func $ddrop (param i32)))

  (memory (export "memory") 4)

  ;; The canonical ABI needs somewhere to put a list it returns.  A bump
  ;; pointer is enough: nothing here frees, and the alignment it is asked for
  ;; is never more than 8.
  (global $bump (mut i32) (i32.const 0x10000))
  (func (export "cabi_realloc")
        (param $old i32) (param $oldn i32) (param $align i32) (param $n i32)
        (result i32)
    (local $p i32)
    (global.set $bump
      (i32.and (i32.add (global.get $bump) (i32.sub (local.get $align) (i32.const 1)))
               (i32.sub (i32.const 0) (local.get $align))))
    (local.set $p (global.get $bump))
    (global.set $bump (i32.add (global.get $bump) (local.get $n)))
    (local.get $p))

  (global $out (mut i32) (i32.const 0x200))
  (func $digit (param $v i32)
    (i32.store8 (global.get $out) (i32.add (i32.const 48) (local.get $v)))
    (global.set $out (i32.add (global.get $out) (i32.const 1))))

  (data (i32.const 0x300) "probe-target")
  (data (i32.const 0x310) "probe-link")
  (data (i32.const 0x320) "probe-file")
  (data (i32.const 0x330) ".")

  ;; The flags of what open-at opens by this name under $d, with these open
  ;; flags and asked for these descriptor flags; 0x100 and the error-code when
  ;; it opens nothing, 0x200 when the flags are not answered.
  (func $flagsof (param $d i32) (param $p i32) (param $n i32) (param $o i32)
                 (param $f i32) (result i32)
    (local $h i32)
    (call $openat (local.get $d) (i32.const 0) (local.get $p) (local.get $n)
                  (local.get $o) (local.get $f) (i32.const 0x160))
    (if (i32.load8_u (i32.const 0x160))
      (then (return (i32.or (i32.const 0x100)
                            (i32.load8_u (i32.const 0x164))))))
    (local.set $h (i32.load (i32.const 0x164)))
    (i32.store16 (i32.const 0x170) (i32.const 0xff01))
    (call $getflags (local.get $h) (i32.const 0x170))
    (call $ddrop (local.get $h))
    (if (i32.load8_u (i32.const 0x170)) (then (return (i32.const 0x200))))
    (i32.load8_u (i32.const 0x171)))

  (func (export "wasi:cli/run@0.2.0#run") (result i32)
    (local $so i32) (local $si i32) (local $p i32) (local $q i32)
    (local $d i32) (local $n i32)

    (local.set $so (call $stdout))
    (local.set $si (call $stdin))

    ;; No directory is the one a component starts in: an option, and none.
    (i32.store8 (i32.const 0x100) (i32.const 1))
    (call $cwd (i32.const 0x100))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x100))))

    ;; A timer far enough out that it cannot already have expired, then the
    ;; same one after blocking on it.
    (local.set $p (call $subdur (i64.const 30000000)))
    (call $digit (i32.eqz (call $ready (local.get $p))))
    (call $block (local.get $p))
    (call $digit (call $ready (local.get $p)))

    ;; poll over a list of one, which must answer that one.
    (i32.store (i32.const 0x400) (local.get $p))
    (call $poll (i32.const 0x400) (i32.const 1) (i32.const 0x100))
    (call $digit (i32.eq (i32.load (i32.const 0x104)) (i32.const 1)))
    (call $digit (i32.eqz (i32.load (i32.load (i32.const 0x100)))))
    (call $pdrop (local.get $p))

    ;; An instant that has already passed.  Whether it is *ready* before
    ;; anything has waited on it is not a question the two engines answer the
    ;; same way -- wasmtime's timer reports itself unready until its reactor
    ;; has advanced it once, which is an artifact of how it is built rather
    ;; than something wasi:clocks says.  Blocking first asks the same code the
    ;; same question in the one form both agree on: a passed instant must not
    ;; wait.
    (local.set $q (call $subinst (call $now)))
    (call $block (local.get $q))
    (call $digit (call $ready (local.get $q)))
    (call $pdrop (local.get $q))

    ;; The wall clock, which wasi-libc reads for a program that asks the time
    ;; of day, as no Go program here does: seconds since 1970, so past the
    ;; December of 2026 this was written in and short of 2100, and the
    ;; nanoseconds after them, fewer than a second's.
    (i64.store (i32.const 0x100) (i64.const 0))
    (i32.store (i32.const 0x108) (i32.const -1))
    (call $wall (i32.const 0x100))
    (call $digit
      (i32.and (i64.gt_u (i64.load (i32.const 0x100)) (i64.const 1796083200))
               (i64.lt_u (i64.load (i32.const 0x100)) (i64.const 4102444800))))
    (call $digit (i32.lt_u (i32.load (i32.const 0x108)) (i32.const 1000000000)))

    ;; The read that waits, for three bytes of a standard input that has
    ;; more: a list of exactly those, the first of them the `o` the harness
    ;; wrote.
    (i32.store8 (i32.const 0x100) (i32.const 1))
    (call $bread (local.get $si) (i64.const 3) (i32.const 0x100))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x100))))
    (call $digit (i32.eq (i32.load (i32.const 0x108)) (i32.const 3)))
    (call $digit (i32.eq (i32.load8_u (i32.load (i32.const 0x104)))
                         (i32.const 111)))

    ;; Subscribing to a stream answers a pollable, and stdout is writable.
    (local.set $p (call $osub (local.get $so)))
    (call $digit (call $ready (local.get $p)))
    (call $pdrop (local.get $p))
    (local.set $p (call $isub (local.get $si)))
    (call $pdrop (local.get $p))

    ;; A stream made where a pollable was, and dropped.  The host counts, with
    ;; each stream, the pollables of it that are alive, and refuses the drop
    ;; of a stream that has one.  A count the host never set is whatever the
    ;; block held before, which after a pollable's drop is half of the pointer
    ;; to its stream, and this drop was refused for it.
    (call $odrop (call $stdout))
    (call $idrop (call $stdin))

    ;; Flush reports ok in the discriminant of its result.
    (call $flush (local.get $so) (i32.const 0x100))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x100))))

    ;; check-write is the other half of the writing path: rustc's std goes
    ;; through check-write/write/flush and never calls
    ;; blocking-write-and-flush, so a host that only implements the blocking
    ;; one answers hello-world from tinygo and nothing at all from rustc.  The
    ;; permit is a u64 at offset 8 of the result, and has to be more than zero
    ;; or a guest that respects it can never write.
    (call $checkw (local.get $so) (i32.const 0x100))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x100))))
    (call $digit (i64.gt_u (i64.load (i32.const 0x108)) (i64.const 0)))

    ;; Whether the three standard descriptors are terminals.  Under the
    ;; harness they are files, so all three answer none and the handles are
    ;; never made -- which is why the two [resource-drop]terminal calls below
    ;; are reached only when this is run on a tty, and are imported here so
    ;; that the coverage check counts them as asked for.
    (call $tstdin (i32.const 0x100))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x100))))
    (if (i32.load8_u (i32.const 0x100))
      (then (call $tidrop (i32.load (i32.const 0x104)))))
    (call $tstderr (i32.const 0x100))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x100))))
    (if (i32.load8_u (i32.const 0x100))
      (then (call $todrop (i32.load (i32.const 0x104)))))
    (call $tstdout (i32.const 0x100))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x100))))
    (if (i32.load8_u (i32.const 0x100))
      (then (call $todrop (i32.load (i32.const 0x104)))))

    ;; symlink-at then readlink-at, against the first preopen.
    (call $preopens (i32.const 0x100))
    (local.set $n (i32.load (i32.const 0x104)))
    (call $digit (i32.gt_u (local.get $n) (i32.const 0)))
    (local.set $d (i32.load (i32.load (i32.const 0x100))))
    (call $symlink (local.get $d) (i32.const 0x300) (i32.const 12)
                   (i32.const 0x310) (i32.const 10) (i32.const 0x120))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x120))))
    (call $readlink (local.get $d) (i32.const 0x310) (i32.const 10)
                    (i32.const 0x140))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x140))))
    (call $digit (i32.eq (i32.load (i32.const 0x148)) (i32.const 12)))
    (call $digit (i32.eq (i32.load8_u (i32.load (i32.const 0x144)))
                         (i32.const 112)))

    ;; sync-data, which wasi-libc reaches only by fdatasync and no Go program
    ;; by anything, on the one descriptor there is: a directory's.  And its
    ;; size, which a directory has none of to set: an error, and the one that
    ;; says the descriptor is of the wrong kind -- bad-descriptor, 3 -- on
    ;; every host, whatever the host's own truncate says of a directory.
    (i32.store8 (i32.const 0x100) (i32.const 1))
    (call $syncdata (local.get $d) (i32.const 0x100))
    (call $digit (i32.eqz (i32.load8_u (i32.const 0x100))))
    (i32.store16 (i32.const 0x100) (i32.const 0))
    (call $setsize (local.get $d) (i64.const 0) (i32.const 0x100))
    (call $digit (i32.eq (i32.load8_u (i32.const 0x100)) (i32.const 1)))
    (call $digit (i32.eq (i32.load8_u (i32.const 0x101)) (i32.const 3)))

    ;; What a descriptor says it was opened for.  The preopen is read and
    ;; mutate-directory, 1 and 32 -- wasi-libc's access() asks it for the
    ;; second before it answers W_OK, and no program here calls access() --
    ;; and a directory opened under it is read, with whatever it was asked
    ;; for.  A file is what open-at was asked for: read and write, write, and
    ;; read for one asked for with neither.
    (i32.store16 (i32.const 0x100) (i32.const 0xff01))
    (call $getflags (local.get $d) (i32.const 0x100))
    (call $digit (i32.eq (i32.load16_u (i32.const 0x100)) (i32.const 0x2100)))
    (call $digit (i32.eq (call $flagsof (local.get $d) (i32.const 0x330)
                           (i32.const 1) (i32.const 2) (i32.const 33))
                         (i32.const 1)))
    (call $digit (i32.eq (call $flagsof (local.get $d) (i32.const 0x320)
                           (i32.const 10) (i32.const 1) (i32.const 3))
                         (i32.const 3)))
    (call $digit (i32.eq (call $flagsof (local.get $d) (i32.const 0x320)
                           (i32.const 10) (i32.const 0) (i32.const 2))
                         (i32.const 2)))
    (call $digit (i32.eq (call $flagsof (local.get $d) (i32.const 0x320)
                           (i32.const 10) (i32.const 0) (i32.const 0))
                         (i32.const 1)))
    ;; Synchronised writes are asked for with a flag as well.  wasmtime opens
    ;; no file with one -- unsupported, 27 -- and a host that does has to say
    ;; so in the flags: data-integrity-sync, 8, beside read and write.
    (local.set $n (call $flagsof (local.get $d) (i32.const 0x320)
                    (i32.const 10) (i32.const 0) (i32.const 11)))
    (call $digit (i32.or (i32.eq (local.get $n) (i32.const 0x11b))
                         (i32.eq (local.get $n) (i32.const 11))))
    (call $ddrop (local.get $d))

    ;; Dropping the streams last, so a drop that closed the wrong descriptor
    ;; still has the write below to give it away.
    (i32.store8 (global.get $out) (i32.const 10))
    (global.set $out (i32.add (global.get $out) (i32.const 1)))
    (i32.store (i32.const 0x180) (i32.const 0x200))
    (i32.store (i32.const 0x184)
               (i32.sub (global.get $out) (i32.const 0x200)))
    ;; Out through write and flush rather than blocking-write-and-flush, which
    ;; the Go cases cover and this one is here to complement: these are the
    ;; two calls a Rust guest's every line of output goes through.
    (call $swrite (local.get $so) (i32.const 0x200)
                  (i32.sub (global.get $out) (i32.const 0x200))
                  (i32.const 0x100))
    (call $flush (local.get $so) (i32.const 0x120))
    (call $idrop (local.get $si))
    (call $odrop (local.get $so))
    (i32.const 0))
)

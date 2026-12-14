/* A standard output nobody reads: the suite runs this with its stdout a
   pipe whose other end is closed.  Each way of writing to it must say the
   stream is closed -- not that an operation failed, and not kill the
   program -- and say so on the standard error, the one stream left, each
   time it is tried.

   Zeroes are written only when the argument asks: wasmtime keeps bytes that
   end no line in a buffer of its own, and calls the write of them done. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <wasi/wasip2.h>

static void said(const char *what, bool ok, streams_stream_error_t *e) {
  if (ok) {
    fprintf(stderr, "%s: ok\n", what);
  } else if (e->tag == STREAMS_STREAM_ERROR_CLOSED) {
    fprintf(stderr, "%s: closed\n", what);
  } else {
    filesystem_error_code_t ec = 0;
    bool some = filesystem_filesystem_error_code(
        io_error_borrow_error(e->val.last_operation_failed), &ec);
    fprintf(stderr, "%s: failed, error-code %d\n", what, some ? (int)ec : -1);
    io_error_error_drop_own(e->val.last_operation_failed);
  }
}

int main(int argc, char **argv) {
  streams_own_output_stream_t out = stdout_get_stdout();
  streams_borrow_output_stream_t o = streams_borrow_output_stream(out);
  streams_stream_error_t e;
  wasip2_list_u8_t x = { (uint8_t *)"x\n", 2 };
  said("blocking-write-and-flush",
       streams_method_output_stream_blocking_write_and_flush(o, &x, &e), &e);
  said("write", streams_method_output_stream_write(o, &x, &e), &e);
  said("blocking-write-and-flush again",
       streams_method_output_stream_blocking_write_and_flush(o, &x, &e), &e);
  if (argc > 1 && !strcmp(argv[1], "zeroes")) {
    said("write-zeroes", streams_method_output_stream_write_zeroes(o, 2, &e), &e);
    said("blocking-write-zeroes-and-flush",
         streams_method_output_stream_blocking_write_zeroes_and_flush(o, 2, &e), &e);
  }
  fprintf(stderr, "done\n");
  return 0;
}

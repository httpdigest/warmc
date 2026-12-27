/* Driver for test/link/hostret.wat: its host functions, wasm's (result i32),
 * each written as one that returns 64 bits so that the upper half is what no
 * i32 of wasm's leaves there. */
#include "../../rt/warm_rt.h"

extern const ModuleDesc hret_module;

/* The CLI harness in the runtime refers to this; a driver replaces the
 * harness but not the reference. */
const ModuleDesc warmc_module = { 0 };

static u64 seven(WarmInstance *self) { (void)self; return 0xfeedface00000007ull; }
static u64 minus(WarmInstance *self) { (void)self; return 0xfeedfaceffffffffull; }

static void out(const char *s) {
  const char *p = s;
  while (*p) p++;
  warmc_rt_write(1, s, (usz)(p - s));
}

static void put_u64(u64 v) {
  char buf[24];
  int i = 24;
  if (!v) buf[--i] = '0';
  while (v) { buf[--i] = (char)('0' + (v % 10)); v /= 10; }
  warmc_rt_write(1, buf + i, (usz)(24 - i));
}

static void show(WarmInstance *inst, const char *name) {
  out(name);
  out("=");
  const ExportDesc *e = warmc_find_export(inst, name);
  if (!e) { out("missing\n"); return; }
  u64 iargs[8] = { 0 }, fargs[WARMC_FARGS_WORDS] = { 0 };
  u64 ret[WARMC_RETBUF_WORDS] = { 0 };
  FuncRef fr = warmc_export_func(inst, e);
  if (warmc_invoke_catching(fr.code, (WarmInstance *)fr.instance, iargs, fargs, ret))
    out("trap");
  else
    put_u64(ret[WARMC_RET_X0]);
  out("\n");
}

static int drive(int argc, char **argv);

int (*warmc_driver_hook)(int, char **) = drive;

static int drive(int argc, char **argv) {
  (void)argc; (void)argv;
  const WarmBinding binds[] = { { .code = (void *)seven }, { .code = (void *)minus } };
  WarmInstance *h = warmc_instantiate_bound(&hret_module, binds);
  static const char *const names[] = {
    "conv", "conv_minus", "load", "index", "table_conv", "table_load",
    "tail_conv", "tail_load", "tail_ind_conv", "kept",
  };
  for (u32 i = 0; i < sizeof names / sizeof names[0]; i++) show(h, names[i]);
  return 0;
}

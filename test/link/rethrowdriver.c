/* Driver for the rethrowing pair: B, which has no tag, throws on what A
 * throws, out of a function and out of a loop that set a global, and its
 * handler reads the global. */
#include "../../rt/warm_rt.h"

extern const ModuleDesc rta_module;
extern const ModuleDesc rtb_module;

/* The CLI harness in the runtime refers to this; a driver replaces the
 * harness but not the reference. */
const ModuleDesc warmc_module = { 0 };

static void out(const char *s) {
  const char *p = s;
  while (*p) p++;
  warmc_rt_write(1, s, (usz)(p - s));
}

static void outnum(i32 v) {
  char buf[16];
  int i = 15;
  u32 u = v < 0 ? 0u - (u32)v : (u32)v;
  buf[i] = 0;
  do buf[--i] = (char)('0' + u % 10); while (u /= 10);
  if (v < 0) buf[--i] = '-';
  out(&buf[i]);
}

static int drive(int argc, char **argv);

int (*warmc_driver_hook)(int, char **) = drive;

static void call(WarmInstance *b, const char *name, u32 n) {
  const ExportDesc *ex = warmc_find_export(b, name);
  if (!ex) { out("no such export\n"); return; }
  FuncRef fr = warmc_export_func(b, ex);
  u64 iargs[8] = { n }, fargs[WARMC_FARGS_WORDS] = { 0 };
  u64 ret[WARMC_RETBUF_WORDS] = { 0 };
  u32 trap = warmc_invoke_catching(fr.code, (WarmInstance *)fr.instance, iargs, fargs, ret);
  out(name);
  out("=");
  if (trap) out(warmc_trap_name(trap)); else outnum((i32)ret[0]);
  out("\n");
}

static int drive(int argc, char **argv) {
  (void)argc; (void)argv;
  warmc_register("A", warmc_instantiate(&rta_module));
  WarmInstance *b = warmc_instantiate(&rtb_module);
  call(b, "straight", 7);
  call(b, "straight", 0);
  call(b, "loops", 4);
  call(b, "loops", 0);
  call(b, "loops", 20);
  return 0;
}

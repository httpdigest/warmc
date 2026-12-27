#ifndef WARM_RT_H
#define WARM_RT_H

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long long u64;
typedef signed char i8;
typedef short i16;
typedef int i32;
typedef long long i64;

/* Pointer-sized integers.  A plain long is NOT one on LLP64 Windows,
   so pointer casts and size parameters go through these instead. */
typedef __UINTPTR_TYPE__ uptr;
typedef __SIZE_TYPE__ usz;

_Static_assert(sizeof(void *) == 8, "warmc runtime targets 64-bit only");
_Static_assert(sizeof(uptr) == 8 && sizeof(usz) == 8, "64-bit only");

#define WASM_PAGE_SIZE 65536

typedef struct {
  u8 *mem_base;
  u64 mem_size;
  u64 mem_pages;
  u64 mem_max_pages;
  void *table_base;
  u64 table_len;
  u64 stack_limit;
  u64 icount;

  u64 gc_badmask;

  u64 gc_lab;
  u64 gc_hdr_base;

  /* the store the instance is in (rt/store.h), where the stubs compiled
     code calls find the collector's state */
  void *store;
  u64 globals[];
} WarmInstance;

_Static_assert(sizeof(WarmInstance) == 96, "instance header must be 96 bytes");

typedef struct {
  void *code;
  void *instance;
  u64 type_id;

  const u64 *rtt;
} FuncRef;

/* A function's reference as the module's descriptor has it: code is where
   in ModuleDesc.text_base its code starts, type its slot in
   ModuleDesc.ftypes */
#define FUNCREF_IMPORTED  0xffffffffu
#define FUNCREF_UNREACHED 0xfffffffeu
typedef struct {
  u32 code;
  u32 type;
} FuncRefTemplate;

typedef struct {
  u64 type_id;
  const u64 *rtt;
} FuncTypeDesc;

typedef void *TableEntry;

typedef enum {
#define CONST_OP(name, extra) IOP_##name,
#include "const_ops.inc"
  IOP_COUNT
} ConstOpKind;

typedef struct {
  u32 op;
  u32 a;
} ConstOp;

static inline u32 const_op_units(u32 op) {
  switch (op) {
#define CONST_OP(name, extra) case IOP_##name: return 1u + (u32)(extra);
#include "const_ops.inc"
    default: return 1u;
  }
}

static inline u64 const_op_wide(const ConstOp *p, u32 which) {
  const u32 *w = (const u32 *)(const void *)(p + 1 + which);
  return (u64)w[0] | ((u64)w[1] << 32);
}

#define GLOBAL_IMPORTED    1u

#define GLOBAL_NOINIT      2u
typedef struct {
  u8 type;
  u8 flags;
  u16 pad;
  u32 init;
} GlobalInitDesc;

/* A data segment as memory.init and array.new_data take it: a passive one
   that something reads, its bytes in data_blob; any other, nothing (len 0).
   A module with no passive segment read has no table of them.  The active
   segments are ModuleDesc.data_init's (src/datapack.c). */
typedef struct {
  u32 blob_off;
  u32 len;
} DataSegDesc;
_Static_assert(sizeof(DataSegDesc) == 8,
               "src/module_data.c writes eight bytes for each data segment");

typedef struct {
  u32 mode;
  u32 table_index;
  u32 offset_init;
  u32 pad;
  u64 first;
  u64 n;
} ElemSegDesc;

#define VTF_REF        1u
#define VTF_NULL       2u
#define VTF_BOTTOM     4u
#define VTF_TOP        8u
#define VTF_HIER_SHIFT 4

typedef struct {
  const char *name;
  u32 name_len;
  u32 kind;
  u32 index;
  u32 nparams;
  u32 nresults;
  u32 pad0;
  const u8 *ptypes;
  const u8 *rtypes;

  u64 type_id;
  u32 mutable_;
  u32 vt_flags;
  u64 heap_id;
  const u64 *supers;
} ExportDesc;

typedef struct {
  const char *module;
  const char *name;
  u64 type_id;
  u64 min;
  u64 max;
  u32 kind;
  u32 mutable_;
  u32 has_max;
  u32 index64;
  u32 vt_flags;
  u32 name_len;
  u64 heap_id;
  u32 module_len;
  u32 flags;                    /* WARMC_IMPORT_* */
} ImportDesc;

/* An import of a --native-module: the module calls the C function of its
   name, which the system linker resolved, and the import needs no binding. */
#define WARMC_IMPORT_NATIVE 1u

typedef struct {
  u64 min, max;
  u32 has_max;
  u32 elem_type;
  u32 imported;
  u32 index64;

  u32 has_init;
  u32 init;
} TableDesc;

typedef struct {
  u64 min, max;
  u32 has_max;
  u32 imported;
  u32 index64;
  u32 pad;
} MemoryDesc;

typedef struct {
  u32 imported;
  u32 pad;
  u64 type_id;
} TagDesc;

typedef struct { u32 offset, width; } GcField;

typedef struct {
  i32 rtt;

  i32 refoffs;

  i32 fields;
  u32 body_size;
  u32 nrefs;
  u32 nfields;
  u8 kind;
  u8 elem_is_ref;

  u8 hdr_size;
  u8 pad;
} GcTypeInfo;

static inline const u64 *gcti_rtt(const GcTypeInfo *t) {
  return (const u64 *)(const void *)((const u8 *)t + t->rtt);
}
static inline const u32 *gcti_refoffs(const GcTypeInfo *t) {
  return (const u32 *)(const void *)((const u8 *)t + t->refoffs);
}
static inline const GcField *gcti_fields(const GcTypeInfo *t) {
  return (const GcField *)(const void *)((const u8 *)t + t->fields);
}

/* GCK_CONT: a continuation's handle (rt/cont.inc), the one type the
   runtime has of its own, at type index 1 of every store */
enum { GCK_STRUCT = 0, GCK_ARRAY = 1, GCK_EXN = 2, GCK_CONT = 3 };

typedef struct {
  u32 w;
  u32 len;
} GcHeader;

#define GC_HDR_BYTES   8u
#define GC_HDR_WIDE    16u

#define GC_UNIT        16u

#define GC_TYPE_SHIFT  0u
#define GCW_TYPE(w)    ((w) >> GC_TYPE_SHIFT)

#define GC_I31_TAG 1u
#define GC_HOST_TAG 2u
#define GC_IS_I31(p) (((u64)(p) & 1u) != 0)
#define GC_IS_HOST(p) (((u64)(p) & 3u) == GC_HOST_TAG)

#define GC_IS_OBJ(p) ((p) != 0 && ((u64)(p) & 3u) == 0)

#define GC_COLOUR_SHIFT 56
#define GC_C_M0        (1ull << (GC_COLOUR_SHIFT + 0))
#define GC_C_M1        (1ull << (GC_COLOUR_SHIFT + 1))
#define GC_C_R         (1ull << (GC_COLOUR_SHIFT + 2))
#define GC_COLOUR_MASK (GC_C_M0 | GC_C_M1 | GC_C_R)
#define GC_ADDR(p)     ((u64)(p) & ~GC_COLOUR_MASK)

/* A reference as a dereferenceable address.  AArch64's top-byte-ignore makes
   a colour-tagged reference dereferenceable as it is; x64 has no TBI, so the
   colour must be masked off at every deref (compiled code does the same).
   The value that flows onward -- into slots, tables, other frames -- keeps
   its colour; only the address a deref uses is canonicalized. */
#if defined(__x86_64__)
#define GC_CANON(p) GC_ADDR(p)
#else
#define GC_CANON(p) ((u64)(p))
#endif

enum {
  RTK_ANY = 0, RTK_EQ, RTK_I31, RTK_STRUCT, RTK_ARRAY,
  RTK_NONE, RTK_FUNC, RTK_NOFUNC, RTK_EXTERN, RTK_NOEXTERN,
  RTK_EXN, RTK_NOEXN,

  RTK_CONCRETE_ANY, RTK_CONCRETE_FUNC
};

#define RTK_NULLABLE 0x80u

u32 warmc_ref_test(WarmInstance *vm, u64 v, u32 kind, u64 id, u32 depth);
/* called as warmc_ref_test is, the instance first */
u64 warmc_any_of_extern(WarmInstance *vm, u64 e);
u64 warmc_extern_of_any(WarmInstance *vm, u64 a);

void *warmc_struct_new(WarmInstance *vm, u32 type_index);
void *warmc_array_new(WarmInstance *vm, u32 type_index, u64 len);
void *warmc_struct_new_w(WarmInstance *vm, u32 type_index);
void *warmc_array_new_w(WarmInstance *vm, u32 type_index, u64 len);

void *warmc_array_new_fill(WarmInstance *vm, u32 type_index, u64 len,
                           u64 lo, u64 hi);
void *warmc_array_new_fill_w(WarmInstance *vm, u32 type_index, u64 len,
                             u64 lo, u64 hi);
void warmc_array_fill(WarmInstance *vm, u32 type_index, void *a, u32 idx,
                      u32 n, u64 lo, u64 hi);
void warmc_array_copy(WarmInstance *vm, u32 type_index, void *d, u32 di,
                      void *s, u32 si, u32 n);
void *warmc_array_new_data(WarmInstance *vm, u32 type_index, u32 seg,
                           u32 so, u32 n);
void *warmc_array_new_elem(WarmInstance *vm, u32 type_index, u32 seg,
                           u32 so, u32 n);
void *warmc_array_new_data_w(WarmInstance *vm, u32 type_index, u32 seg,
                             u32 so, u32 n);
void *warmc_array_new_elem_w(WarmInstance *vm, u32 type_index, u32 seg,
                             u32 so, u32 n);
void warmc_array_init_data(WarmInstance *vm, u32 type_index, u32 seg, void *a,
                           u32 di, u32 so, u32 n);
void warmc_array_init_elem(WarmInstance *vm, u32 type_index, u32 seg, void *a,
                           u32 di, u32 so, u32 n);

void warmc_gc_hold(u64 *base, const u32 *n, void *slot);
void warmc_gc_release(void *slot);
unsigned warmc_gc_hold_bytes(void);

void warmc_gc_collect(void);

static inline u32 uw_uleb(const u8 **p) {
  u32 v = 0, s = 0, b;
  do { b = *(*p)++; v |= (b & 0x7Fu) << s; s += 7; } while (b & 0x80u);
  return v;
}

typedef struct { u32 kind, tag, pad, pad_; } UwClause;

#define UW_HAS_LR      1u
#define UW_GPR_SHIFT   8
#define UW_FPR_SHIFT  20

#define GCROOT_IS_SLOT(v) (((v) & 1u) != 0)
#define GCROOT_VAL(v)     ((v) >> 1)

typedef struct {
  const void *code;
  u32 code_len;
  u32 frame;
  u32 saved_bytes;
  u32 exn_slot;
  u32 fpsave_off;
  u32 saved;
  u32 nsites, ngcsites;

  const u8 *sites;
  const UwClause *clauses;
  const u8 *gcsites;
} FuncUnwind;

typedef struct {
  void *(*array_new)(WarmInstance *vm, u32 type_index, u64 len);
  void *(*array_new_fill)(WarmInstance *vm, u32 type_index, u64 len,
                          u64 lo, u64 hi);
  void *(*struct_new)(WarmInstance *vm, u32 type_index);
} RtAlloc;

typedef struct {
  u32 nmemories, mem_pad[3];
  u32 ntables, table_pad[3];
  u32 nglobals, ndata, nelem, nexport;
  const GlobalInitDesc *globals;
  const DataSegDesc *data;
  const u8 *data_blob;
  const ElemSegDesc *elem;

  /* per element segment item: a function's index, twice it and one, for
     an item that is a plain ref.func; else twice the constant expression's */
  const u32 *elem_entries;
  const ExportDesc *exports;

  u32 has_start, start_func;
  u32 needs_guard;

  u32 nfuncrefs;
  const FuncRefTemplate *funcrefs;

  u32 nimports;
  u32 nimported_funcs;
  const ImportDesc *imports;

  u32 det_profile, nconsts;
  const TableDesc *tables;

  const ConstOp *consts;
  const MemoryDesc *memories;

  u32 ntags, nunwind;
  const TagDesc *tags;
  const FuncUnwind *unwind;

  u32 ngctypes, const_depth;
  const GcTypeInfo *gctypes;

  const GcTypeInfo *exntypes;

  const RtAlloc *alloc;

  void (*report)(WarmInstance *inst);

  const u8 *gcroots;

  /* the module's custom sections, as module_data.c's emit_custom_table
     lays them out; NULL when it carries none */
  const u8 *custom;

  /* the active data segments, as src/datapack.c writes them */
  const u8 *data_init;

  /* the module's text, which FuncRefTemplate.code is from, and the types
     its functions have */
  const u8 *text_base;
  const FuncTypeDesc *ftypes;

  /* the stack-switching instructions, which compiled code names by their
     index here (warmc_cont_op): present only in the descriptor of a module
     that has any, the one whose code calls warmc_cont_op */
  u32 ncont_sites, cont_pad;
  const struct ContSite *cont_sites;
} ModuleDesc;

/* A stack-switching instruction, as the runtime carries it out: its op
   (CONT_NEW .. CONT_SWITCH, rt/cont.inc), the tag it suspends, switches or
   throws (an index of the module's), how many values it takes and gives
   back on its way through, and their kinds (CK_I32 .. CK_REF), and its
   handlers: kind 0 (on $t $l) and kind 1 (on $t switch).  The kinds and
   handlers are where the offsets from the site say. */
#define CONT_SITE_BYTES 32u
enum { CONT_NEW = 0, CONT_BIND, CONT_SUSPEND, CONT_RESUME, CONT_RESUME_THROW,
       CONT_RESUME_THROW_REF, CONT_SWITCH };
enum { CK_I32 = 0, CK_I64, CK_F32, CK_F64, CK_V128, CK_REF };
typedef struct { u32 kind, tag; } ContHandler;
typedef struct ContSite {
  u8 op, pad[3];
  u32 tag;
  u32 nin, nout, nhandlers;
  i32 in_kinds, out_kinds, handlers;
} ContSite;
_Static_assert(sizeof(ContSite) == CONT_SITE_BYTES, "ContSite is CONT_SITE_BYTES");
static inline const u8 *cs_in_kinds(const ContSite *s) {
  return (const u8 *)s + s->in_kinds;
}
static inline const u8 *cs_out_kinds(const ContSite *s) {
  return (const u8 *)s + s->out_kinds;
}
static inline const ContHandler *cs_handlers(const ContSite *s) {
  return (const ContHandler *)(const void *)((const u8 *)s + s->handlers);
}

/* the stack-switching instruction at site of vm's module, its operands in
   the slots at area (sixteen bytes each), where what it gives back is put:
   0 for its own way on, 1 + k for its handler k (rt/start.S) */
u32 warmc_cont_op(WarmInstance *vm, u32 site, u64 *area);

#define WARMC_ASSERT_OFF(type, field, n) \
  _Static_assert(__builtin_offsetof(type, field) == (n), \
                 #type "." #field " moved; update test/check_macho.py "\
                 "and test/check_elf.py")
WARMC_ASSERT_OFF(ModuleDesc, nexport, 44);
WARMC_ASSERT_OFF(ModuleDesc, exports, 88);
WARMC_ASSERT_OFF(ModuleDesc, nfuncrefs, 108);
WARMC_ASSERT_OFF(ModuleDesc, funcrefs, 112);
WARMC_ASSERT_OFF(ModuleDesc, nimported_funcs, 124);
WARMC_ASSERT_OFF(ModuleDesc, custom, 240);
WARMC_ASSERT_OFF(ExportDesc, name, 0);
WARMC_ASSERT_OFF(ExportDesc, name_len, 8);
WARMC_ASSERT_OFF(ExportDesc, kind, 12);
WARMC_ASSERT_OFF(ExportDesc, index, 16);
WARMC_ASSERT_OFF(ExportDesc, nparams, 20);
WARMC_ASSERT_OFF(ExportDesc, nresults, 24);
WARMC_ASSERT_OFF(ExportDesc, ptypes, 32);
WARMC_ASSERT_OFF(ExportDesc, rtypes, 40);
_Static_assert(sizeof(ExportDesc) == 80,
               "ExportDesc size changed; update test/check_macho.py "
               "and test/check_elf.py");
_Static_assert(sizeof(FuncRefTemplate) == 8, "FuncRefTemplate size changed; update test/check_macho.py");
WARMC_ASSERT_OFF(ModuleDesc, text_base, 256);

WARMC_ASSERT_OFF(FuncUnwind, code_len, 8);
WARMC_ASSERT_OFF(FuncUnwind, saved, 28);
WARMC_ASSERT_OFF(FuncUnwind, nsites, 32);
WARMC_ASSERT_OFF(FuncUnwind, ngcsites, 36);
WARMC_ASSERT_OFF(FuncUnwind, sites, 40);
WARMC_ASSERT_OFF(FuncUnwind, clauses, 48);
WARMC_ASSERT_OFF(FuncUnwind, gcsites, 56);
_Static_assert(sizeof(FuncUnwind) == 64,
               "FuncUnwind size changed; update src/module_data.c");

WARMC_ASSERT_OFF(GcTypeInfo, rtt, 0);
WARMC_ASSERT_OFF(GcTypeInfo, refoffs, 4);
WARMC_ASSERT_OFF(GcTypeInfo, fields, 8);
WARMC_ASSERT_OFF(GcTypeInfo, body_size, 12);
WARMC_ASSERT_OFF(GcTypeInfo, nrefs, 16);
WARMC_ASSERT_OFF(GcTypeInfo, nfields, 20);
WARMC_ASSERT_OFF(GcTypeInfo, kind, 24);
WARMC_ASSERT_OFF(GcTypeInfo, elem_is_ref, 25);
WARMC_ASSERT_OFF(GcTypeInfo, hdr_size, 26);
_Static_assert(sizeof(GcTypeInfo) == 28, "GcTypeInfo size changed; update src/module_data.c");

extern const ModuleDesc warmc_module;

extern const ModuleDesc *const *warmc_modules;
extern const char *const *warmc_module_names;
extern const unsigned warmc_nmodules;

typedef struct {

  unsigned inst;
  const char *name;

  const char *host;
} CompBind;

typedef struct {
  const ModuleDesc *md;

  const CompBind *binds;
} CompInstDesc;

typedef struct {
  const char *name;
  unsigned inst;
  const char *export_name;
} CompExportDesc;

typedef struct {
  unsigned ninsts, nexports;
  const CompInstDesc *insts;
  const CompExportDesc *exports;
} ComponentDesc;

extern const ComponentDesc *const warmc_component;

/* What one import is bound to at instantiation: with code, a host function
   called with inst as its context, or with the instance being made when
   self is set (WASI's, which read its memory, from its start function on);
   without, the export of inst named name; all zero, the module registered
   under the import's module name. */
typedef struct {
  WarmInstance *inst;
  const char *name;

  void *code;
  int self;
} WarmBinding;
WarmInstance *warmc_instantiate_bound(const ModuleDesc *md, const WarmBinding *binds);
WarmInstance *warmc_instantiate_bound_catching(const ModuleDesc *md,
                                               const WarmBinding *binds,
                                               u32 *err);
/* the same, and on failure the instance left registered, linked as far as
   it got, in *partial (0 when there is none) */
WarmInstance *warmc_instantiate_bound_catching_p(const ModuleDesc *md,
                                                 const WarmBinding *binds,
                                                 u32 *err,
                                                 WarmInstance **partial);

/* What the library face (rt/lib.c) needs of the platform layer in rt.c. */
int warmc_rt_library_mode(void);
void warmc_rt_set_stack_limit(u64 limit);
void warmc_rt_wait(u32 *w, u32 expect);
void warmc_rt_wake(u32 *w);
u64 warmc_rt_thread_id(void);
void warmc_rt_stack_bounds(u64 *lo, u64 *hi);
void *warmc_rt_zalloc(u64 bytes);

extern void *(*warmc_host_lookup)(const char *name);

void warmc_component_instantiate(void);
/* the same, returning the trap or link failure that stops it, or 0 */
u32 warmc_component_instantiate_catching(void);
WarmInstance *warmc_component_export(const char *name, const ExportDesc **out);

/* A resource's handle is the number of its entry in the program's table,
   which holds beside the representation whose kind of resource it is: a
   call given a handle of another kind traps.  The kinds a component
   defines are numbered from 0 by the linker (src/clink.c), fewer of them
   than the component has bytes; a host numbers its own from WARMC_RES_HOST,
   so that no handle a component made of its own resource -- whose
   representation is a number it chose -- is ever one of the host's, whose
   representation the host made and trusts. */
#define WARMC_RES_HOST 0x80000000u
u32 warmc_res_new(u32 rt, u64 rep);
u64 warmc_res_rep(u32 rt, u32 h);
u64 warmc_res_drop(u32 rt, u32 h, u32 *owned);
u32 warmc_res_lower_own(u32 rt, u64 rep);
u32 warmc_res_lower_borrow(u32 rt, u64 rep);
u64 warmc_res_lift_own(u32 rt, u32 h);
u64 warmc_res_lift_borrow(u32 rt, u32 h);
void warmc_res_release(u32 rt, u32 h);

#define INSTANCE_GLOBALS_OFF 96

#define INSTANCE_GC_BARRIER_OFF 64

#define INSTANCE_GLOBAL_SIZE 16
#define INSTANCE_IMPORT_OFF(nglobals) \
  (INSTANCE_GLOBALS_OFF + INSTANCE_GLOBAL_SIZE * (nglobals))

#define INSTANCE_TABLE_OFF(nglobals, nimpfuncs) \
  (INSTANCE_IMPORT_OFF(nglobals) + 16u * (nimpfuncs))
#define INSTANCE_MEM_OFF(nglobals, nimpfuncs, ntables) \
  (INSTANCE_TABLE_OFF(nglobals, nimpfuncs) + 16u * (ntables))

#define INSTANCE_FUNCREF_OFF(nglobals, nimpfuncs, ntables, nmemories) \
  (INSTANCE_MEM_OFF(nglobals, nimpfuncs, ntables) + 16u * (nmemories))

WarmInstance *warmc_instantiate(const ModuleDesc *md);
void warmc_register(const char *name, WarmInstance *inst);
const ExportDesc *warmc_find_export(WarmInstance *inst, const char *name);

void warmc_register_n(const char *name, u32 len, WarmInstance *inst);
const ExportDesc *warmc_find_export_n(WarmInstance *inst, const char *name,
                                      u32 len);

FuncRef warmc_export_func(WarmInstance *inst, const ExportDesc *e);
u64 *warmc_global_cell(WarmInstance *inst, u32 index);

WarmInstance *warmc_instantiate_catching(const ModuleDesc *md, u32 *err);
u32 warmc_invoke_catching(void *fn, WarmInstance *vm, const u64 *iargs,
                          const u64 *fargs, u64 *retbuf);
const char *warmc_trap_name(u32 code);
/* A module's custom sections named name: how many it carries, and the
   index-th one's payload into *data and *size -- NULL and 0 when there is
   no index-th. */
usz warmc_custom_section(const ModuleDesc *md, const char *name, usz index,
                         const u8 **data, usz *size);
long warmc_rt_write(int fd, const void *buf, usz n);
long warmc_rt_read(int fd, void *buf, usz n);

u64 warmc_rt_nanos(int realtime);

int warmc_rt_random(void *buf, usz n);
char **warmc_rt_environ(void);
__attribute__((noreturn)) void warmc_rt_exit(int code);

void warmc_report_run(WarmInstance *inst);

extern void (*warmc_gcth_tests)(void);
extern void (*warmc_report_extra)(WarmInstance *inst);
void warmc_rt_report(WarmInstance *inst);

u32 warmc_bind_import(WarmInstance *v, const char *module, const char *name,
                      void *code, WarmInstance *self);

/* The instance --wasi's host made of the program, once it has made it: what
   C called from the program (a --native-module's functions) calls back into
   the program through, with warmc_find_export and warmc_invoke. */
extern WarmInstance *warmc_wasi_instance;

enum {
  TRAP_UNREACHABLE = 1,
  TRAP_MEM_OOB = 2,
  TRAP_DIV_ZERO = 3,
  TRAP_DIV_OVERFLOW = 4,
  TRAP_INDIRECT_OOB = 5,
  TRAP_INDIRECT_NULL = 6,
  TRAP_INDIRECT_TYPE = 7,
  TRAP_BAD_CONVERSION = 8,
  /* no trap of wasm's: something the optimiser took for granted did not
     hold, which only a program compiled with WARMC_CHECK_TYPES tests */
  TRAP_ASSUMED = 9,
  TRAP_TABLE_OOB = 10,
  TRAP_STACK_OVERFLOW = 11,
  TRAP_NULL_REF = 12,

  TRAP_UNCAUGHT_EXN = 13,

  TRAP_HEAP_OOM = 14,

  TRAP_ARRAY_OOB = 15,

  TRAP_CAST = 16,

  /* stack switching's: a null continuation, one already resumed, bound or
     switched to, and a suspension no handler takes */
  TRAP_NULL_CONT = 17,
  TRAP_CONT_CONSUMED = 18,
  TRAP_UNHANDLED_TAG = 19,

  TRAP_LINK = 100,

  /* a host function's: the C API (src/capi.c) raised it, and keeps what it
     says */
  TRAP_HOST = 101
};

typedef struct {

  u32 w;
  u32 hdr_len;
  u64 hdr_pad;
  const void *tag;
  u64 nvals;
  u64 vals[];
} WarmExn;

#define EXN_VALS_OFF 32u
_Static_assert(__builtin_offsetof(WarmExn, vals) == EXN_VALS_OFF,
               "the exception payload moved; update EXN_VALS_OFF in src/warmc.h");

typedef struct { u64 gpr[10]; u64 fpr[8]; } WarmRegs;

void warmc_throw(WarmInstance *vm, u32 tag, const u64 *payload, u32 nvals);
void warmc_throw_ref(WarmExn *exn);

__attribute__((noreturn))
void warmc_resume(u64 sp, u64 pad, WarmExn *exn, u64 slot,
                  const u64 *gpr, const u64 *fpr);

enum { VT_I32 = 0x7f, VT_I64 = 0x7e, VT_F32 = 0x7d, VT_F64 = 0x7c,
       VT_V128 = 0x7b, VT_REF = 0x70 };

#define WARMC_INVOKE_OUTGOING 512

#define WARMC_FARGS_WORDS  16

#define WARMC_RET_MAX_RESULTS 16

#define WARMC_RET_X0       0
#define WARMC_RET_V0       2
#define WARMC_RET_SCRATCH  4

#define WARMC_RET_MULTI(i) (WARMC_RET_SCRATCH + 2u * (i))
#define WARMC_RETBUF_WORDS (WARMC_RET_SCRATCH + 2u * WARMC_RET_MAX_RESULTS)

void warmc_invoke(void *fn, WarmInstance *vm, const u64 *iargs,
                  const u64 *fargs, u64 *retbuf);

/* A callee with more parameters than its argument registers carry -- 3
   ints and 4 floats on x64, 7 ints after the instance and 8 floats on
   arm64 -- reads the rest from its incoming stack slots, which
   warmc_invoke cannot populate.  These variants also copy a caller-built
   image of those slots, in parameter order, of each parameter past its
   class's register ceiling:
     x64:   8 bytes per scalar and an aligned 16 per v128, at most
            WARMC_X64_STACK_BYTES of it (the rest is not copied);
     arm64: 16 bytes per parameter, a scalar in the low 8, any length, a
            multiple of 16. */
#define WARMC_X64_STACK_BYTES 480
#define WARMC_A64_STACK_SLOT 16
void warmc_invoke_s(void *fn, WarmInstance *vm, const u64 *iargs,
                    const u64 *fargs, u64 *retbuf,
                    const u64 *stk, u64 stk_bytes);
u32 warmc_invoke_catching_s(void *fn, WarmInstance *vm, const u64 *iargs,
                            const u64 *fargs, u64 *retbuf,
                            const u64 *stk, u64 stk_bytes);

void warmc_trap(u32 code);
void warmc_unreached(void);

#endif

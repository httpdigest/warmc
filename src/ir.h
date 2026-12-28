#ifndef WARMC_IR_H
#define WARMC_IR_H

#include "warmc.h"

typedef uint32_t Ref;
#define REF_NONE 0xffffffffu

typedef enum {
  I_PARAM,
  I_CONST,

  I_ADD, I_SUB, I_MUL, I_DIVS, I_DIVU, I_REMS, I_REMU,

  I_MULHU, I_MULHS,
  I_AND, I_OR, I_XOR, I_SHL, I_SHRS, I_SHRU, I_ROTL, I_ROTR,
  I_CLZ, I_CTZ, I_POPCNT,

  I_BSWAP,
  /* the bits reversed, which arm64 has an instruction for (ir_has_bitrev) */
  I_BITREV,

  I_EQ, I_NE, I_LTS, I_LTU, I_GTS, I_GTU, I_LES, I_LEU, I_GES, I_GEU, I_EQZ,

  I_FADD, I_FSUB, I_FMUL, I_FDIV, I_FMIN, I_FMAX, I_FCOPYSIGN,
  I_FABS, I_FNEG, I_FSQRT, I_FCEIL, I_FFLOOR, I_FTRUNC, I_FNEAREST,
  /* a * b + c rounded once, which only -ffma makes (pass_fma); imm 1 is
     c - a * b and imm 2 a * b - c */
  I_FMA,
  I_FEQ, I_FNE, I_FLT, I_FGT, I_FLE, I_FGE,

  I_WRAP, I_EXTENDS, I_EXTENDU,
  I_TRUNCS, I_TRUNCU, I_TRUNC_SATS, I_TRUNC_SATU,
  I_CONVERTS, I_CONVERTU, I_DEMOTE, I_PROMOTE, I_REINTERPRET,
  I_EXT8S, I_EXT16S, I_EXT32S,

  I_LOAD, I_STORE,
  I_MEM_SIZE, I_MEM_GROW, I_MEM_COPY, I_MEM_FILL, I_MEM_INIT, I_DATA_DROP,

  I_GLOBAL_GET, I_GLOBAL_SET,

  I_SELECT,
  I_CALL,
  I_CALL_INDIRECT,

  I_CALL_REF,

  I_RETURN_CALL,
  I_RETURN_CALL_INDIRECT,
  I_RETURN_CALL_REF,
  I_RESULT,

  I_TRAP,
  I_TRAP_IF,

  I_TABLE_GET, I_TABLE_SET, I_TABLE_SIZE, I_TABLE_GROW,
  I_TABLE_FILL, I_TABLE_COPY, I_TABLE_INIT, I_ELEM_DROP,
  I_REF_NULL, I_REF_IS_NULL, I_REF_FUNC,

  I_MEM_ADDR,

  I_BOUNDS_CHECK,

  I_MEM_PTR,

  I_MEM_BASE,

  I_VLOAD,
  I_VSTORE,
  /* stream VLDN_S(imm2) of VLDN_M(imm2) interleaved ones, in lanes
     VLDN_LANE(imm2), from the VLDN_M(imm2) vectors at a[0] + imm: the
     lanes s, s + m, s + 2m ... of them, which only the vectoriser makes
     (arm64's ld3 and ld4, which load all m streams at once) */
  I_VLDN,
  I_VADD, I_VSUB, I_VMUL, I_VAND, I_VOR, I_VXOR,
  I_VSMAX, I_VSMIN, I_VUMAX, I_VUMIN,

  I_VUZP1, I_VUZP2, I_VZIP1, I_VZIP2,

  I_VCMP,
  I_VSEL,
  I_VSHL, I_VSHRU, I_VSHRS,
  I_VFADD, I_VFSUB, I_VFMUL, I_VFDIV, I_VFMIN, I_VFMAX,
  I_VFNEG, I_VFABS, I_VFSQRT,
  I_VSPLAT,
  I_VREDUCE,

  I_VNOT, I_VANDNOT,
  I_VNEG, I_VABS, I_VPOPCNT,
  /* the bytes of each lane (imm2) reversed: a lane's bswap, which only the
     vectoriser makes -- wasm has no instruction for it */
  I_VREV,
  I_VADDSATS, I_VADDSATU, I_VSUBSATS, I_VSUBSATU,
  /* a lane shifted left by the amount in the other vector's lane, stuck at
     the lane's top where a bit would be lost (a64 uqshl; ir_vec_shl_sat) */
  I_VSHLSATU,
  I_VAVGRU,
  I_VQ15MULR,
  I_VDOT,

  I_VEXTADD, I_VEXTMUL, I_VEXTEND, I_VNARROW,
  /* a[0] + VEXTMUL(a[1], a[2]) with VEXTMUL's imm and imm2, and the high
     half of each lane imm2 of a[0] + a[1], narrowed, then of a[2] + a[3]
     (addhn, addhn2): the vectoriser's, for lanes computed twice as wide as
     the loop's bytes or halfwords */
  I_VEXTMLA, I_VADDHN,

  I_VSHLV, I_VSHRUV, I_VSHRSV,
  I_VANYTRUE, I_VALLTRUE, I_VBITMASK,
  I_VEXTRACTS, I_VEXTRACTU,
  I_VREPLACE,
  I_VSHUFFLE,
  I_VSWIZZLE,
  I_VFPMIN, I_VFPMAX,
  I_VFCEIL, I_VFFLOOR, I_VFTRUNC, I_VFNEAREST,

  I_VTRUNCSAT, I_VCONVERT,
  I_VDEMOTE, I_VPROMOTE,

  I_VFMADD,

  I_VDOTI7, I_VDOTI7ADD,

  I_THROW, I_THROW_REF,

  I_EXN_OBJ, I_EXN_PAYLOAD,

  I_MEM_LIMIT,

  I_STRUCT_NEW,
  I_FIELD_GET,
  I_FIELD_SET,

  I_ARRAY_NEW,

  I_ARRAY_NEW_SEG,

  I_ARRAY_OP,

  I_ARRAY_GET,
  I_ARRAY_SET,
  I_ARRAY_LEN,
  /* args: an array -> the native address of its element 0, imm past its
     header: a byte array's bytes for a native import's C function, which
     reads or writes them where they are (ir_build.c native_args).  Valid
     until the next safepoint -- the collector may move the array then --
     so it has an effect: nothing moves it from just before its call. */
  I_ARRAY_DATA,
  /* args: an array, an i32 -> the address of the element of that number, as
     a plain number without the reference's colour: imm past the array's own
     address, elements of 1 << imm2 bytes.  Neither bound nor null is looked
     at.  The collector may move the array at the next safepoint, so this has
     an effect as I_ARRAY_DATA has; the vector loop it is made ahead of has
     no safepoint, and nothing reads it after. */
  I_ELEM_PTR,

  I_GC_LAB_OPEN,
  I_GC_LAB_FLUSH,

  I_GC_BADMASK,

  I_REF_TEST,
  /* ref.test of a concrete type in a module no other module's object can
     reach (Module.gc_sealed), decided inline from the object's type slot
     with no runtime call; codegen turns the I_REF_TESTs it can decide so
     into these just before instruction selection (codegen_seal_tests) */
  I_REF_SLOT,

  I_REF_CONVERT,
  I_REF_I31,
  I_I31_GET,

  /* any.convert_extern and extern.convert_any: a reference the host made
     carries the host tag while it is an anyref, so that no type test takes
     it for an object or an i31 (warmc_any_of_extern, rt.c) */
  I_ANY_OF_EXTERN, I_EXTERN_OF_ANY,

  /* A stack-switching instruction, the module's site imm
     (module_cont_sites), its operands the args: a call of the runtime
     (warmc_cont_op) that may run any code before it returns, and may throw.
     Its value is the way it goes on: 0 its own, 1 + k its handler k.  What
     it gives back is read by I_CONT_GETs (imm the value's index) after it,
     before anything else may run: in the block after it, or in the one its
     dispatch goes to. */
  I_CONT_OP, I_CONT_GET,

  /* The value of its operand, in a location of its own: what the spiller
     makes (regalloc.inc ra2_spill, -fra2) for a value's copy in a slot,
     a reload of it into a register, or a constant made again near its
     use.  Instruction selection moves, loads or stores as the two
     locations say; nothing before it makes one. */
  I_COPY,

  /* A call of box function imm (Module.box): its one argument, as an object.
     It writes nothing anything else reads, and one not used can go; but two
     of it are two objects, or one, as the function has it, so none is made
     of two, and none twice.  The object may be new, or an old one, and
     making it may collect.  Only the passes from ir_build to opt.c's
     box_expand see one. */
  I_BOX,

  I_NOP,
  I_OP_COUNT
} IrOp;

/* No array has more elements than this (rt/rt.c gc_alloc). */
#define ARRAY_MAX_LEN 0x7fffffffu

/* (the size and the sign are where a load's are, MEMF_SIZE and MEMF_SIGNED) */
#define GCF_SIZE(x)  ((x) & 7u)
#define GCF_SIGNED   8u
#define GCF_NULLCHK  16u

#define GCF_INIT     32u

#define GCF_NOBOUND  512u

#define GCF_NOBAR    64u

#define GCF_MASKARG  128u

/* an array.get or array.set whose bounds check takes its array's length
   from its last operand, an i32 (opt.c pass_bound_lens): where the check
   would load it.  The barrier's mask, where there is one, comes before. */
#define GCF_LENARG   1024u

/* an array.get or array.set with one operand more right after its own (the
   third of a get, the fourth of a set): the value its index is k less
   than, k the number of elements its array's header is long (opt.c
   pass_array_bias) -- the element is at the array's address plus that
   value times the element's size */
#define GCF_BIASARG  2048u
#define GCF_BIAS_AT(op) ((op) == I_ARRAY_SET ? 3u : 2u)

#define GCA_CACHED   (1u << 31)

#define ARRO_FILL      0u
#define ARRO_COPY      1u
#define ARRO_INIT_DATA 2u
#define ARRO_INIT_ELEM 3u
#define ARRO_KIND(x)   ((uint32_t)((x) & 3u))
#define ARRO_SEG(x)    ((uint32_t)((x) >> 2))
#define ARRO_MK(k, seg) ((uint64_t)(k) | ((uint64_t)(seg) << 2))

/* A ref.test's imm: the runtime's kind and the target's subtyping depth,
   which are what the runtime is asked, and the heap type tested for, which is
   what the optimiser compares one test's proof with another's. */
#define RTEST_KIND(x)  ((uint32_t)((x) & 0xffu))
#define RTEST_DEPTH(x) ((uint32_t)(((x) >> 8) & 0xffffffu))
#define RTEST_HEAP(x)  ((HeapType)(int32_t)(uint32_t)((x) >> 32))
#define RTEST_MK(kind, depth, ht)                                    \
  ((uint64_t)(kind) | ((uint64_t)(depth) << 8) |                     \
   ((uint64_t)(uint32_t)(ht) << 32))

#define VLANE_I8   0u
#define VLANE_I16  1u
#define VLANE_I32  2u
#define VLANE_I64  3u
#define VLANE_F32  4u
#define VLANE_F64  5u
#define VLANE_IS_FLOAT(x) ((x) >= VLANE_F32)
#define VLANE_SIZE(x)     ((int)(VLANE_IS_FLOAT(x) ? (x) - VLANE_F32 + 2u : (x)))
#define VLDN_IMM2(lane, s, m) ((uint64_t)(lane) | (uint64_t)(s) << 8 | (uint64_t)(m) << 16)
#define VLDN_LANE(x)      ((uint32_t)(x) & 0xffu)
#define VLDN_S(x)         ((uint32_t)((x) >> 8) & 0xffu)
#define VLDN_M(x)         ((uint32_t)((x) >> 16) & 0xffu)
/* a vector load's or store's imm2: what it reads or writes is not linear
   memory but elements of an array, off a pointer I_ELEM_PTR made */
#define VMEM_ELEMS        (1u << 24)

#define MEMF_SIZE(x)   ((x) & 7u)
#define MEMF_SIGNED    8u
#define MEMF_NOCHECK   16u
#define MEMF_MEM_SHIFT 32
#define MEMF_MEM(x)    ((uint32_t)((uint64_t)(x) >> MEMF_MEM_SHIFT))
#define MEMF_MK(sz, sg) ((uint64_t)((sz) | ((sg) ? MEMF_SIGNED : 0)))
#define MEMF_MK_AT(sz, sg, mem) \
  (MEMF_MK(sz, sg) | ((uint64_t)(uint32_t)(mem) << MEMF_MEM_SHIFT))

typedef struct {
  uint16_t op;
  uint8_t flags;   /* IRF_* */
  ValType type;
  uint32_t nargs;
  uint32_t args_off;
  uint64_t imm;
  uint64_t imm2;
  uint32_t block;
} Inst;

/* An instruction made nothing: no op, and no operands either, which every
   count of a value's uses would otherwise take for readers */
static inline void ir_make_nop(Inst *in) { in->op = I_NOP; in->nargs = 0; }

/* a direct call pass_devirt made, which a later inline round looks at */
#define IRF_DEVIRT 1u
/* a call through a class initializer's global in the copy of a loop that
   runs only until the initializer has run, which pass_once leaves */
#define IRF_ONCE_SLOW 2u
/* the call a partial inline's slow way makes of the function whose start it
   took in (inline.c pinl_build): taken in partially no more */
#define IRF_PARTIAL_SLOW 4u
/* a call of a box function that was an I_BOX until inlining was over
   (opt.c box_expand): one of any other origin is not inlined, as an I_BOX
   says nothing of the globals such a body reads (inline.c) */
#define IRF_BOX 8u
/* a vector loop's load whose range the loop's guard did not test against
   the memory's size: past the memory's end a guard page traps it, which is
   an effect though nothing reads what it loads (opt.c vectorize_one) */
#define IRF_TRAPS 16u

/* an I_RETURN_CALL's imm2: the jump of a shrink-wrapped function's start
   to its own full body (codegen.c sw_start), which codegen_commit_function
   places after the start and points the branch at */
#define RCALL_FULL 1u

typedef struct {
  uint32_t target;
  Ref *args;
  uint32_t nargs, cap;
  bool eh;
  /* rarely taken: a branch hint said so (metadata.code.branch_hint) */
  bool cold;
} Edge;

typedef enum { T_NONE, T_JUMP, T_BRIF, T_BRTABLE, T_RETURN, T_TRAP } TermKind;

typedef struct {
  Ref *params; uint32_t nparams, cap_params;
  uint32_t *insts; uint32_t ninsts, cap_insts;

  uint8_t term;
  Ref term_arg;
  uint64_t term_imm;
  Edge *succs; uint32_t nsuccs, cap_succs;
  Ref *ret_args; uint32_t nret, cap_ret;

  uint32_t *preds; uint32_t npreds, cap_preds;

  bool sealed, filled, reachable;

  bool diverges;

  /* Code that runs only on a path the compiler made rare: the copy node
     splitting gives a dispatch, which Go enters only when a goroutine
     resumes.  Its loop depth is the copied loop's, but its uses are not hot. */
  bool cold;

  /* Emitted after the function's other blocks, out of the way of the hot
     path: entered only by branches, never by falling through.  Go's resume
     table (pass_go_resume), which only a resume reaches. */
  bool outline;

  bool is_pad;
  /* its branch tests one side of an and or an or, the other side another
     block's (opt.c pass_test_chain): a null test here is no bare one
     (ir_test_bare_null), but part of the test the two make */
  bool chained;
  /* a loop versioned for its bounds checks (opt.c pass_bce_version), the
     original or the copy: versioned no more */
  bool bver;
  uint8_t pad_kind;
  uint32_t pad_tag;
  uint32_t rpo;
  uint32_t loop_depth;
  uint32_t idom;

  uint32_t dom_in, dom_out;
} Block;

typedef struct {
  Module *m;
  uint32_t func_index;
  CompType *sig;

  Inst *insts; uint32_t ninsts, cap_insts;
  Ref *argpool; uint32_t nargpool, cap_argpool;

  Block *blocks; uint32_t nblocks, cap_blocks;
  uint32_t entry;

  uint32_t *kb_epoch;
  /* order_once's working arrays, kept from one ordering to the next */
  uint32_t *ord_tmp;
  size_t ord_tmp_cap;
  /* each block's innermost loop's header (UINT32_MAX outside every loop),
     as the last ordering's loop walk found it: for its second ordering's
     layout (ir.c dfs_defer_exit) */
  uint32_t *loop_head;
  uint32_t cap_loop_head;
  /* the exits the layout's order deferred (ir_emit_order) */
  uint32_t ord_defers;
  uint64_t *kb_bits;
  size_t kb_cap;
  uint32_t kb_gen;

  uint32_t *order_sig, *order_sig_new;
  size_t order_sig_len, order_sig_cap;
  bool order_sig_valid;
  /* every cycle of the graph the last ir_order ordered has one way in, its
     header: no retreating edge goes to a block that does not dominate the
     block it leaves */
  bool reducible;
  /* What jump threading has done to the graph since the last ordering, for
     ir_order_threaded: each edge it sent to a fresh block (three numbers:
     the edge's source, the block it went to, the fresh one), and each fresh
     block with the one whose ways out it has (two).  The blocks the last
     ordering saw, and whether the dominator intervals are older than the
     dominators. */
  uint32_t *thr_edges; uint32_t nthr_edges, cap_thr_edges;
  uint32_t *thr_copies; uint32_t nthr_copies, cap_thr_copies;
  uint32_t ord_nblocks;
  bool dom_stale;
  bool order_whole;   /* what the last ordering found is all that ir_order finds */

  uint32_t nlocals;
  ValType *local_types;

  uint32_t npads;

  Ref *curdef;
  uint32_t curdef_stride;
  size_t cap_curdef;

  Ref *subst;

  uint32_t *order; uint32_t norder, cap_order;

  /* The bytes each small loop the arm64 back end aligned turned out to
     take, by header block, from one emission for the next (see fit_pad in
     isel.c); NULL when not measured. */
  uint16_t *loop_bytes;
  /* Where, mod 64, the function goes for those loops to fit with the least
     padding run on their entry (isel.c loop_phase), from the same emission
     for the next; 0 when not measured. */
  uint8_t loop_phase;
  /* Of a loop's header whose latch ir_emit_order lays out above it, that
     latch, the loop's first block; UINT32_MAX for every other block.  Set
     by each ir_emit_order. */
  uint32_t *loop_top;
  /* The arm64 back end's test-bit branches, which reach 32 KiB, made as a
     tst and a b.cond: set by an emission one of whose did not reach, for the
     next (isel.c br_patch); cleared after each function. */
  bool no_tbz;
  /* The register allocation a first emission made, kept for the second when
     only the loops' padding differs between them (isel.c); ra_keep_drop
     frees it if the second does not take it. */
  void *ra_keep;
  void (*ra_keep_drop)(void *);
  /* What ir_compact found before renumbering, for the few code-generation
     decisions that read the whole instruction array rather than the code:
     how many instructions there were, the most arguments any had, and
     whether a dropped one was a safepoint or of reference type.  0 and
     false when the function was not compacted. */
  uint32_t made_insts, made_maxargs;
  bool ghost_safepoint, ghost_ref;
  /* opt.c pass_key_split: the instructions the function's reachable
     blocks held when it first ran, twice which its copies may not take it
     past */
  uint32_t ks_base;

  /* opt.c's cleanup rounds: ir_gen moves on whenever a pass changes the
     function, and uc is the use counts (count_uses) of the function as it
     was at uc_gen, which a pass of the round that counts before it changes
     anything shares; uc_pass is the pass the round is running, -1 outside */
  uint64_t ir_gen, uc_gen;
  uint32_t *uc;
  uint32_t uc_n, uc_cap;
  /* the instructions the fold pass's use counts cover: those there were
     when it started (opt.c pass_fold) */
  uint32_t fold_n;
  /* the divisions whose sign has been asked for are below this one (opt.c
     pass_div_sign) */
  uint32_t div_n;
  int uc_pass;
  /* which opcodes the function's instructions have, made at ops_gen; the
     cleanup pass the round is running (run_pass), -1 outside */
  uint64_t ops_gen;
  uint64_t ops[(I_OP_COUNT + 63) / 64];
  bool ops_ok;
  int run_pass;

  struct IrChunk *chunks;
  char *bump;
  size_t bump_left;
  /* the size of the last chunk started for filling, which the next doubles */
  size_t bump_cap;

  /* The spiller (regalloc.inc ra2_spill) has rewritten the function, and
     which of its values are copies in a slot, which the allocator then
     takes no register for (ra2_mem, ra2_nmem long) */
  bool ra2_done;
  /* the spiller and its own assignment are tried on it (codegen.c's
     portfolio, produce_whole) */
  bool ra2_try;
  uint8_t *ra2_mem;
  uint32_t ra2_nmem;
  /* of a copy or a block's param the spiller's renaming made of a value
     the selection takes by its op -- a mem_base, the barrier's mask -- that
     value (one of its copies, which all make the same), REF_NONE for the
     rest (ra2_of, ra2_nof long; isel_core.inc ra2_source) */
  Ref *ra2_of;
  uint32_t ra2_nof;
  /* per block, how often the spiller's estimate has it run (ra_spill.inc
     ra2_freqs; ra2_nfreq long), which its assignment weighs by */
  double *ra2_freq;
  uint32_t ra2_nfreq;
  uint8_t *ra2_dbg;
} IrFunc;

void *ir_alloc(IrFunc *f, size_t n);
void *ir_grow(IrFunc *f, void *p, size_t oldn, size_t newn);

bool ir_dom_range(const IrFunc *f, uint32_t a, uint32_t b);
bool ir_dom_walk(const IrFunc *f, uint32_t a, uint32_t b);
bool ir_dominates_checked(const IrFunc *f, uint32_t a, uint32_t b);

IrFunc *ir_new(Module *m, uint32_t func_index);
void ir_free(IrFunc *f);

uint32_t ir_new_block(IrFunc *f);
Ref ir_add_param(IrFunc *f, uint32_t block, ValType t);
Ref ir_emit(IrFunc *f, uint32_t block, IrOp op, ValType type,
            const Ref *args, uint32_t nargs, uint64_t imm, uint64_t imm2);
/* The same into a block that has its ways on already: ahead of the call that
   ends it where a handler stands behind that call, which stays the block's
   last (ir_verify, and instruction selection, which gives the handler to the
   last).  The instruction reads neither that call's result nor what it may
   write. */
Ref ir_emit_at_end(IrFunc *f, uint32_t block, IrOp op, ValType type,
                   const Ref *args, uint32_t nargs, uint64_t imm, uint64_t imm2);
Ref ir_const(IrFunc *f, uint32_t block, ValType t, uint64_t bits);

static inline Inst *ir_inst(IrFunc *f, Ref r) { return &f->insts[r]; }
static inline Ref *ir_args(IrFunc *f, Ref r) {
  return &f->argpool[f->insts[r].args_off];
}

Ref ir_resolve(IrFunc *f, Ref r);
void ir_replace(IrFunc *f, Ref from, Ref to);
void ir_apply_subst(IrFunc *f);

void ir_add_edge(IrFunc *f, uint32_t from, uint32_t to, const Ref *args, uint32_t nargs);

void ir_add_eh_edge(IrFunc *f, uint32_t from, uint32_t to);

bool ir_block_has_eh(const IrFunc *f, uint32_t bi);
/* Whether an instruction may raise to a handler: what a block with an edge
   to one ends in */
static inline bool ir_op_raises(uint16_t op) {
  return op == I_CALL || op == I_CALL_INDIRECT || op == I_CALL_REF ||
         op == I_THROW || op == I_THROW_REF || op == I_CONT_OP;
}
void ir_recompute_preds(IrFunc *f);

typedef struct { uint32_t *off, *src, *si; } IrEdgeIdx;
IrEdgeIdx ir_edge_index(IrFunc *f);
void ir_edge_index_free(IrEdgeIdx *x);
void ir_order(IrFunc *f);
void ir_order_light(IrFunc *f);
/* ir_order_light after jump threading, which says what it did since the
   last ordering: block z made with model's ways out (all of them or some,
   one to a block copied too going to its copy), and src's edge that went
   to old now going to z, old being z's model or a block that only jumps
   to it. */
void ir_thread_copy(IrFunc *f, uint32_t z, uint32_t model);
void ir_thread_edge(IrFunc *f, uint32_t src, uint32_t old, uint32_t z);
void ir_order_threaded(IrFunc *f);
/* ir_order's reachability, loop depths and divergence alone; its
   reachability alone (ir.c) */
void ir_order_depths(IrFunc *f);
void ir_mark_reachable(IrFunc *f);
/* f->order with the outline blocks and the call arms of loops moved after
   the rest, but for skip, and a loop's latch above its header where that
   saves a branch (f->loop_top): the order the back ends emit the blocks in.
   Sets *n to its length. */
const uint32_t *ir_emit_order(IrFunc *f, uint32_t skip, uint32_t *n);
/* the way out of test b that the static rules say is rare (a reference
   test's or equality's failure, a null or nil test's success, an index
   past a GC length), or UINT32_MAX */
uint32_t ir_unlikely_way(const IrFunc *f, const Block *b);
uint32_t ir_unlikely_way_sure(const IrFunc *f, const Block *b);
bool ir_test_bare_null(const IrFunc *f, const Block *b);
/* opt.c: the blocks no likely way reaches, or NULL (the caller frees) */
uint8_t *ir_rare_blocks(IrFunc *f);

/* The header of the loop block t is the first of in that order: t, or the
   header whose latch it laid out above it; UINT32_MAX where t starts no
   loop. */
uint32_t ir_loop_header_at(const IrFunc *f, uint32_t t);
/* ir_order, saying whether the graph had changed since the last. */
bool ir_order_changed(IrFunc *f);
/* ir_order after blocks, those from nb0 on, were put between block pre and
   the header loop[0] of a loop of nl blocks */
void ir_order_spliced(IrFunc *f, uint32_t nb0, uint32_t pre, const uint32_t *loop, uint32_t nl);
bool ir_order_current(IrFunc *f);
void ir_compact(IrFunc *f);
void ir_path_share(const IrFunc *f, float *share);

int ir_succ_score(const IrFunc *f, const Block *b, uint32_t si);
/* Whether u reads its operand j, an i32, for the low 32 bits only: a
   w-register op, a store of 4 bytes or fewer, an index its address extends,
   an indirect call's table index.  A register holding such an operand may
   have anything in its high half. */
bool ir_reads_low32(const IrFunc *f, Ref u, uint32_t j);
const char *ir_op_name(uint16_t op);
void ir_verify(IrFunc *f, const char *stage);
/* WARMC_CHECK_TYPES: tests of what the passes took for granted, put into
   the function they are done with */
void ir_check_assumed(IrFunc *f);
void ir_print(IrFunc *f, const char *stage);
void ir_mark_cold(IrFunc *f);

/* Two properties an instruction may have, which passes ask apart:
   - ir_has_no_effect: running it or not changes nothing but its value, so
     an unused one goes and one may run twice.  A read of memory checked
     already, of a global, of the exception caught has none;
   - ir_is_pure: besides, its value is its operands' alone, so two alike
     are one (CSE) and it moves wherever its operands are (LICM).  None of
     those reads is. */
bool ir_has_no_effect(const Inst *in);
bool ir_is_pure(const Inst *in);
/* Whether op hands on an operand, or one of two, under a type of its own.
   For a reference that is a claim, which what stands before the instruction
   may be what proves (opt.c gc_claim_holds_at): WARMC_CHECK_TYPES tests it,
   and the instruction goes up only to where it is proven too. */
static inline bool ir_op_retypes(uint16_t op) {
  return op == I_REF_CONVERT || op == I_SELECT || op == I_ANY_OF_EXTERN || op == I_EXTERN_OF_ANY;
}

static inline uint64_t mem_guaranteed_bytes(const Module *m, uint32_t k) {
  if (k >= m->nmemories) return 0;
  uint64_t pages = m->memories[k].min;
  if (pages > UINT64_MAX / WASM_PAGE_SIZE) return 0;
  return pages * WASM_PAGE_SIZE;
}
int ir_const_cost(uint64_t bits, bool wide);
int ir_vconst_cost(uint64_t lo, uint64_t hi);
uint32_t ir_vec_copies(void);
/* Is a wrap that only low-half readers read no instruction (Target)? */
bool ir_wrap_alias(void);
bool ir_has_bitrev(void);
bool ir_addr_index_disp(void);
bool ir_vec_mul_one(uint32_t lane);
/* whether the target has I_VSHLSATU: a left shift of lanes by lanes that
   saturates (a64) */
bool ir_vec_shl_sat(void);

bool ir_imm_ok(IrFunc *f, Ref user, uint32_t idx, uint64_t cval, ValType ct);
/* whether reference x is no null where instruction pos of block bi runs
   (opt.c gc_nonnull_in), on dominators the optimiser left current */
bool gc_nonnull_at(IrFunc *f, Ref x, uint32_t bi, uint32_t pos);
bool ir_mem_disp_ok(uint64_t off, uint32_t size_log2);

uint64_t ir_value_max(IrFunc *f, Ref v, int depth);
/* Is v never its type's least value (signed division's overflow)? */
bool ir_not_int_min(IrFunc *f, Ref v);
/* Is d nonzero wherever c is: the same value, or one the other widened or
   narrowed (a zero test the source made before widening the divisor)? */
bool ir_nonzero_with(IrFunc *f, Ref c, Ref d);

uint64_t ir_known_bits(IrFunc *f, Ref v, int depth);
/* Two pairs in order: `eq's operands equal ? cn : cm`, eq a test of two
   firsts for equality, cm a less or a greater of the same two and cn one of
   two seconds (its inverse where negn), as (m[0], n[0]) < (m[1], n[1]) --
   or <= where not strict -- by the firsts and, where they are equal, by
   the seconds.  The seconds compare unsigned: signed ones only where
   neither can be negative.  The firsts compare signed where sgn, and are
   wm bits wide.  Whether the firsts' own compare is strict does not matter:
   it is read where they differ. */
typedef struct {
  Ref m[2], n[2];
  bool strict, sgn;
  uint32_t wm;
} IrLex;
bool ir_lex_pair(IrFunc *f, Ref eq, Ref cm, Ref cn, bool negn, IrLex *x);
/* Whether select v is select(cn, cm, eq) or select(cm, cn, ne), and its
   three parts. */
bool ir_lex_select(IrFunc *f, Ref v, Ref *eq, Ref *cm, Ref *cn);
/* Whether the top n bits of integer x are all copies of its sign: 33 for an
   i64 that is the sign extension of its low 32 bits, 49 for one that is an
   int16's, 17 for an i32 that is.  A constant in range; zeros known from
   there up; an extension, from where it extends, and an i32's own copies
   beyond a widening; a signed load; a wrap of a value with 32 more; a right
   shift's amount more than its operand had and a left shift's fewer; an
   and, or, xor or select of two such; a sum or difference of two with one
   more each; a product of two with half of n and the width together each;
   and a block parameter every edge hands one -- assumed of a parameter
   while its own edges are asked, so that a loop's value is one where all it
   starts from and is made of are: Go keeps an int32 in an i64 and
   sign-extends it again at each use (stdgo/multiret's min and max, two sxtw
   on the chain each element). */
bool ir_sign_ge(IrFunc *f, Ref x, uint32_t n);
bool ir_has_result(const Inst *in);

typedef struct {
  int level;
  bool fold, dce, cse, licm, branch, memopt, bce, inl, strength;
  bool thread, nodesplit, keysplit;
  bool gssa_all;
  bool small_loop_align;

  bool reassoc;
  bool rotate;
  bool addroff;
  bool memptr;
  bool align;
  bool guard_pages;
  bool regalloc;
  bool split;      /* cut a spilled loop web where the loop meets the rest */
  bool vectorize;
  bool edgetests;  /* tests a dominating branch decided, before vectorize */
  bool selftail;
  bool ldcomb;
  bool escape;
  bool pescape;    /* partial: make an object only where it escapes */
  bool boxes;      /* a call of a function that boxes an integer is an object
                      to the escape analysis (boxfn.c) */
  bool gloop;
  bool loopclose;
  bool cpool;
  /* call_indirect through table 0 by per-type code tables, at every level
     (module_data.c's codegen_plan_icall_tables) */
  bool ictab;
  /* a GHC-style trampoline whose functions return the next to run becomes
     tail calls, its hottest registers passed as arguments (tramp.c) */
  bool trampoline;
  /* Go's stack pointer passed to its functions and returned by them in
     place of its global (gosp.c) */
  bool go_sp;
  /* the resume dispatch of a function of Go's: cases nothing can resume
     it at trap, and the entry is tested first (opt.c pass_go_resume) */
  bool go_resume;
  /* a call of Go's that can never return normally is taken to unwind
     (opt.c nr_solve, fold_flag_branches) */
  bool go_noret;
  /* an i32 block parameter edges pass the wraps of i64s takes the i64s
     (opt.c pass_wrap_params) */
  bool wrap_params;
  /* the hot way's blocks copied for the rare ways back into them (opt.c
     pass_hot_tails) */
  bool tails;
  /* a branch's compare from another block copied to the branch (opt.c
     pass_cmp_sink) */
  bool cmpsink;
  /* the hot way's blocks copied for the ways in that fix a value they test
     (opt.c pass_way_split) */
  bool waysplit;
  /* a branch on an and or an or of type tests made a branch a test (opt.c
     pass_test_chain) */
  bool tchain;
  bool arrbias;
  bool gssa;

  bool labcache;

  bool barelide;

  bool reach;

  bool prune;

  bool devirt;
  bool reinline;   /* inline again what devirtualization and escape expose */
  bool throwjump;  /* a throw caught in its own function becomes a jump */

  bool unroll;

  bool ifconv;

  bool mulwide;   /* a multiply written in 32-bit halves becomes one */

  bool fma;       /* -ffma: fuse a float multiply into its add; off by default */

  /* -fdead-frames: assume C's stack, where nothing reads a function's frame
     once it returns, and remove the stores into it nothing reads before
     then; off by default */
  bool dead_frames;

  /* -ffloat-reassoc: float sums and products may be taken in another order
     than wasm's, each step rounded, so a result can differ in its last bits
     -- a reduction kept in vector lanes, several partial sums; off by
     default */
  bool float_reassoc;

  /* -faddr-nowrap: a 32-bit address x + c, c a small positive constant, is
     taken as x at offset c, as if the add did not wrap -- folded where x is
     the C stack pointer or made from it, one address to the memory pass
     everywhere; off by default */
  bool addr_nowrap;

  /* -facc-tail: a small recursion that sums, multiplies, ands, ors or xors
     its own call's result with something else loops with an accumulator,
     and so one that never ends loops for ever rather than running out of
     stack; off by default */
  bool acc_tail;

  /* -fexact-trap: memory, tables and globals hold, when a trap happens,
     exactly what they would without optimisation -- every write before the
     trapping instruction made and none after -- for an embedder that goes
     on using an instance after a trap; off by default, at every level */
  bool exact_trap;

  bool gcpure;

  /* No code but the module's own makes or reads its objects.  On, this is
     taken where it is sure (compile.c module_is_closed); told, by
     -fclosed-world, of every module, as the user's word. */
  bool closed_world, closed_told;
  /* The output is an executable or a shared library of this one module, the
     only wasm instance there will be, entered from the host only through
     warmc_invoke_s: no function needs the check of another instance's call
     (Module.escapes) */
  bool sole_instance;
  /* -fonce: drop the calls through a global of TeaVM's class-initializer
     pattern that do nothing (opt.c pass_once) */
  bool once;
  /* -fsealed: a module through whose boundary no reference passes
     (Module.gc_sealed) has its casts and type tests decided inline */
  bool sealed;
  /* every function's first instruction, at its symbol, one a later tier
     can overwrite with a branch while the code runs (src/jit.c's tier-up):
     a nop on AArch64, a five-byte nop on an eight-byte boundary on x86-64 */
  bool patchable;
  /* the register allocator's scan under its first eviction rule alone,
     without trying the others (regalloc.inc): a first tier's, whose code
     runs only until the second's is in place */
  bool ra_one_rule;
  bool print_ir;
  bool stats;
  bool profile;

  bool det_profile;
  /* --wasm=3.0 (g_wasm30, set from it as a compile parses) */
  bool wasm30;
} OptOpts;

bool ir_op_is_gc_safepoint(uint16_t op);

IrFunc *ir_build(Module *m, uint32_t func_index, const OptOpts *o);
/* ir_build without the ordering -- no rpo, dominators or loop depths -- for
   a reader that only walks each block's instructions. */
IrFunc *ir_build_unordered(Module *m, uint32_t func_index, const OptOpts *o);
void ir_optimize(IrFunc *f, const OptOpts *o);
/* opt.c: a callee's body made ready for a look at its start (inline.c) */
void ir_pinl_prep(IrFunc *g, const OptOpts *o);

typedef struct FuncOut {
  uint8_t *code; uint32_t code_len;
  Reloc *relocs; uint32_t nrelocs;
  bool want_align;
  /* with want_align, the offset in a 64-byte block the function's symbol is
     placed at (loop_phase in isel.c), the rest of the block left ahead of
     it, where nothing runs */
  uint8_t phase;
  /* the bytes of code ahead of the function's symbol: the check an entry
     from outside the module makes (codegen_entry_off), or 0 */
  uint32_t entry_off;
  /* the symbol on an eight-byte boundary (OptOpts.patchable on x86-64) */
  bool align8;
  const char *sym;
  FuncUnwind uw;
  uint64_t insts_emitted;
  /* the code's estimated cost (Isel.ra_cost) */
  double ra_cost;

  uint32_t *refs; uint32_t nrefs;

  /* stretches of the code, [start, end) byte offsets in pairs, each to lie
     inside one 4 KB page (pagefit.c): its loops of at most PAGEFIT_MAX
     bytes (isel.c) */
  uint32_t *fit; uint32_t nfit;

  /* A shrink-wrapped function (codegen.c sw_start): this is its start, a
     leaf, and full the whole function, placed right after it as
     "<sym>$full"; full_br are the offsets of the start's branches to it,
     which the placing patches.  sym_owned: sym is this FuncOut's to free. */
  struct FuncOut *full;
  uint32_t *full_br; uint32_t nfull_br;
  bool sym_owned;
  /* the function returns early ahead of its prologue (isel.c early_ret_shape),
     which shrink-wrapping would only add a jump to */
  bool early_ret;
} FuncOut;

void ir_produce_function(IrFunc *f, ObjBuilder *obj, const OptOpts *opt,
                         uint32_t out_bytes, FuncOut *out);
void codegen_commit_function(ObjBuilder *obj, FuncOut *out);

void codegen_drop_function(ObjBuilder *obj, FuncOut *out);

void codegen_reset_merge(void);
void codegen_set_merge(bool on);
void codegen_merge_stats(uint32_t *bodies, uint64_t *bytes);
void codegen_dead_stats(uint32_t *bodies, uint64_t *bytes);

void codegen_prewarm_symbols(Module *m, ObjBuilder *o);
/* Decide the call_indirect code tables (Module.ict) and intern their
   symbols; codegen_emit_module_data emits them.  Before any worker runs. */
void codegen_plan_icall_tables(Module *m, ObjBuilder *o, bool on);
void compile_module(Module *m, ObjBuilder *o, const OptOpts *opts);
void compile_set_jobs(long n);
void compile_set_level(OptOpts *o, int level);
void compile_default_opts(OptOpts *o);
bool compile_parse_flag(OptOpts *o, const char *a);
void compile_finish_opts(OptOpts *o);
void compile_release(void);
bool pass_inline(IrFunc *f, const OptOpts *o);
/* inline.c: the body of a tail call's callee that tail-calls back, taken in */
bool inline_tail_pairs(IrFunc *f, const OptOpts *o);
/* Frees the calling thread's inliner memo (inline.c). */
void inl_memos_release(void);
bool pass_inline_round2(IrFunc *f, const OptOpts *o);
bool pass_inline_more(IrFunc *f, const OptOpts *o);
bool pass_inline_boxes(IrFunc *f, const OptOpts *o);
bool opt_const_object(IrFunc *f, Ref r);
/* whether immutable global gi holds one */
bool opt_const_global(const Module *m, uint64_t gi);
uint32_t opt_direct_callsite_count(const Module *m, uint32_t fi);
bool opt_call_frame_only(const Module *m, uint32_t fi);
bool opt_func_leaf(const Module *m, uint32_t fi, uint32_t *ninsts);
uint32_t opt_table0_target(const Module *m, uint32_t site_ti, uint64_t idx);

typedef struct {
  uint64_t folded, dce_removed, cse_removed, licm_hoisted, branch_simplified;
  uint64_t loads_forwarded, stores_removed, checks_removed, inlined;
  uint64_t params_removed, strength_reduced, moves_coalesced, sunk, rotated;
  /* of them, the ones only other dead ones were given (opt.c
     pass_dead_params) */
  uint64_t dead_params;
  uint64_t insts_emitted, spills, reloads, vectorized, self_tail, acc_tail, addr_nowrap;
  /* loops that only move references, made one array.copy or array.fill
     (opt.c vectorize_one) */
  uint64_t ref_moves;
  /* tail calls of a function that tail-calls back, its body taken in
     (inline.c inline_tail_pairs) */
  uint64_t tail_pairs;
  uint64_t escape_removed, escape_forwarded, escape_made;
  uint64_t loads_combined;
  uint64_t globals_promoted, loops_closed, globals_ssa;
  uint64_t reassoc;
  uint64_t cmp_reused;
  uint64_t csel_fused;
  uint64_t cincs;        /* adds of a compare made cinc on its flags */
  /* counters that step together (opt.c pass_iv_lockstep): those taken out
     of their loops, the ways out handed a stepped value, and the addresses
     made of one */
  uint64_t lockstep, lockstep_exits, lockstep_addrs;
  uint64_t die_ties;     /* results given the register of an operand that dies where they are made */
  uint64_t mull_folds;   /* 64-bit multiplies of extended 32-bit values made umull or smull */
  uint64_t mul_wide;     /* 64x64 multiplies in halves made mul, mulhu or mulhs */
  uint64_t fma_fused;    /* -ffma: multiplies fused into the add reading them */
  uint64_t bitrevs;      /* bit reversals written as swaps made one (I_BITREV) */
  uint64_t common_factors; /* x * c + y * c made (x + y) * c */
  uint64_t threaded_known; /* edges past a test their way in decided */
  uint64_t threaded_eval; /* edges past a test worked out from their values, the block copied */
  uint64_t threaded_path; /* ways of two blocks past a test, both copied */
  uint64_t thread_orders; /* orderings after a threading made from the one before (ir_order_threaded) */
  uint64_t thread_orders_whole; /* and those made anew: a loop's header threaded, a graph not reducible */
  uint64_t loops_shaped;        /* loops written without their ifs for the vectoriser (opt.c v_shape) */
  uint64_t ways_asked;          /* merges asked for one operation of what both their ways start from (vsh_merge) */
  uint64_t spliced_orders;      /* orderings after a loop was vectorised made from the last (ir_order_spliced) */
  uint64_t unswitched; /* loops copied for a branch on a value made before them */
  uint64_t param_compares; /* parameters found to be a compare, made again */
  uint64_t key_splits;   /* regions copied below an edge that fixes a value */
  uint64_t way_splits;   /* the same on the hot way, by pass_way_split's limits */
  uint64_t bfi_apart;    /* bfi results kept from the parameter of their field */
  uint64_t ccmp_chains;  /* ands and ors of compares made as cmp and ccmp */
  uint64_t loop_tops;    /* loops laid out with their latch above the header */
  uint64_t loop_consts;  /* constants a loop reads from a copy made over it */
  uint64_t small_loops;  /* loops aligned to 64 bytes as small, in code emitted */
  uint64_t slp_groups;   /* stores of alike lanes made one vector store */

  uint64_t bar_masks, bar_elided;
  uint64_t reach_dropped;  /* functions nothing reached refers to, left out */
  uint64_t caller_saves, csa_restores, spills_v128_xcall, range_budget_trips;
  uint64_t split_cuts, split_invs, pieces, loop_pieces, vacates, gc_loads_reused, recomputes,
           dead_frame_stores, tramp_funcs, gosp_funcs,
           go_resume_pruned, go_resume_split, go_noret_calls, wrap_params;
  uint64_t devirt_ref, devirt_indirect, devirt_null_kept;
  uint64_t const_reads, throw_jumps, inl_more;
  uint64_t inl_flat, inl_spliced, inl_once_forced, inl_retcall_sites;
  uint64_t inl_transitive, inl_escape, inl_partial;
  uint64_t inl_hot_starts;   /* of those, starts the likely ways made, past PINLINE_MAX */
  uint64_t inl_blocks;       /* blocks the splices made in their callers */
  uint64_t inl_rej_size, inl_rej_budget, inl_rej_tailcall, inl_rej_retcalls;
  uint64_t inl_rej_pads, inl_rej_score, inl_rej_depth, inl_rej_recursion;
  uint64_t unrolled, unr_guarded, unr_rej_shape, unr_rej_body, unr_rej_exit;
  uint64_t unr_rej_trip, unr_rej_escape, unr_addr_folded;
  uint64_t gc_nullchk_removed;
  /* GC bounds checks the ranges of their indices removed (opt.c rp_inbounds) */
  uint64_t bce_ranges;
  uint64_t div_signs; /* signed divisions of numbers that are not negative (pass_div_sign) */
  /* runs of reads of one array at base + c whose greatest and least were
     moved first, for the others' checks to go (opt.c gc_smear) */
  uint64_t bce_smeared;
  /* field reads made on a merge's cold ways in for one after it to go
     (opt.c rle_pre) */
  uint64_t gc_loads_pre;
  uint64_t branch_decided;   /* branches on a test a branch above decided, their blocks doing more than test */
  uint64_t test_chains;   /* branches on an and or an or with a type test made two branches */
  uint64_t arr_bias_args; /* element accesses given the value their index is less than (pass_array_bias) */
  uint64_t arr_biased;    /* of those, emitted at base + value * size: a register had the value */
  uint64_t rare_csa;   /* values across rare calls alone given a caller-saved register and a slot */
  uint64_t ra_cnone;   /* constants no read of which a register would save anything: given none */
  uint64_t gc_elems_reused;   /* array elements read again taken from the read or write before */
  /* loops copied behind a test of their bounds, the copy's checks then
     taken off (opt.c pass_bce_version) */
  uint64_t bce_versioned;
  /* GC fields carried through a loop as a value (opt.c pass_field_promote) */
  uint64_t fields_promoted;
  /* casts and type tests a sealed module's object slot decides inline, and
     the null checks of accesses after one that it makes instead */
  uint64_t slot_tests, slot_nullchks;
  /* slot tests a branch makes itself, no 0 or 1 made (arm64 isel, T_BRIF) */
  uint64_t slot_brs;
  /* branches on a compare made for other readers too that read its flags,
     not its 0 or 1 (arm64 isel, T_BRIF); integer constants whose register
     the scan priced by what each read saves (regalloc.inc ra_cuse_cost) */
  uint64_t br_flags, ra_cpriced;
  /* times the scan kept a value it can make again out of a callee-saved
     register the function saved for nothing else (regalloc.inc ra_cs_worth) */
  uint64_t ra_cs_spared;
  /* eq and ne of a value with its width's least integer made cmp x, #1
     and the overflow flag (arm64 isel is_min_cmp) */
  uint64_t min_cmps;
  /* tests of a bit 1 << n made shifts of the value tested (opt.c
     pass_bit_facts), instructions the ways into their blocks decided made
     their operand or a constant, and branches on a sign, or on a bit
     through shifts and extensions, made tbz or tbnz (arm64 isel) */
  uint64_t bit_tests, way_folds, bit_brs, way_selects, way_select_made;
  /* compares of two pairs made one compare of two keys (opt.c lx_match):
     selects, and branches */
  uint64_t lex_cmps, lex_brs;
  /* those left as they were that arm64 makes a compare and a subtract with
     carry of (isel.c find_cmp_chains) */
  uint64_t lex_sbcs;
  /* loop exits the final layout took from the loop's other way out (ir.c
     dfs_defer_exit) */
  uint64_t exit_defers;
  /* blocks merged into the one block that jumps to them (opt.c merge_blocks) */
  uint64_t blocks_merged;
  /* blocks copied for the rare ways into them (opt.c pass_hot_tails) */
  uint64_t hot_tails, hot_tail_pres;
  /* compares copied to the branches on them, and branch tests passed along
     their own edges made constants (opt.c pass_cmp_sink) */
  uint64_t cmps_sunk, cmp_edge_consts;
  /* bounds checks given their array's length as an operand, and the
     array.lens made for them in a loop's preheader (opt.c pass_bound_lens) */
  uint64_t bound_lens, bound_lens_hoisted;
  /* accesses at a counter plus an invariant, or at a second counter, that
     a versioned loop's copy proves in bounds itself (opt.c bv_sym_index) */
  uint64_t bce_version_sym;
  /* block params no way in brings a null to (opt.c gc_nonnull_params), and
     slot tests of a reference known to be none, which test no null
     (codegen.c seal_tests, RTK_NONNULL) */
  uint64_t gc_nonnull_params, slot_nonnull;
  /* ref.as_non_null traps of what is known to be no null, dropped (opt.c
     pass_gc_nullchk) */
  uint64_t gc_nulltraps;
  /* the spiller's (regalloc.inc ra2_spill): reloads and spills it made,
     values made again, and params it added */
  uint64_t ra2_reloads, ra2_spills, ra2_remats, ra2_params;
  /* its own assignment's (ra2_assign.inc): values it found no register
     for, and caller-saved ones saved around a hot call */
  uint64_t ra2_fallback, ra2_csa_hot, ra2_callsplits, ra2_whole, ra2_recolored;
  /* the functions the portfolio tried the two on, and those whose new
     code it kept (codegen.c ra2_portfolio) */
  uint64_t ra2_tried, ra2_picked;
  /* two-way branches whose taken edge's moves went to a stub out of line,
     the other way falling into the next block (arm64) */
  uint64_t stubs_out;
  /* latches whose way round's moves went ahead of the branch: of those
     whose way out moves none, and of those whose way out moves values of
     its own (arm64 isel_ops.inc T_BRIF) */
  uint64_t latch_hoists, latch_both;
  uint64_t shared_moves;    /* moves both ways out of a branch make, made ahead of it */
  /* calls through a class initializer's global pass_once dropped: through a
     dead one, and where the empty function was certain to be there */
  uint64_t once_dead, once_dominated;
  /* such calls left out of the copy of a loop run once the global holds its
     empty function */
  uint64_t once_looped;
  /* functions that box an integer and keep some of the boxes (boxfn.c), and
     calls of one still there when inlining is over (opt.c box_expand) */
  uint64_t box_fns, box_calls;
  uint64_t ldpairs, stpairs;
  uint64_t cold_frames, early_rets, shrink_wrapped;
  /* functions given the check ahead that another instance's call passes
     (isel.c emit_entry_check) */
  uint64_t entry_checks;
  /* functions placed past the start of their 64-byte block for their small
     loops to fit (isel.c loop_phase) */
  uint64_t loop_phases;
  /* functions moved for a small loop of theirs, or their own code, to lie
     inside one 4 KB page (pagefit.c), and the bytes left ahead of them */
  uint64_t page_fits, page_fit_bytes;
  /* jumps to the next instruction left out (isel.c produce_body); loops
     placed by their hot way round alone (loop_hot_span), and ones whose
     padding no branch goes over, put where nothing runs into it
     (ends_dead) */
  uint64_t next_jumps, hot_fits, dead_pads;
  /* -fexact-trap: stores checked that guard pages would have left to the
     page, and constant-length bulk ops given their tests */
  uint64_t exact_store_checks, exact_memop_checks;

  uint64_t max_frame_bytes;
} OptStats;
extern _Thread_local OptStats g_stats;
void opt_stats_add(OptStats *dst, const OptStats *src);
void opt_init_tunables(void);

void opt_passtime_report(void);

/* Whether call v of g is a call_ref through a global of TeaVM's
   class-initializer pattern, which pass_once removes where it does nothing */
bool opt_once_call(IrFunc *g, Ref v);
/* Whether v, which g runs ahead of such a call c, is the same thing when g
   runs again after c's initializer has: it reads and writes nothing the
   initializer writes.  The read of what c calls finds the empty function
   then, which is the same if c alone takes it. */
bool opt_once_keeps(IrFunc *g, const OptOpts *o, Ref c, Ref v);
/* An integer operator on constants of type t; false for one that would trap,
   or is not folded */
bool opt_fold_int(uint16_t op, ValType t, uint64_t a, uint64_t b, uint64_t *out);
bool opt_fold_int1(uint16_t op, ValType t, uint64_t a, uint64_t *out);
/* What a ref.test answers for an object of exactly type ti, or -1 */
int opt_ref_test(const Module *m, uint32_t ti, uint64_t imm, uint64_t id);
/* boxfn.c */
void box_resolve(Module *m, const OptOpts *o, const uint32_t *cand, uint32_t n, const uint32_t *touch);
void opt_effects_begin(Module *m, const OptOpts *o);
void opt_effects_scan(Module *m, const OptOpts *o, uint32_t fi);
void opt_effects_end(Module *m, const OptOpts *o);
void opt_effects_release(void);
extern bool opt_effects_workers_running;

typedef struct { uint64_t m; int add; int sh; } Magic;
Magic opt_magic_unsigned(uint64_t d, bool wide);

#endif

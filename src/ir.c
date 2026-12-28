#include "ir.h"
#include "target.h"

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

_Thread_local OptStats g_stats;

void opt_stats_add(OptStats *dst, const OptStats *src) {

  uint64_t mf = dst->max_frame_bytes > src->max_frame_bytes
                    ? dst->max_frame_bytes
                    : src->max_frame_bytes;
  uint64_t *d = (uint64_t *)dst;
  const uint64_t *s = (const uint64_t *)src;
  for (size_t i = 0; i < sizeof *dst / sizeof(uint64_t); i++) d[i] += s[i];
  dst->max_frame_bytes = mf;
}

/* Every array an IrFunc owns lives in one arena and dies with it.  Building
   the IR for a function was seven million allocator calls for a 2.7M module,
   about a third of the compile: a block owns six separately malloc'd arrays,
   ir_free walked all of them, and sixteen worker threads then contended for
   the system allocator -- which is why one thread cost 0.86s of CPU and
   sixteen cost 1.45s for the same work.  Growing copies rather than extending
   the last allocation in place: the space an abandoned array leaves is
   bounded by what the doubling would have wasted anyway, and extending in
   place meant handing back a pointer to be used past the size it was
   allocated with, which is a thing the optimiser is entitled to reason
   about and did. */
struct IrChunk { struct IrChunk *next; size_t cap; };

/* Chunks start small and double, each filling its allocator size class: a
   fixed 64 KB was a 128 KB allocation once the allocator's header was added,
   for every function built -- and the inliner keeps the IR of every callee
   it considers while it compiles a caller, most of them a few instructions
   long. */
#define IR_CHUNK_FIRST (16u * 1024u)
#define IR_CHUNK_MAX ((size_t)1 << 20)
#define IR_ALIGN(n) (((n) + 15u) & ~(size_t)15u)

/* What does not fit the chunk being filled goes in a new one, the next
   size up, and the old one's rest is left -- unless it is more than a
   quarter of that size: then it gets a chunk of its own, its size, and the
   one being filled goes on being filled, or the rest of the new one is
   filled where that is more.  Starting a chunk of twice the size for every
   large array, a function's instructions or a grown block list, left half
   of the arena unused: 4 GB of chunks for 2 GB asked for over the compile
   of Go's net/http server, and one function of zig's divmod 37 MB. */
void *ir_alloc(IrFunc *f, size_t n) {
  if (!EXACT_BLOCKS) n = IR_ALIGN(n);
  if (EXACT_BLOCKS || n > f->bump_left) {
    size_t want = IR_CHUNK_FIRST;
    if (f->bump_cap) want = f->bump_cap * 2 > IR_CHUNK_MAX ? IR_CHUNK_MAX : f->bump_cap * 2;
    size_t cap = n + sizeof(struct IrChunk);
    bool own = EXACT_BLOCKS || cap > want / 4;
    if (!own) cap = want;
    cap = xmalloc_fit(cap);
    struct IrChunk *c = xmalloc(cap);
    c->next = f->chunks;
    c->cap = cap;
    f->chunks = c;
    char *p = (char *)c + sizeof(struct IrChunk);
    size_t left = cap - sizeof(struct IrChunk);
    if (own) {
      if (left - n > f->bump_left) {
        f->bump = p + n;
        f->bump_left = left - n;
      }
      return p;
    }
    f->bump = p;
    f->bump_left = left;
    f->bump_cap = cap;
  }
  void *p = f->bump;
  f->bump += n;
  f->bump_left -= n;
  return p;
}

void *ir_grow(IrFunc *f, void *p, size_t oldn, size_t newn) {
  void *q = ir_alloc(f, newn);
  if (oldn && p) memcpy(q, p, oldn);
  return q;
}

#define GROW(f, arr, count, cap, type)                                         \
  do {                                                                         \
    if ((count) == (cap)) {                                                    \
      uint32_t oldcap_ = (cap);                                                \
      (cap) = (cap) ? (cap) * 2 : 8;                                           \
      (arr) = ir_grow((f), (arr), (size_t)oldcap_ * sizeof(type),              \
                      (size_t)(cap) * sizeof(type));                           \
    }                                                                          \
  } while (0)

/* The wasm body is the one thing known before any of it is read, and it
   predicts the shape well enough to start the two arrays that dominate near
   where they will end: roughly an instruction per byte and a block per forty.
   Starting at eight instead means a 4000-instruction function copies its
   instruction array nine times on the way up. */
IrFunc *ir_new(Module *m, uint32_t func_index) {
  IrFunc *f = xcalloc(1, sizeof(IrFunc));
  f->m = m;
  f->func_index = func_index;
  f->sig = &m->types[m->funcs[func_index].type_index];
  f->nlocals = m->funcs[func_index].ntotal_locals;
  f->local_types = m->funcs[func_index].local_types;
  f->entry = REF_NONE;
  f->uc_pass = -1;
  f->run_pass = -1;

  const Func *fn = &m->funcs[func_index];
  size_t body = fn->body && fn->body_end > fn->body
                  ? (size_t)(fn->body_end - fn->body) : 0;
  if (body) {
    uint32_t ni = body > (1u << 22) ? (1u << 22) : (uint32_t)body;
    if (ni < 16) ni = 16;
    f->cap_insts = ni;
    f->insts = ir_alloc(f, (size_t)ni * sizeof(Inst));
    f->subst = ir_alloc(f, (size_t)ni * sizeof(Ref));

    uint32_t nb = ni / 40;
    if (nb < 8) nb = 8;
    f->cap_blocks = nb;
    f->blocks = ir_alloc(f, (size_t)nb * sizeof(Block));

    f->cap_argpool = ni;
    f->argpool = ir_alloc(f, (size_t)ni * sizeof(Ref));
  }
  return f;
}

void ir_free(IrFunc *f) {
  if (!f) return;
  xfree(f->uc);
  xfree(f->kb_epoch);
  xfree(f->kb_bits);
  xfree(f->ord_tmp);
  xfree(f->thr_edges);
  xfree(f->thr_copies);
  xfree(f->loop_head);
  xfree(f->ra2_mem);
  xfree(f->ra2_of);
  xfree(f->ra2_freq);
  xfree(f->ra2_dbg);
  struct IrChunk *c = f->chunks;
  while (c) {
    struct IrChunk *n = c->next;
    xfree(c);
    c = n;
  }
  xfree(f);
}

uint32_t ir_new_block(IrFunc *f) {
  GROW(f, f->blocks, f->nblocks, f->cap_blocks, Block);
  Block *b = &f->blocks[f->nblocks];
  memset(b, 0, sizeof *b);
  b->term = T_NONE;
  b->idom = REF_NONE;
  return f->nblocks++;
}

/* subst is indexed by Ref exactly as insts is, and used to be reallocated on
   every single instruction rather than doubled -- one allocator call per IR
   value built.  It grows with insts now, in the same branch. */
static Ref alloc_inst(IrFunc *f) {
  if (f->ninsts == f->cap_insts) {
    uint32_t oldcap = f->cap_insts;
    f->cap_insts = f->cap_insts ? f->cap_insts * 2 : 8;
    f->insts = ir_grow(f, f->insts, (size_t)oldcap * sizeof(Inst),
                       (size_t)f->cap_insts * sizeof(Inst));
    f->subst = ir_grow(f, f->subst, (size_t)oldcap * sizeof(Ref),
                       (size_t)f->cap_insts * sizeof(Ref));
  }
  memset(&f->insts[f->ninsts], 0, sizeof(Inst));
  f->subst[f->ninsts] = f->ninsts;
  return f->ninsts++;
}

Ref ir_add_param(IrFunc *f, uint32_t block, ValType t) {
  Ref r = alloc_inst(f);
  Inst *in = &f->insts[r];
  in->op = I_PARAM;
  in->type = t;
  in->block = block;
  Block *b = &f->blocks[block];
  GROW(f, b->params, b->nparams, b->cap_params, Ref);
  b->params[b->nparams++] = r;
  return r;
}

Ref ir_emit(IrFunc *f, uint32_t block, IrOp op, ValType type,
            const Ref *args, uint32_t nargs, uint64_t imm, uint64_t imm2) {
  Ref r = alloc_inst(f);
  Inst *in = &f->insts[r];
  in->op = (uint16_t)op;

  in->type = type;
  in->block = block;
  in->imm = imm;
  in->imm2 = imm2;
  in->nargs = nargs;
  if (nargs) {
    uint32_t oldcap = f->cap_argpool;
    while (f->nargpool + nargs > f->cap_argpool)
      f->cap_argpool = f->cap_argpool ? f->cap_argpool * 2 : 64;
    if (f->cap_argpool != oldcap)
      f->argpool = ir_grow(f, f->argpool, (size_t)oldcap * sizeof(Ref),
                           (size_t)f->cap_argpool * sizeof(Ref));
    in->args_off = f->nargpool;
    memcpy(&f->argpool[f->nargpool], args, nargs * sizeof(Ref));
    f->nargpool += nargs;
  }
  Block *b = &f->blocks[block];
  GROW(f, b->insts, b->ninsts, b->cap_insts, uint32_t);
  b->insts[b->ninsts++] = r;
  return r;
}

Ref ir_emit_at_end(IrFunc *f, uint32_t block, IrOp op, ValType type,
                   const Ref *args, uint32_t nargs, uint64_t imm, uint64_t imm2) {
  Ref r = ir_emit(f, block, op, type, args, nargs, imm, imm2);
  Block *b = &f->blocks[block];
  uint32_t n = b->ninsts;
  if (n > 1 && ir_block_has_eh(f, block)) {
    b->insts[n - 1] = b->insts[n - 2];
    b->insts[n - 2] = r;
  }
  return r;
}

Ref ir_const(IrFunc *f, uint32_t block, ValType t, uint64_t bits) {
  if (t == VT_I32 || t == VT_F32) bits &= 0xffffffffu;
  return ir_emit(f, block, I_CONST, t, NULL, 0, bits, 0);
}

Ref ir_resolve(IrFunc *f, Ref r) {
  if (r == REF_NONE) return r;
  while (f->subst[r] != r) r = f->subst[r];
  return r;
}

void ir_replace(IrFunc *f, Ref from, Ref to) {
  if (from == to) return;
  f->subst[from] = to;
}

void ir_apply_subst(IrFunc *f) {
  for (uint32_t i = 0; i < f->ninsts; i++) {
    Inst *in = &f->insts[i];
    Ref *a = &f->argpool[in->args_off];
    for (uint32_t j = 0; j < in->nargs; j++) a[j] = ir_resolve(f, a[j]);
  }
  for (uint32_t bi = 0; bi < f->nblocks; bi++) {
    Block *b = &f->blocks[bi];
    if (b->term == T_BRIF || b->term == T_BRTABLE) b->term_arg = ir_resolve(f, b->term_arg);
    for (uint32_t j = 0; j < b->nret; j++) b->ret_args[j] = ir_resolve(f, b->ret_args[j]);
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      Edge *e = &b->succs[s];
      for (uint32_t j = 0; j < e->nargs; j++) e->args[j] = ir_resolve(f, e->args[j]);
    }

    uint32_t k = 0;
    for (uint32_t j = 0; j < b->ninsts; j++) {
      Ref r = b->insts[j];
      if (ir_resolve(f, r) != r) continue;
      b->insts[k++] = r;
    }
    b->ninsts = k;
  }
}

void ir_add_edge(IrFunc *f, uint32_t from, uint32_t to, const Ref *args, uint32_t nargs) {
  Block *b = &f->blocks[from];
  GROW(f, b->succs, b->nsuccs, b->cap_succs, Edge);
  Edge *e = &b->succs[b->nsuccs++];
  memset(e, 0, sizeof *e);
  e->target = to;
  if (nargs) {
    e->args = ir_alloc(f, nargs * sizeof(Ref));
    memcpy(e->args, args, nargs * sizeof(Ref));
    e->nargs = e->cap = nargs;
  }
  Block *t = &f->blocks[to];
  GROW(f, t->preds, t->npreds, t->cap_preds, uint32_t);
  t->preds[t->npreds++] = from;
}

/* The blocks only rare ways reach: every way in from before it (a back
   edge aside) a cold edge (a branch hint's) or from a cold block.  The
   order must be up to date. */
void ir_mark_cold(IrFunc *f) {
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    uint32_t bi = f->order[oi];
    Block *b = &f->blocks[bi];
    if (bi == f->entry || b->cold || b->is_pad) continue;
    bool any = false, all = true;
    for (uint32_t p = 0; p < b->npreds && all; p++) {
      const Block *pb = &f->blocks[b->preds[p]];
      if (!pb->reachable || pb->rpo >= b->rpo) continue;
      any = true;
      if (pb->cold) continue;
      for (uint32_t e = 0; e < pb->nsuccs && all; e++)
        if (pb->succs[e].target == bi && !pb->succs[e].cold) all = false;
    }
    if (any && all) b->cold = true;
  }
}

void ir_add_eh_edge(IrFunc *f, uint32_t from, uint32_t to) {
  ir_add_edge(f, from, to, NULL, 0);
  f->blocks[from].succs[f->blocks[from].nsuccs - 1].eh = true;
}

bool ir_block_has_eh(const IrFunc *f, uint32_t bi) {
  const Block *b = &f->blocks[bi];
  for (uint32_t s = 0; s < b->nsuccs; s++) if (b->succs[s].eh) return true;
  return false;
}

IrEdgeIdx ir_edge_index(IrFunc *f) {
  IrEdgeIdx x;
  uint32_t n = f->nblocks, tot = 0;
  x.off = xcalloc(n + 1, sizeof(uint32_t));
  for (uint32_t i = 0; i < n; i++) {
    tot += f->blocks[i].nsuccs;
    for (uint32_t s = 0; s < f->blocks[i].nsuccs; s++)
      x.off[f->blocks[i].succs[s].target + 1]++;
  }
  for (uint32_t i = 0; i < n; i++) x.off[i + 1] += x.off[i];
  x.src = xmalloc((tot ? tot : 1) * sizeof(uint32_t));
  x.si = xmalloc((tot ? tot : 1) * sizeof(uint32_t));
  uint32_t *fill = xmalloc((n ? n : 1) * sizeof(uint32_t));
  memcpy(fill, x.off, n * sizeof(uint32_t));
  for (uint32_t i = 0; i < n; i++)
    for (uint32_t s = 0; s < f->blocks[i].nsuccs; s++) {
      uint32_t k = fill[f->blocks[i].succs[s].target]++;
      x.src[k] = i; x.si[k] = s;
    }
  xfree(fill);
  return x;
}

void ir_edge_index_free(IrEdgeIdx *x) { xfree(x->off); xfree(x->src); xfree(x->si); }

void ir_recompute_preds(IrFunc *f) {
  for (uint32_t i = 0; i < f->nblocks; i++) f->blocks[i].npreds = 0;
  for (uint32_t i = 0; i < f->nblocks; i++) {
    Block *b = &f->blocks[i];
    if (!b->reachable) continue;
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      Block *t = &f->blocks[b->succs[s].target];
      GROW(f, t->preds, t->npreds, t->cap_preds, uint32_t);
      t->preds[t->npreds++] = i;
    }
  }
}

bool ir_dom_range(const IrFunc *f, uint32_t a, uint32_t b) {
  if (a == b) return true;
  const Block *A = &f->blocks[a], *B = &f->blocks[b];
  return A->dom_in <= B->dom_in && B->dom_out <= A->dom_out &&
         A->dom_in != UINT32_MAX;
}

bool ir_dom_walk(const IrFunc *f, uint32_t a, uint32_t b) {
  for (;;) {
    if (a == b) return true;
    if (b == f->entry) return false;
    uint32_t d = f->blocks[b].idom;
    if (d == REF_NONE || d == b) return false;
    b = d;
  }
}

/* Read before the first ordering computes a range, which every compile
   thread does before it asks a dominance question. */
static bool g_dom_check;
static int g_order_light;   /* 0 as ir_order, 1 the light ordering, 2 checked against ir_order */
static bool g_order_inc;    /* a light ordering after threading made from the last one */
static pthread_once_t g_dom_check_once = PTHREAD_ONCE_INIT;
static void dom_check_init(void) {
  g_dom_check = warmc_getenv("WARMC_CHECK_DOM") != NULL;
  g_order_light = warmc_getenv("WARMC_NO_ORDER_LIGHT") ? 0 : warmc_getenv("WARMC_VERIFY_GATES") ? 2 : 1;
  g_order_inc = !warmc_getenv("WARMC_NO_ORDER_INC");
}

bool ir_dominates_checked(const IrFunc *f, uint32_t a, uint32_t b) {
  bool r = ir_dom_range(f, a, b);
  if (g_dom_check && f->dom_stale)
    warmc_fatal("internal: block %u dom %u asked of dominator intervals that an "
                "ordering after threading has not renumbered", a, b);
  if (g_dom_check && r != ir_dom_walk(f, a, b))
    warmc_fatal("internal: dominator range test says %s for %u dom %u and the "
                "idom walk says %s", r ? "yes" : "no", a, b, r ? "no" : "yes");
  return r;
}

static bool block_dominates(IrFunc *f, uint32_t a, uint32_t b) {
  return ir_dominates_checked(f, a, b);
}

static bool is_cond_op(uint16_t op) {
  return (op >= I_EQ && op <= I_GEU) || op == I_EQZ || op == I_REF_IS_NULL ||
         op == I_REF_TEST || op == I_REF_SLOT;
}

/* A length read from a GC object: an array's, or a struct's field, as it
   is, widened, or the lesser of two (a Lua table's array part: its size,
   or its array's length when that is less) */
static bool gc_length(const IrFunc *f, Ref v) {
  for (int d = 0; d < 4 && v < f->ninsts; d++) {
    const Inst *in = &f->insts[v];
    if (in->op == I_ARRAY_LEN || in->op == I_FIELD_GET) return true;
    if (in->op == I_SELECT && in->nargs == 3) {
      const Ref *a = &f->argpool[in->args_off];
      return (a[0] < f->ninsts && (f->insts[a[0]].op == I_ARRAY_LEN || f->insts[a[0]].op == I_FIELD_GET)) ||
             (a[1] < f->ninsts && (f->insts[a[1]].op == I_ARRAY_LEN || f->insts[a[1]].op == I_FIELD_GET));
    }
    if (in->op != I_EXTENDU && in->op != I_WRAP) return false;
    v = f->argpool[in->args_off];
  }
  return false;
}

static bool bias_gc_on(void) {
  static _Atomic int on = -1;
  if (on < 0) on = warmc_getenv("WARMC_NO_GC_BIAS") == NULL;
  return on;
}

/* How likely condition c is to hold without a profile: 1 likely, -1
   unlikely, 0 either way.  An integer's equality with a constant is the
   rare way, its order with 0 says which side, a null test fails.  And,
   counted in luawasm's kernels (2026-11-09, every block of the hot
   functions of awfy permute, towers, sieve, list, queens and methodcall,
   as WARMC_BBC counted them): a type test holds and an equality of two
   references holds -- a value's tag against a tag constant, a method
   against the closure a call was inlined for, in the global that names it
   -- at every branch on one; Lua's nil test, an and of a null test and a
   payload of 0, never did; the test that an index is past the array part,
   an unsigned >= of the index and the size, never did; a test that a
   value is not null holds.  So an eqz of a condition is the opposite of
   it, an and is as unlikely as either side is and as likely as one is
   when neither is unlikely, an or the other way round, and an unsigned
   compare says the index is inside.  WARMC_NO_GC_BIAS=1 keeps to the
   integer rules and an eqz of anything unlikely. */
static int cond_bias(const IrFunc *f, Ref c, int depth, bool emit, int strong) {
  if (c >= f->ninsts) return 0;
  const Inst *in = &f->insts[c];
  bool gc = emit && bias_gc_on();
  if (in->op == I_REF_IS_NULL) return -1;
  if (in->op == I_EQZ) {
    Ref x = f->argpool[in->args_off];
    if (gc && depth < 4 && x < f->ninsts && is_cond_op(f->insts[x].op))
      return -cond_bias(f, x, depth + 1, emit, strong);
    return strong ? 0 : -1;
  }
  if (!gc && in->nargs != 2) return 0;
  if (gc) {
    if (in->op == I_REF_TEST || in->op == I_REF_SLOT) return 1;
    if ((in->op == I_AND || in->op == I_OR) && in->nargs == 2 && depth < 4) {
      const Ref *a = &f->argpool[in->args_off];
      if (a[0] >= f->ninsts || a[1] >= f->ninsts ||
          !is_cond_op(f->insts[a[0]].op) || !is_cond_op(f->insts[a[1]].op))
        return 0;
      int x = cond_bias(f, a[0], depth + 1, emit, strong), y = cond_bias(f, a[1], depth + 1, emit, strong);
      if (in->op == I_AND) return x < 0 || y < 0 ? -1 : x > 0 || y > 0 ? 1 : 0;
      return x > 0 || y > 0 ? 1 : x < 0 && y < 0 ? -1 : 0;
    }
  }
  if (in->nargs != 2) return 0;
  const Ref *a = &f->argpool[in->args_off];
  const Inst *lhs = a[0] < f->ninsts ? &f->insts[a[0]] : NULL;
  const Inst *rhs = a[1] < f->ninsts ? &f->insts[a[1]] : NULL;
  bool rhs_const = rhs && rhs->op == I_CONST;
  bool rhs_zero = rhs_const && rhs->imm == 0;
  if (gc && (in->op == I_EQ || in->op == I_NE) && lhs && rhs &&
      vt_is_ref((ValType)lhs->type) && vt_is_ref((ValType)rhs->type) &&
      !(rhs_const && rhs->imm == 0) && !(lhs->op == I_CONST && lhs->imm == 0)) {
    /* against a constant, a tag: which of a number's tags a value has is
       a guess, taken where a wrong one costs little (strong 1, not 2) */
    if (strong >= 2 && (rhs_const || lhs->op == I_CONST)) return 0;
    return in->op == I_EQ ? 1 : -1;
  }
  if (strong && !(gc && (in->op == I_GEU || in->op == I_GTU || in->op == I_LTU || in->op == I_LEU)))
    return 0;
  switch (in->op) {

    case I_LTS: case I_LES: return rhs_zero ? -1 : 0;
    case I_GES: case I_GTS: return rhs_zero ? 1 : 0;

    case I_EQ: return rhs_const ? -1 : 0;
    case I_NE: return rhs_const ? 1 : 0;

    case I_GEU: case I_GTU: return gc && gc_length(f, a[1]) ? -1 : 0;
    case I_LTU: case I_LEU: return gc && gc_length(f, a[1]) ? 1 : 0;
    default: return 0;
  }
}

/* The way out of block b, a test, that the rules above make the unlikely
   one by themselves, the integer rules aside (strong): a reference test or
   equality, a null or nil test, a compare of an index with a GC length, and
   the eqz, and and or, of those -- never the other way in the blocks
   counted -- or UINT32_MAX. */
static Ref strip_width(const IrFunc *f, Ref v) {
  while (v < f->ninsts && (f->insts[v].op == I_EXTENDU || f->insts[v].op == I_WRAP))
    v = f->argpool[f->insts[v].args_off];
  return v;
}

/* What block s and the blocks after it first do with the element at idx:
   1 a store, -1 a read, 0 neither within the search.  A test's two ways
   are both searched, its likely way alone where the rules name one, and
   a read down any way decides. */
static int first_access(const IrFunc *f, const Block *s, Ref idx, int strong, int hops, uint32_t *budget) {
  for (;;) {
    for (uint32_t i = 0; i < s->ninsts; i++) {
      const Inst *x = &f->insts[s->insts[i]];
      if ((x->op != I_ARRAY_SET && x->op != I_ARRAY_GET) || x->nargs < 2) continue;
      if (strip_width(f, f->argpool[x->args_off + 1]) != idx) continue;
      return x->op == I_ARRAY_SET ? 1 : -1;
    }
    if (!hops-- || !*budget) return 0;
    --*budget;
    if (s->term == T_JUMP && s->nsuccs == 1) {
      s = &f->blocks[s->succs[0].target];
    } else if (s->term == T_BRIF && s->nsuccs == 2) {
      int bias = cond_bias(f, s->term_arg, 0, true, strong);
      if (bias) { s = &f->blocks[s->succs[bias > 0 ? 0 : 1].target]; continue; }
      int x = first_access(f, &f->blocks[s->succs[0].target], idx, strong, hops, budget);
      int y = first_access(f, &f->blocks[s->succs[1].target], idx, strong, hops, budget);
      return x < 0 || y < 0 ? -1 : x > 0 || y > 0 ? 1 : 0;
    } else {
      return 0;
    }
  }
}

/* Whether the test c of block b, an index against a GC length, is ahead of
   a write of that element: down the ways from the side the index is inside
   on, the first access at the index is an array.set.  A store past the end
   is how a Lua table grows -- t[i] = x in a loop from 1, or t[#t + 1] = x
   -- so that test goes either way (awfy_sieve's loop that fills its table
   of flags took the far side every time); a read past the end is rare. */
static bool guards_store(const IrFunc *f, const Block *b, Ref c, int strong) {
  static _Atomic int off = -1;
  if (off < 0) off = warmc_getenv("WARMC_NO_STORE_GUARD") != NULL;
  if (off) return false;
  bool neg = false;
  while (c < f->ninsts && f->insts[c].op == I_EQZ) { c = f->argpool[f->insts[c].args_off]; neg = !neg; }
  if (c >= f->ninsts) return false;
  const Inst *in = &f->insts[c];
  if (in->nargs != 2 || (in->op != I_GEU && in->op != I_GTU && in->op != I_LTU && in->op != I_LEU))
    return false;
  const Ref *a = &f->argpool[in->args_off];
  if (!gc_length(f, a[1])) return false;
  Ref idx = strip_width(f, a[0]);
  bool inside_true = (in->op == I_LTU || in->op == I_LEU) != neg;
  uint32_t budget = 12;
  return first_access(f, &f->blocks[b->succs[inside_true ? 0 : 1].target], idx, strong, 4, &budget) > 0;
}

static uint32_t unlikely_way(const IrFunc *f, const Block *b, int strong) {
  if (b->term != T_BRIF || b->nsuccs != 2 || b->succs[0].target == b->succs[1].target ||
      b->succs[0].eh || b->succs[1].eh)
    return UINT32_MAX;
  int bias = cond_bias(f, b->term_arg, 0, true, strong);
  if (bias && guards_store(f, b, b->term_arg, strong)) return UINT32_MAX;
  return bias > 0 ? 1 : bias < 0 ? 0 : UINT32_MAX;
}

uint32_t ir_unlikely_way(const IrFunc *f, const Block *b) { return unlikely_way(f, b, 1); }

/* Whether block b's test is a null test and nothing else, through eqz: the
   rare way of one is the null's by the rule, and as often the way a walk
   of a tree or a list takes at every leaf. */
bool ir_test_bare_null(const IrFunc *f, const Block *b) {
  if (b->term != T_BRIF || b->chained) return false;
  Ref c = b->term_arg;
  while (c < f->ninsts && f->insts[c].op == I_EQZ) c = f->argpool[f->insts[c].args_off];
  return c < f->ninsts && f->insts[c].op == I_REF_IS_NULL;
}

/* the same without the guesses: no test of a tag */
uint32_t ir_unlikely_way_sure(const IrFunc *f, const Block *b) { return unlikely_way(f, b, 2); }

static int branch_bias(const IrFunc *f, const Block *b, bool emit) {
  if (b->term != T_BRIF || b->nsuccs != 2) return 0;
  return cond_bias(f, b->term_arg, 0, emit, false);
}

bool ir_reads_low32(const IrFunc *f, Ref u, uint32_t j) {
  const Inst *in = &f->insts[u];
  switch (in->op) {
    case I_ADD: case I_SUB: case I_MUL: case I_AND: case I_OR: case I_XOR:
    case I_SHL: case I_SHRU: case I_SHRS: case I_ROTL: case I_ROTR:
    case I_EQ: case I_NE: case I_LTS: case I_LTU: case I_GTS: case I_GTU:
    case I_LES: case I_LEU: case I_GES: case I_GEU: case I_EQZ:
    case I_CLZ: case I_CTZ: case I_POPCNT: case I_EXT8S: case I_EXT16S:
    case I_EXTENDU: case I_EXTENDS: case I_CONVERTS: case I_CONVERTU:
    case I_REINTERPRET: case I_SELECT: case I_GLOBAL_SET:
      return true;
    case I_STORE: return j == 1 && MEMF_SIZE(in->imm2) <= 2;
    case I_MEM_ADDR: case I_MEM_PTR: return j == 0;
    /* an array's index, an i32, compared and scaled as a w register (arm64
       isel; where a wrap is an instruction, x86-64, nothing asks): the wrap
       of a 64-bit index -- Lua's 1-based i less 1 -- was a mov wN, wN
       before each access, 6% of luawasm awfy_permute's samples */
    case I_ARRAY_GET: case I_ARRAY_SET: {
      static _Atomic int off = -1;
      if (off < 0) off = warmc_getenv("WARMC_NO_ARR_LOW32") != NULL;
      /* (and the value the index is less than, GCF_BIASARG, scaled as a w
         register too) */
      return (j == 1 || ((in->imm2 & GCF_BIASARG) && j == GCF_BIAS_AT(in->op))) && !off;
    }
    /* a 32-bit table's index, compared and scaled as a w register: Go's
       closure calls take it from the function value's high bits */
    case I_CALL_INDIRECT: case I_RETURN_CALL_INDIRECT: return j + 1 == in->nargs;
    default: return false;
  }
}

static int layout_score_of(const IrFunc *f, const Block *b, uint32_t si, bool emit);

int ir_succ_score(const IrFunc *f, const Block *b, uint32_t si) {
  return layout_score_of(f, b, si, true);
}

/* emit: for the layout's own order and the way a branch is emitted, with the
   rules the allocator's order (f->order) leaves out: in that order they
   changed what the scan spilled (luawasm awfy_permute, 18.7M loads from the
   stack a run where 29.6M) */
static int layout_score_of(const IrFunc *f, const Block *b, uint32_t si, bool emit) {
  const Edge *e = &b->succs[si];
  const Block *t = &f->blocks[e->target];
  if (e->eh || t->is_pad) return -1000;

  if (t->diverges || t->cold) return -100;
  int score = 4 * (int)(t->loop_depth < 8 ? t->loop_depth : 8);
  int bias = branch_bias(f, b, emit);
  if (bias) score += (si == 0) ? bias : -bias;
  return score;
}

/* With defer, a loop's exit is not taken to a block that another way out
   of the same loop also reaches -- a block outside the loop whose one
   predecessor is in it, not yet reached by the search: it is taken from
   that one, so that the layout puts the block after it, which falls into
   it (WARMC_NO_EXIT_DEFER).  rsbench/btreemap's search of a node leaves its scan
   for the block that goes down to a child both when the keys run out and
   when the key is not the one it stopped at; taken from the first exit, the
   block came after the whole of the scan's other way, the found key's
   block in line between, and every way down a level took two branches
   where it takes one (0.87 the time).  Not for another test in the loop,
   whose exits to one block lay out as they did -- deferring those cost
   gobench/strswitch 8% and javabench/generic 7% -- nor for a way out of
   another loop of the same depth (asbench/mapint's two hash chains, 5%):
   the loop is the innermost one by its header (f->loop_head, which the
   first search's loop walk records).  A forward predecessor is one before
   the block in the last ordering's (rpo): ir_emit_order searches again with
   defer, for the layout alone. */
static bool dfs_defer_exit(IrFunc *f, const uint8_t *seen, uint32_t b, uint32_t t) {
  const Block *tb = &f->blocks[t];
  uint32_t d = f->blocks[b].loop_depth;
  if (tb->loop_depth >= d || t == b || b >= f->cap_loop_head || f->loop_head[b] == UINT32_MAX)
    return false;
  for (uint32_t p = 0; p < tb->npreds; p++) {
    uint32_t q = tb->preds[p];
    if (q == b || q >= f->nblocks || seen[q] || !f->blocks[q].reachable ||
        f->blocks[q].rpo >= tb->rpo)
      continue;
    /* the other way out of the same loop: a block outside it whose one
       predecessor is in it -- not another test in the loop, whose exits
       to one block lay out as they did, nor a way out of another loop */
    const Block *qb = &f->blocks[q];
    if (qb->loop_depth < d && qb->npreds == 1 && qb->preds[0] < f->cap_loop_head &&
        f->loop_head[qb->preds[0]] == f->loop_head[b]) {
      f->ord_defers++;
      return true;
    }
  }
  return false;
}

/* stk0 holds cap entries; a search that needs more moves to the heap */
static void dfs_post(IrFunc *f, uint32_t entry, uint8_t *seen, uint32_t *post,
                     uint32_t *n, bool by_score, bool defer, bool emit, uint32_t *stk0, uint32_t cap) {
  uint32_t sp = 0;
  uint32_t *stk = stk0;

#define DFS_PUSH(blk, ph) do {                                                 \
    if (sp == cap) {                                                           \
      cap *= 2;                                                                \
      if (stk == stk0) {                                                       \
        stk = xmalloc(cap * 2 * sizeof(uint32_t));                             \
        memcpy(stk, stk0, sp * 2 * sizeof(uint32_t));                          \
      } else stk = xrealloc(stk, cap * 2 * sizeof(uint32_t));                  \
    }                                                                          \
    stk[sp * 2] = (blk); stk[sp * 2 + 1] = (ph); sp++;                         \
  } while (0)

  DFS_PUSH(entry, 0);
  while (sp) {
    sp--;
    uint32_t bi = stk[sp * 2], leaving = stk[sp * 2 + 1];
    if (leaving) { post[(*n)++] = bi; continue; }
    if (seen[bi]) continue;
    seen[bi] = 1;
    Block *b = &f->blocks[bi];

    DFS_PUSH(bi, 1);

    if (!by_score || b->nsuccs < 2) {
      for (uint32_t s = b->nsuccs; s-- > 0;) DFS_PUSH(b->succs[s].target, 0);
      continue;
    }

    uint32_t idx[64];
    int sc[64];
    uint32_t ns = b->nsuccs < 64 ? b->nsuccs : 64;
    for (uint32_t i = 0; i < ns; i++) { idx[i] = i; sc[i] = layout_score_of(f, b, i, emit); }
    for (uint32_t i = 0; i < ns; i++)
      for (uint32_t j = i + 1; j < ns; j++)
        if (sc[idx[j]] < sc[idx[i]]) {
          uint32_t tmp = idx[i]; idx[i] = idx[j]; idx[j] = tmp;
        }

    for (uint32_t i = b->nsuccs; i-- > ns;) DFS_PUSH(b->succs[i].target, 0);
    /* (a block of one successor in a loop does not leave it: it would
       not be in the loop) */
    for (uint32_t i = ns; i-- > 0;) {
      uint32_t t = b->succs[idx[i]].target;
      if (!defer || !dfs_defer_exit(f, seen, bi, t)) DFS_PUSH(t, 0);
    }
  }
#undef DFS_PUSH
  if (stk != stk0) xfree(stk);
}

/* a block's dominator and predecessors, which are the graph's own */
static uint64_t dom_facts(const IrFunc *f, uint32_t i) {
  const Block *b = &f->blocks[i];
  uint64_t h = 1469598103934665603ull;
  if (!b->reachable) return h;
  h = (h ^ b->idom) * 1099511628211ull;
  for (uint32_t p = 0; p < b->npreds; p++) h = (h ^ b->preds[p]) * 1099511628211ull;
  return h;
}

static uint32_t *ord_tmp(IrFunc *f) {
  size_t words = 14 * (size_t)f->nblocks + 64;
  if (words > f->ord_tmp_cap) {
    xfree(f->ord_tmp);
    f->ord_tmp_cap = words + words / 2;
    f->ord_tmp = xmalloc(f->ord_tmp_cap * sizeof(uint32_t));
  }
  return f->ord_tmp;
}

/* The dominator tree's intervals (ir_dom_range), each block's children in
   the function's order.  w holds five arrays of the blocks' number and one
   more. */
static void dom_intervals(IrFunc *f, uint32_t *w) {
  uint32_t nb = f->nblocks, n = f->norder;
  uint32_t *kids_at = w;   w += nb + 1;
  uint32_t *kids = w;      w += nb + 1;
  uint32_t *fill = w;      w += nb + 1;
  uint32_t *dstack = w;    w += nb + 1;
  uint32_t *taken = w;
  for (uint32_t i = 0; i < f->nblocks; i++) {
    f->blocks[i].dom_in = UINT32_MAX;
    f->blocks[i].dom_out = 0;
  }
  if (n) {
    memset(kids_at, 0, ((size_t)nb + 1) * sizeof(uint32_t));
    for (uint32_t i = 1; i < n; i++) {
      uint32_t bi = f->order[i], d = f->blocks[bi].idom;
      if (d != REF_NONE && d != bi) kids_at[d + 1]++;
    }
    for (uint32_t i = 0; i < f->nblocks; i++) kids_at[i + 1] += kids_at[i];
    for (uint32_t i = 0; i < f->nblocks; i++) fill[i] = kids_at[i];
    for (uint32_t i = 1; i < n; i++) {
      uint32_t bi = f->order[i], d = f->blocks[bi].idom;
      if (d != REF_NONE && d != bi) kids[fill[d]++] = bi;
    }

    uint32_t *stack = dstack;
    uint32_t sp = 0, clock = 0;
    stack[sp] = f->entry; taken[sp] = 0;
    f->blocks[f->entry].dom_in = clock++;
    while (1) {
      uint32_t bi = stack[sp];
      if (taken[sp] < kids_at[bi + 1] - kids_at[bi]) {
        uint32_t c = kids[kids_at[bi] + taken[sp]++];
        f->blocks[c].dom_in = clock++;
        sp++;
        stack[sp] = c; taken[sp] = 0;
        continue;
      }
      f->blocks[bi].dom_out = clock++;
      if (!sp) break;
      sp--;
    }
  }
}

/* Returns whether every retreating edge was natural, which makes the graph
   reducible: then the dominators, the predecessor lists and the loop depths
   are the graph's own and not the search order's, and a second ordering
   given keep = OK_ALL takes them as they are and renumbers only what
   follows the order -- rpo, and the dominator tree's interval numbering.
   The dominators and the predecessor lists are the graph's own whatever
   its cycles: the second ordering of a graph that is not reducible, given
   OK_DOMS, takes those two and finds the loops by its own search -- Go's
   functions once their dispatch is threaded, each ordered twice, where
   finding the same dominators again was a quarter of the second. */
enum { OK_NONE, OK_DOMS, OK_ALL };
static bool order_once(IrFunc *f, bool by_score, int keep, bool noloops) {
  bool reducible = true;
  /* Every array below is the function's blocks long, or one more, and the
     search's stack twice that: carved from one buffer the function keeps.
     An ordering is redone after most passes that touch the graph, and this
     runs twice for each -- 118,000 times in compiling stdgotests/webtext --
     where allocating its dozen arrays each time was half a percent. */
  uint32_t nb = f->nblocks;
  uint32_t *w = ord_tmp(f);
  /* (what threading noted is of the graph before this ordering) */
  f->nthr_edges = f->nthr_copies = 0;
  f->ord_nblocks = nb;
  f->dom_stale = false;
  f->order_whole = false;
  uint32_t *post = w;      w += nb;
  uint32_t *dstk = w;      w += 2 * ((size_t)nb + 8);
  uint32_t *stamp = w;     w += nb + 1;
  uint32_t *kids_at = w;   w += 5 * ((size_t)nb + 1);   /* dom_intervals' */
  uint32_t *lstack = w;    w += nb + 1;
  uint32_t *body = w;      w += nb + 1;
  uint8_t *seen = (uint8_t *)w;   w += nb / 4 + 1;
  uint8_t *inloop = (uint8_t *)w; w += nb / 4 + 1;
  uint8_t *fwd = (uint8_t *)w;
  memset(seen, 0, nb);
  uint32_t n = 0;
  dfs_post(f, f->entry, seen, post, &n, by_score, false, false, dstk, nb + 8);

  if (n > f->cap_order) {
    f->order = ir_grow(f, f->order, (size_t)f->cap_order * sizeof(uint32_t),
                       (size_t)n * sizeof(uint32_t));
    f->cap_order = n;
  }
  f->norder = n;
  for (uint32_t i = 0; i < n; i++) f->order[i] = post[n - 1 - i];
  for (uint32_t i = 0; i < f->nblocks; i++) {
    f->blocks[i].reachable = seen[i] != 0;
    f->blocks[i].rpo = 0xffffffffu;
    if (keep != OK_ALL) f->blocks[i].loop_depth = 0;
  }
  for (uint32_t i = 0; i < n; i++) f->blocks[f->order[i]].rpo = i;

  /* (WARMC_VERIFY_GATES=1: what OK_DOMS keeps made anew all the same, and
     compared) */
  uint64_t *kept = NULL;
  if (keep == OK_DOMS && g_order_light == 2) {
    kept = xmalloc((nb ? nb : 1) * sizeof(uint64_t));
    for (uint32_t i = 0; i < nb; i++) kept[i] = dom_facts(f, i);
  }
  if (!keep || kept) {
  ir_recompute_preds(f);

  for (uint32_t i = 0; i < f->nblocks; i++) f->blocks[i].idom = REF_NONE;
  f->blocks[f->entry].idom = f->entry;
  /* Every block a walk passes for one block's predecessors lies below the
     dominator found so far, which only climbs, so a later walk that meets
     one already has its answer.  Without the stamps a landing pad that
     thousands of calls unwind to walked the dominator chain once for each
     of them: Kotlin's main, nine tenths of its compile. */
  memset(stamp, 0, nb * sizeof(uint32_t));
  uint32_t cur = 0;
  bool changed = true;
  while (changed) {
    changed = false;
    for (uint32_t i = 1; i < n; i++) {
      uint32_t bi = f->order[i];
      Block *b = &f->blocks[bi];
      uint32_t newidom = REF_NONE;
      cur++;
      for (uint32_t p = 0; p < b->npreds; p++) {
        uint32_t pi = b->preds[p];
        if (f->blocks[pi].idom == REF_NONE) continue;
        if (newidom == REF_NONE) { newidom = pi; stamp[pi] = cur; continue; }
        uint32_t x = pi, y = newidom;
        while (x != y) {
          while (f->blocks[x].rpo > f->blocks[y].rpo) {
            if (stamp[x] == cur) { x = y; break; }
            stamp[x] = cur;
            x = f->blocks[x].idom;
          }
          while (f->blocks[y].rpo > f->blocks[x].rpo) {
            stamp[y] = cur;
            y = f->blocks[y].idom;
          }
        }
        newidom = x;
        stamp[x] = cur;
      }
      if (newidom != REF_NONE && b->idom != newidom) { b->idom = newidom; changed = true; }
    }
  }
  }
  if (kept) {
    for (uint32_t i = 0; i < nb; i++)
      if (kept[i] != dom_facts(f, i))
        warmc_fatal("WARMC_VERIFY_GATES: block %u's dominator or predecessors differ "
                    "by the search that orders a graph not reducible", i);
    xfree(kept);
  }

  dom_intervals(f, kids_at);

  /* Each back edge's loop body, walked up from the latch.  The walk lists
     the blocks it marks, so a loop costs its own size: clearing and scanning
     every block per back edge made this blocks times loops, which in a
     function of 78,000 blocks and 300 loops was most of the compile. */
  if (keep == OK_ALL) return true;
  if (noloops) {
    /* the caller reads no depth: only whether every edge back is natural,
       and with one that is not, the loops after all -- its second search
       takes its successors by them */
    bool all = true;
    for (uint32_t i = 0; i < n && all; i++) {
      uint32_t bi = f->order[i];
      const Block *b = &f->blocks[bi];
      for (uint32_t s = 0; s < b->nsuccs && all; s++) {
        uint32_t t = b->succs[s].target;
        if (f->blocks[t].rpo <= b->rpo && !block_dominates(f, t, bi)) all = false;
      }
    }
    if (all) return true;
  }
  memset(inloop, 0, nb);
  memset(fwd, 0, nb);
  if (f->cap_loop_head < nb) {
    xfree(f->loop_head);
    f->cap_loop_head = nb + nb / 2 + 8;
    f->loop_head = xmalloc(f->cap_loop_head * sizeof(uint32_t));
  }
  for (uint32_t i = 0; i < nb; i++) f->loop_head[i] = UINT32_MAX;
  uint32_t *stack = lstack;
  for (uint32_t i = 0; i < n; i++) {
    uint32_t bi = f->order[i];
    Block *b = &f->blocks[bi];
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      uint32_t t = b->succs[s].target;
      if (f->blocks[t].rpo > b->rpo) continue;
      bool natural = block_dominates(f, t, bi);
      if (!natural) reducible = false;
      uint32_t sp = 0, nbody = 0;
      inloop[t] = 1;
      body[nbody++] = t;

      if (bi != t) { inloop[bi] = 1; body[nbody++] = bi; stack[sp++] = bi; }
      while (sp) {
        uint32_t cur = stack[--sp];
        Block *c = &f->blocks[cur];
        for (uint32_t p = 0; p < c->npreds; p++)
          if (!inloop[c->preds[p]]) {
            inloop[c->preds[p]] = 1;
            body[nbody++] = c->preds[p];
            stack[sp++] = c->preds[p];
          }
      }
      if (!natural) {
        /* Only the blocks t reaches stay.  The walk from t need not leave
           the body: a block on a path from t to one in the body reaches bi
           through that one, without passing t, so it is in the body too.
           Walking the whole function from t, once for each such edge, was
           a tenth of compiling Go, whose threaded dispatch leaves hundreds
           of them. */
        fwd[t] = 1; sp = 0; stack[sp++] = t;
        while (sp) {
          uint32_t cur = stack[--sp];
          Block *c = &f->blocks[cur];
          for (uint32_t e = 0; e < c->nsuccs; e++) {
            uint32_t g = c->succs[e].target;
            if (inloop[g] && !fwd[g]) { fwd[g] = 1; stack[sp++] = g; }
          }
        }
        for (uint32_t j = 0; j < nbody; j++)
          if (!fwd[body[j]]) inloop[body[j]] = 0;
        for (uint32_t j = 0; j < nbody; j++) fwd[body[j]] = 0;
      }
      for (uint32_t j = 0; j < nbody; j++) {
        uint32_t k = body[j];
        if (!inloop[k]) continue;
        inloop[k] = 0;
        if (natural && !ir_dom_range(f, t, k))
          warmc_fatal("internal: block %u is in the loop headed by %u but "
                      "is not dominated by it", k, t);
        f->blocks[k].loop_depth++;
        /* the innermost: an inner loop's header comes after the outer's */
        if (f->loop_head[k] == UINT32_MAX || f->blocks[t].rpo > f->blocks[f->loop_head[k]].rpo)
          f->loop_head[k] = t;
      }
    }
  }
  return reducible;
}

static bool diverge_step(IrFunc *f, uint32_t i) {
  Block *b = &f->blocks[i];
  if (!b->diverges) return false;
  for (uint32_t s = 0; s < b->nsuccs; s++)
    if (!f->blocks[b->succs[s].target].diverges) {
      b->diverges = false;
      return true;
    }
  return false;
}

static void mark_diverging(IrFunc *f) {
  for (uint32_t i = 0; i < f->nblocks; i++)
    f->blocks[i].diverges = f->blocks[i].term != T_RETURN;

  bool changed = true;
  while (changed) {
    changed = false;
    for (uint32_t k = f->norder; k-- > 0;)
      if (diverge_step(f, f->order[k])) changed = true;
  }
}

static size_t order_sig_len_of(const IrFunc *f) {
  size_t k = 2;
  for (uint32_t i = 0; i < f->nblocks; i++)
    k += 5 + 2 * (size_t)f->blocks[i].nsuccs;
  return k;
}

static void order_sig_fill(const IrFunc *f, uint32_t *o) {
  size_t k = 0;
  o[k++] = f->nblocks;
  o[k++] = f->entry;
  for (uint32_t i = 0; i < f->nblocks; i++) {
    const Block *b = &f->blocks[i];
    o[k++] = b->reachable;
    o[k++] = b->is_pad;
    o[k++] = b->term;
    o[k++] = b->nsuccs;
    o[k++] = (uint32_t)(branch_bias(f, b, false) + 2);
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      o[k++] = b->succs[s].target;
      o[k++] = b->succs[s].eh;
    }
  }
}

/* How many of the function's runs reach each block, as a share of its
   entry, by the one estimate that needs no profile: every branch splits
   evenly between the successors that can return, and a path that cannot
   gets nothing.  Only the top level is split.  A loop is taken whole -- it
   runs when its header is reached, its blocks share the header's share,
   and its exits divide that share between them -- so inside a loop this is
   what reaches the loop, and how often the loop goes round stays the loop
   depth's business, as everywhere else.  It is a guess, and its users
   take it only where being wrong costs little: it tells the growth path
   of a push from the push.  Needs ir_order's dominators, depths and RPO. */
void ir_path_share(const IrFunc *f, float *share) {
  uint32_t nb = f->nblocks;
  uint32_t *top = xmalloc((nb ? nb : 1) * sizeof(uint32_t));
  uint32_t *nexit = xcalloc(nb ? nb : 1, sizeof(uint32_t));
  for (uint32_t i = 0; i < nb; i++) share[i] = 0;
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    uint32_t bi = f->order[oi], t = bi;
    while (f->blocks[t].loop_depth && t != f->entry &&
           f->blocks[t].idom != REF_NONE && f->blocks[t].idom != t &&
           f->blocks[f->blocks[t].idom].loop_depth)
      t = f->blocks[t].idom;
    top[bi] = f->blocks[bi].loop_depth ? t : bi;
  }
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    const Block *b = &f->blocks[f->order[oi]];
    if (!b->loop_depth) continue;
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      const Block *t = &f->blocks[b->succs[s].target];
      if (!t->loop_depth && t->rpo > b->rpo && !t->diverges &&
          !b->succs[s].eh)
        nexit[top[f->order[oi]]]++;
    }
  }
  share[f->entry] = 1;
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    uint32_t bi = f->order[oi];
    const Block *b = &f->blocks[bi];
    if (b->loop_depth && top[bi] != bi) share[bi] = share[top[bi]];
    uint32_t n = 0;
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      const Block *t = &f->blocks[b->succs[s].target];
      if (t->rpo <= b->rpo || t->diverges || b->succs[s].eh) continue;
      if (b->loop_depth && t->loop_depth) continue;
      n++;
    }
    if (!n) continue;
    float out = b->loop_depth ? share[top[bi]] / (float)nexit[top[bi]]
                              : share[bi] / (float)n;
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      uint32_t ti = b->succs[s].target;
      const Block *t = &f->blocks[ti];
      if (t->rpo <= b->rpo || t->diverges || b->succs[s].eh) continue;
      if (b->loop_depth && t->loop_depth) continue;
      share[ti] += out;
    }
  }
  for (uint32_t i = 0; i < nb; i++) if (share[i] > 1) share[i] = 1;
  xfree(top); xfree(nexit);
}

void ir_order(IrFunc *f) { (void)ir_order_changed(f); }

/* A block in a loop that only a conditional branch reaches, that goes on,
   through blocks only it reaches, to where the branch's other edge goes,
   calling on the way: rsbench/vecgrow's push growing its vector.  In line,
   the way round the loop past it takes two branches, the one over it and
   the back edge; emitted after the rest, one.  Where the call is frequent
   after all, it costs more than the branch to it and the one back, so not
   an arm taken where the branch's value, no comparison, is not zero -- a
   pointer there to walk or to free, a bit that is set: Go's allocator
   marks a root for each bit set in a block's state (gobench/bintree takes
   0.92 the time with those calls in line, gobench/alloc 0.96) -- nor one
   that calls the function itself, a recursion's own call: the loop TinyGo
   makes of fib's second call took the branch out and the one back at every
   call (gobench/recurse, 0.68 the time in line).  The blocks after it
   follow it there, as only it leads to them (WARMC_CALL_ARM_ALL=1: every
   such arm). */
static bool call_arm(const IrFunc *f, uint32_t bi) {
  const Block *b = &f->blocks[bi];
  if (!b->loop_depth || bi == f->entry || b->npreds != 1) return false;
  const Block *p = &f->blocks[b->preds[0]];
  if (p->term != T_BRIF || p->nsuccs != 2) return false;
  uint32_t other = p->succs[0].target == bi ? p->succs[1].target : p->succs[0].target;
  if (other == bi) return false;
  static _Atomic int all = -1;
  if (all < 0) all = warmc_getenv("WARMC_CALL_ARM_ALL") != NULL;
  if (!all) {
    Ref c = p->term_arg;
    bool zero = p->succs[0].target != bi;
    while (c < f->ninsts && f->insts[c].op == I_EQZ) { c = f->argpool[f->insts[c].args_off]; zero = !zero; }
    if (c < f->ninsts && !zero) {
      uint16_t op = f->insts[c].op;
      if (op != I_EQ && op != I_NE && !(op >= I_LTS && op <= I_GEU)) return false;
    }
  }
  bool calls = false;
  for (int steps = 0; steps < 8; steps++) {
    for (uint32_t i = 0; i < b->ninsts && !calls; i++) {
      const Inst *in = &f->insts[b->insts[i]];
      uint16_t op = in->op;
      if (op == I_CALL && in->imm == f->func_index && !all) return false;
      calls = op == I_CALL || op == I_CALL_INDIRECT || op == I_CALL_REF ||
              op == I_CONT_OP;
    }
    if (b->term != T_JUMP || b->nsuccs != 1 || b->succs[0].eh) return false;
    uint32_t t = b->succs[0].target;
    if (t == other) return calls;
    b = &f->blocks[t];
    if (b->npreds != 1) return false;
  }
  return false;
}

/* A loop's latch -- a jump back to its header, or a test that branches
   back -- is laid out above the header where that saves a branch: a way
   round the loop that branched to the latch and from there back to the
   header falls from the latch into the header instead, one taken branch
   where it took two, and a latch that tests makes its exit the branch.  The
   block laid out before the latch, where it falls into it, branches to it
   now, a branch more on its way round; what enters the loop branches over
   the latch to the header, once.  So the latch goes up where no block falls
   into it -- musl's fmodf, whose other way round returns (rsbench/chunks
   takes 0.76 the time) -- or where three or more reach it, the ones that
   branch to it more than the one that falls in, each taken as likely as
   another: rsbench/tokenize's split_whitespace takes each of its nine ways
   round a character to the test of the string's end, which LLVM lays out
   the same way.  With two, one of which falls in, the branch that one
   gains cost asbench/smallint's saturating loop 2% and cbench/half's 4%. */
static void rotate_loops(IrFunc *f, uint32_t *eo, uint32_t n, const uint8_t *late) {
  f->loop_top = ir_alloc(f, (f->nblocks ? f->nblocks : 1) * sizeof(uint32_t));
  for (uint32_t i = 0; i < f->nblocks; i++) f->loop_top[i] = UINT32_MAX;
  if (warmc_getenv("WARMC_NO_LOOP_TOP")) return;
  uint32_t *pos = xmalloc((f->nblocks ? f->nblocks : 1) * sizeof(uint32_t));
  for (uint32_t i = 0; i < f->nblocks; i++) pos[i] = UINT32_MAX;
  for (uint32_t i = 0; i < n; i++) pos[eo[i]] = i;
  for (uint32_t i = 0; i < n; i++) {
    uint32_t h = eo[i];
    const Block *hb = &f->blocks[h];
    uint32_t l = UINT32_MAX, nl = 0;
    for (uint32_t p = 0; p < hb->npreds; p++)
      if (f->blocks[hb->preds[p]].rpo >= hb->rpo) { l = hb->preds[p]; nl++; }
    /* one latch, emitted after the header with the same late blocks or not */
    if (nl != 1 || pos[l] == UINT32_MAX || pos[l] < i || late[l] != late[h]) continue;
    /* a jump back, or a test whose other way leaves */
    const Block *lb = &f->blocks[l];
    if (lb->term != T_JUMP && lb->term != T_BRIF) continue;
    /* not a loop's header itself, a one-block loop's among them */
    bool header = false;
    for (uint32_t p = 0; p < lb->npreds; p++)
      header |= f->blocks[lb->preds[p]].rpo >= lb->rpo;
    if (header) continue;
    bool falls = false;
    for (uint32_t p = 0; p < lb->npreds; p++) falls |= lb->preds[p] == eo[pos[l] - 1];
    if (falls && lb->npreds < 3) continue;
    /* l from its place to just above h */
    for (uint32_t j = pos[l]; j > i; j--) { eo[j] = eo[j - 1]; pos[eo[j]] = j; }
    eo[i] = l; pos[l] = i;
    f->loop_top[h] = l;
    i++;
  }
  xfree(pos);
}

uint32_t ir_loop_header_at(const IrFunc *f, uint32_t t) {
  const Block *b = &f->blocks[t];
  if (!b->loop_depth || f->loop_top[t] != UINT32_MAX) return UINT32_MAX;
  for (uint32_t p = 0; p < b->npreds; p++)
    if (f->blocks[b->preds[p]].rpo >= b->rpo) return t;
  for (uint32_t k = 0; k < b->nsuccs; k++)
    if (f->loop_top[b->succs[k].target] == t) return b->succs[k].target;
  return UINT32_MAX;
}

const uint32_t *ir_emit_order(IrFunc *f, uint32_t skip, uint32_t *n) {
  /* The layout's order: the scored search again with loops' exits
     deferred (dfs_defer_exit), into an order of its own.  f->order, which
     every pass and the allocator read, stays as it was: with the deferral
     in it their choices followed it -- luawasm's fannkuch spilled 1141
     values where it spills 1006, 7% slower, and spectralnorm and nbody 5%.
     The deferred block is taken from its other predecessor, which the
     search always comes to: the forward edges order the blocks, and the
     block, outside the loop, does not lead to that one. */
  static _Atomic int defer_on = -1;
  if (defer_on < 0) defer_on = warmc_getenv("WARMC_NO_EXIT_DEFER") == NULL;
  const uint32_t *order = f->order;
  f->ord_defers = 0;
  bool emit_bias = bias_gc_on();
  if ((defer_on || emit_bias) && f->reducible && f->cap_loop_head >= f->nblocks && f->norder) {
    uint32_t nb = f->nblocks, m = 0;
    uint8_t *seen = xcalloc(nb, 1);
    uint32_t *post = xmalloc(nb * sizeof(uint32_t));
    uint32_t *stk = xmalloc(2 * ((size_t)nb + 8) * sizeof(uint32_t));
    dfs_post(f, f->entry, seen, post, &m, true, defer_on, emit_bias, stk, nb + 8);
    if ((f->ord_defers || emit_bias) && m == f->norder) {
      uint32_t *deferred = ir_alloc(f, m * sizeof(uint32_t));
      for (uint32_t i = 0; i < m; i++) deferred[i] = post[m - 1 - i];
      order = deferred;
    }
    xfree(seen);
    xfree(post);
    xfree(stk);
  }
  uint32_t *eo = ir_alloc(f, (f->norder ? f->norder : 1) * sizeof(uint32_t));
  /* late: the outline blocks and the call arms, and what only they lead
     to, as the trap of Go's pruned resume cases; the order has a block's
     predecessors before it but for a loop's back edges, which keep a block
     where it is */
  uint8_t *late = ir_alloc(f, f->nblocks ? f->nblocks : 1);
  memset(late, 0, f->nblocks);
  static _Atomic int cold_late = -1;
  if (cold_late < 0) cold_late = warmc_getenv("WARMC_NO_COLD_LATE") == NULL;
  static _Atomic int unlike_late = -1;
  if (unlike_late < 0) unlike_late = warmc_getenv("WARMC_NO_UNLIKELY_LATE") == NULL;
  static _Atomic int null_late = -1;
  if (null_late < 0) null_late = warmc_getenv("WARMC_NULL_LATE") != NULL;
  /* How late: a block's count of rare ways on the way to it with the
     fewest, up to LATE_MAX, and the blocks are emitted by that count.  The
     copies pass_hot_tails makes are reached by one, and the rare arms off
     them by two: in one run with them, in the order's own turn, each arm
     sat between a copy and the copy after it, which the copy then jumped
     over -- luawasm's awfy_storage, whose method lookup misses the
     object's own slots every time and so runs in the copies, took eight
     jumps more a call (1.08 the time; WARMC_NO_LATE_TIERS=1 emits them in
     one run). */
#define LATE_MAX 3
  static _Atomic int tiers = -1;
  if (tiers < 0) tiers = warmc_getenv("WARMC_NO_LATE_TIERS") == NULL;
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    uint32_t bi = f->order[oi];
    const Block *b = &f->blocks[bi];
    uint32_t flagged = b->outline || (cold_late && b->cold) || call_arm(f, bi);
    uint32_t least = bi != f->entry && b->npreds ? LATE_MAX : 0, rare = 0;
    for (uint32_t p = 0; p < b->npreds && least; p++) {
      uint32_t pb = b->preds[p];
      const Block *P = &f->blocks[pb];
      /* a block the unlikely way of a test reaches (ir_unlikely_way), where
         the test is not the block's own loop's way round, which keeps the
         block where it is */
      uint32_t w = unlike_late && P->rpo < b->rpo ? ir_unlikely_way(f, P) : UINT32_MAX;
      /* (not a null test's and nothing else's: null is as often the way
         things are -- a table with no hash part, which luawasm's store
         past the end tests for -- and awfy_sieve's loop that fills its
         table left the line for the store and came back on every trip,
         1.10 the time; WARMC_NULL_LATE=1 moves those too) */
      if (w != UINT32_MAX && !null_late && ir_test_bare_null(f, P)) w = UINT32_MAX;
      if (w != UINT32_MAX && P->succs[w].target == bi && P->succs[w ^ 1].target != bi) {
        /* (a rare way in: after the latest block that has one, so that
           none of them jumps over the arm to what follows it) */
        if (late[pb] + 1u > rare) rare = late[pb] + 1u;
      } else if (late[pb] < least) {
        least = late[pb];
      }
    }
    if (rare && rare < least) least = rare;
    if (least < flagged) least = flagged;
    if (least > LATE_MAX) least = LATE_MAX;
    late[bi] = (uint8_t)(tiers || !least ? least : 1);
  }
  uint32_t k = 0;
  for (uint8_t pass = 0; pass <= LATE_MAX; pass++)
    for (uint32_t oi = 0; oi < f->norder; oi++) {
      uint32_t bi = order[oi];
      if (bi != skip && late[bi] == pass) eo[k++] = bi;
    }
  *n = k;
  rotate_loops(f, eo, k, late);
  g_stats.exit_defers += f->ord_defers;
  return eo;
}

/* What ir_order finds of each block's reachability, loop depth and
   divergence, without the layout it then orders the blocks in: for a
   reader of those alone, between changes to the graph -- the inliner,
   scoring the calls a splice copied in.  When the graph is reducible
   ir_order's second ordering keeps them as its first found them, and
   otherwise finds them again in its own order, which this does too.  The
   order and the dominator tree are left as that ordering made them, and
   the next ir_order makes them again whatever the graph. */
void ir_order_depths(IrFunc *f) {
  pthread_once(&g_dom_check_once, dom_check_init);
  bool reducible = order_once(f, false, OK_NONE, false);
  mark_diverging(f);
  if (!reducible) order_once(f, true, OK_DOMS, false);
  f->order_sig_valid = false;
}

/* Each block's reachability from the entry, as ir_order's search finds
   it, and nothing else: for a reader of that alone after a change that
   can only take blocks out of reach.  The next ir_order makes the rest. */
void ir_mark_reachable(IrFunc *f) {
  uint32_t nb = f->nblocks;
  uint32_t *stk = xmalloc((nb ? nb : 1) * sizeof(uint32_t));
  for (uint32_t i = 0; i < nb; i++) f->blocks[i].reachable = false;
  uint32_t sp = 0;
  if (f->entry < nb) {
    f->blocks[f->entry].reachable = true;
    stk[sp++] = f->entry;
  }
  while (sp) {
    const Block *b = &f->blocks[stk[--sp]];
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      uint32_t t = b->succs[s].target;
      if (f->blocks[t].reachable) continue;
      f->blocks[t].reachable = true;
      stk[sp++] = t;
    }
  }
  xfree(stk);
  f->order_sig_valid = false;
}

/* The graph as it is against the one the last ir_order ordered, filled into
   order_sig_new: true when they are the same. */
static bool order_sig_same(IrFunc *f) {
  size_t len = order_sig_len_of(f);
  if (len > f->order_sig_cap) {
    size_t osc_ = f->order_sig_cap;
    f->order_sig_cap = len * 2;
    f->order_sig = ir_grow(f, f->order_sig, osc_ * sizeof(uint32_t),
                           f->order_sig_cap * sizeof(uint32_t));
    f->order_sig_new = ir_grow(f, f->order_sig_new, osc_ * sizeof(uint32_t),
                               f->order_sig_cap * sizeof(uint32_t));
  }
  order_sig_fill(f, f->order_sig_new);
  return f->order_sig_valid && f->order_sig_len == len &&
         memcmp(f->order_sig, f->order_sig_new, len * sizeof(uint32_t)) == 0;
}

/* Whether what the last ir_order found still holds: nothing it reads of
   the graph has changed since. */
bool ir_order_current(IrFunc *f) {
  return f->order_sig_valid && order_sig_same(f);
}

/* What a light ordering finds: each block's reachability, dominator and
   predecessors, and which of its edges go back. */
static uint64_t order_facts(const IrFunc *f, uint32_t i) {
  const Block *b = &f->blocks[i];
  uint64_t h = 1469598103934665603ull;
#define OF_MIX(v) do { h ^= (uint64_t)(v); h *= 1099511628211ull; } while (0)
  OF_MIX(b->reachable);
  if (!b->reachable) return h;
  OF_MIX(b->idom);
  OF_MIX(b->npreds);
  for (uint32_t p = 0; p < b->npreds; p++) OF_MIX(b->preds[p]);
  for (uint32_t s = 0; s < b->nsuccs; s++) OF_MIX(f->blocks[b->succs[s].target].rpo <= b->rpo);
#undef OF_MIX
  return h;
}

/* ir_order for a pass that orders between its own changes to the graph --
   jump threading, once for each edge it threads -- and reads nothing of a
   block's place in the order, its depth or its divergence: the first of
   ir_order's two searches, which takes a block's successors as they are
   listed, and of what follows it the part that is the graph's own and
   cheap -- reachability, predecessors, dominators and their intervals
   (ir_dom_range), and, the graph being reducible, which edges go back: an
   edge whose target dominates its source, whatever the search, so rpo may
   be compared along an edge.  f->order and rpo are that search's, a
   reverse postorder but not the one ir_order's second search makes, which
   takes the likelier successor first for the allocator and the layout; the
   dominator intervals are numbered by it; and loop depths, loop heads and
   divergence are not found at all (every depth is 0).  An irreducible
   graph, whose edges back are the search's, is ordered as ir_order orders
   it.  The graph's signature is left invalid, so the next ir_order orders
   it whole.

   The second search, with a branch's bias worked out for every block, the
   signature, made twice, and the walk of every loop's body were more than
   half of an ordering, and the orderings between threadings half the
   compile of a function with thousands of blocks: luawasm awfy_permute's
   f6, 8,000 blocks in reach and 26 loops of 600 blocks each on average,
   ordered after each of 617 threadings (WARMC_NO_ORDER_LIGHT=1 orders as
   ir_order does; WARMC_VERIFY_GATES=1 orders that way too after each light
   one and checks that every block's facts are the same; and
   test/run_same.py, that the code is the same either way, which it is
   while nothing between two threadings reads what a light ordering leaves
   out). */
void ir_order_light(IrFunc *f) {
  pthread_once(&g_dom_check_once, dom_check_init);
  if (!g_order_light) { ir_order(f); return; }
  bool reducible = order_once(f, false, OK_NONE, true);
  f->reducible = reducible;
  if (!reducible) {
    /* (the search that ir_order's order is of, for which edges go back by
       it; the loops stay the first search's, which found them for this
       one's scores and which no threading reads) */
    mark_diverging(f);
    order_once(f, true, OK_ALL, false);
  }
  f->order_sig_valid = false;
  if (g_order_light == 2) {
    uint32_t nb = f->nblocks;
    uint64_t *facts = xmalloc((nb ? nb : 1) * sizeof(uint64_t));
    for (uint32_t i = 0; i < nb; i++) facts[i] = order_facts(f, i);
    ir_order(f);
    for (uint32_t i = 0; i < nb; i++)
      if (facts[i] != order_facts(f, i))
        warmc_fatal("WARMC_VERIFY_GATES: the light ordering and ir_order differ on block %u "
                    "(reachable %d idom %u preds %u)", i,
                    f->blocks[i].reachable, f->blocks[i].idom, f->blocks[i].npreds);
    xfree(facts);
  }
}

void ir_thread_copy(IrFunc *f, uint32_t z, uint32_t model) {
  if (f->nthr_copies + 2 > f->cap_thr_copies) {
    f->cap_thr_copies = f->cap_thr_copies ? 2 * f->cap_thr_copies : 16;
    f->thr_copies = xrealloc(f->thr_copies, f->cap_thr_copies * sizeof(uint32_t));
  }
  f->thr_copies[f->nthr_copies++] = z;
  f->thr_copies[f->nthr_copies++] = model;
}

void ir_thread_edge(IrFunc *f, uint32_t src, uint32_t old, uint32_t z) {
  if (f->nthr_edges + 3 > f->cap_thr_edges) {
    f->cap_thr_edges = f->cap_thr_edges ? 2 * f->cap_thr_edges : 24;
    f->thr_edges = xrealloc(f->thr_edges, f->cap_thr_edges * sizeof(uint32_t));
  }
  f->thr_edges[f->nthr_edges++] = src;
  f->thr_edges[f->nthr_edges++] = old;
  f->thr_edges[f->nthr_edges++] = z;
}

/* one listing of p out of block t's predecessors, the others' order kept */
static bool pred_drop(Block *t, uint32_t p) {
  for (uint32_t i = 0; i < t->npreds; i++)
    if (t->preds[i] == p) {
      memmove(t->preds + i, t->preds + i + 1, (t->npreds - i - 1) * sizeof(uint32_t));
      t->npreds--;
      return true;
    }
  return false;
}

/* What ir_order_light finds, made from what the last ordering found and
   what threading says it did since (f->thr_copies, f->thr_edges) -- or
   false, where that does not say enough, with nothing changed that a whole
   ordering does not make anew.

   The graph before, G, was reducible, and its order O one in which every
   edge goes forward or to a block that dominates its source -- any
   search's reverse postorder of a reducible graph.  Threading made fresh
   blocks, each a copy of an old one, its model, with ways out the model
   has (to a block copied too, to the copy), and sent edges to them: an
   edge that went to the copy's model, or to a block that only jumps to the
   model.  So a path of the graph now, G', read with every copy as its
   model (and the jumping block put back before it), is a path of G.  No
   model, and no block an edge was taken from, has a retreating edge into
   it in G -- none heads a loop -- which is asked here.  Then:

   - A block that dominated another in G, and is neither a model nor a
     block that lost an edge, dominates it in G' (a path around it would
     be one in G), and it dominates a copy if it dominated the model.  A
     loop's header is such a block: every edge that went back still goes
     to a block that dominates its source, and so does a copy's edge to a
     header its model went back to.
   - With each copy put into O right after its model, every other edge
     goes forward: an old one as before; an edge sent to a copy, since its
     source came before the block it went to, which is the model or comes
     before it; a copy's edge where its model's went forward, to a block
     after the model, or to a copy, after that copy's model.

   So G' is reducible and the new order is one of its kind, which is all
   the threadings read of an order -- whether an edge goes back, by rpo
   along it.  In such an order a block is reachable if a block before it
   that is reachable has an edge to it, and its dominator is the nearest
   common one of those blocks, all final by then: one walk from the first
   block that lost an edge, since before it nothing changed -- no fresh
   block is before it, and no edge to a block before it went but those
   that go back, which decide nothing.  A block the walk finds out of
   reach leaves its successors' predecessor lists, as ir_recompute_preds
   lists only edges from blocks in reach; the lists are otherwise the old
   ones, in order, less the edges sent away, and the fresh blocks last in
   the order made (ir_add_edge), which is rising by number.

   Not made: the dominator intervals (f->dom_stale; WARMC_CHECK_DOM stops
   on a question asked of them); the order is not the one a search would
   make; and the loop depths are the last ordering's, a light one's zeros
   or not.  Jump threading reads none of them between two threadings.

   What the callers make sure of is asked too, and a whole ordering made
   where it does not hold: every fresh block noted, in the order made, a
   copy of an old block in reach with ways out that block has, and one way
   in -- an edge sent to it from an old block in reach, or another copy's. */
static bool order_threaded(IrFunc *f) {
  uint32_t nb0 = f->ord_nblocks, nb = f->nblocks, n = f->norder;
  uint32_t ne = f->nthr_edges / 3, nc = f->nthr_copies / 2;
  const uint32_t *E = f->thr_edges, *C = f->thr_copies;
  if (!f->reducible || nb - nb0 != nc) return false;
  uint32_t *w = ord_tmp(f);
  uint32_t *stamp = w;         w += nb + 1;
  uint32_t *key = w;           w += nc + 1;      /* a copy's model's place in O */
  uint32_t *srt = w;           w += nc + 1;      /* the copies by key, then by number */
  uint8_t *mark = (uint8_t *)w;                  /* 1 asked, 2 out of reach, 4 an edge sent to it */
  memset(mark, 0, nb);
#define OT_HEADS(x) ({                                                         \
    const Block *xb_ = &f->blocks[x];                                          \
    bool h_ = false;                                                           \
    if (!(mark[x] & 1)) {                                                      \
      mark[x] |= 1;                                                            \
      for (uint32_t p_ = 0; p_ < xb_->npreds && !h_; p_++)                     \
        h_ = xb_->preds[p_] < nb0 && f->blocks[xb_->preds[p_]].rpo >= xb_->rpo; \
    }                                                                          \
    h_; })
  /* the copies: made in order, each of an old block in reach that heads no
     loop, with ways out its model has */
  for (uint32_t k = 0; k < nc; k++) {
    uint32_t z = C[2 * k], m = C[2 * k + 1];
    if (z != nb0 + k || m >= nb0 || !f->blocks[m].reachable || m == f->entry) return false;
    if (OT_HEADS(m)) return false;
  }
  for (uint32_t k = 0; k < nc; k++) {
    const Block *zb = &f->blocks[nb0 + k], *mb = &f->blocks[C[2 * k + 1]];
    for (uint32_t s = 0; s < zb->nsuccs; s++) {
      uint32_t t = zb->succs[s].target;
      if (t >= nb0) t = C[2 * (t - nb0) + 1];
      bool has = false;
      for (uint32_t q = 0; q < mb->nsuccs && !has; q++) has = mb->succs[q].target == t;
      if (!has) return false;
    }
  }
  /* the edges: from an old block in reach, one to a copy, and what it left
     the copy's model or a block that only jumps to it, heading no loop */
  uint32_t start = UINT32_MAX;
  for (uint32_t k = 0; k < ne; k++) {
    uint32_t src = E[3 * k], old = E[3 * k + 1], z = E[3 * k + 2];
    if (src >= nb0 || old >= nb0 || z < nb0 || z >= nb || (mark[z] & 4)) return false;
    mark[z] |= 4;
    uint32_t m = C[2 * (z - nb0) + 1];
    const Block *ob = &f->blocks[old];
    if (!f->blocks[src].reachable || !ob->reachable) return false;
    if (old != m && (ob->nsuccs != 1 || ob->succs[0].target != m)) return false;
    if (OT_HEADS(old)) return false;
    if (ob->rpo < start) start = ob->rpo;
  }
#undef OT_HEADS
  for (uint32_t k = 0; k < nc; k++)
    if (!(mark[nb0 + k] & 4) == !f->blocks[nb0 + k].npreds) return false;

  /* (from here on a false is still safe: a whole ordering lists the
     predecessors anew) */
  for (uint32_t k = 0; k < ne; k++) {
    uint32_t src = E[3 * k], old = E[3 * k + 1], z = E[3 * k + 2];
    if (!pred_drop(&f->blocks[old], src)) return false;
    Block *zb = &f->blocks[z];
    GROW(f, zb->preds, zb->npreds, zb->cap_preds, uint32_t);
    zb->preds[zb->npreds++] = src;
  }

  /* the order: each copy right after its model, the copies of one in the
     order made */
  for (uint32_t k = 0; k < nc; k++) {
    uint32_t kk = f->blocks[C[2 * k + 1]].rpo, j = k;
    while (j && key[srt[j - 1]] > kk) { srt[j] = srt[j - 1]; j--; }
    srt[j] = k;
    key[k] = kk;
  }
  if (n + nc > f->cap_order) {
    uint32_t cap = n + nc + (n + nc) / 4 + 8;
    f->order = ir_grow(f, f->order, (size_t)f->cap_order * sizeof(uint32_t),
                       (size_t)cap * sizeof(uint32_t));
    f->cap_order = cap;
  }
  uint32_t j = n + nc, left = nc;
  for (uint32_t i = n; left;) {
    i--;
    uint32_t b = f->order[i];
    while (left && key[srt[left - 1]] == i) {
      uint32_t z = nb0 + srt[--left];
      f->order[--j] = z;
      f->blocks[z].rpo = j;
    }
    f->order[--j] = b;
    f->blocks[b].rpo = j;
  }
  n += nc;
  f->norder = n;

  /* reach and dominators, from the first block that lost an edge on
     (with nothing noted, none: nothing changed) */
  memset(stamp, 0, (size_t)nb * sizeof(uint32_t));
  uint32_t cur = 0, dead0 = UINT32_MAX;
  for (uint32_t i = start; i < n; i++) {
    uint32_t bi = f->order[i];
    Block *b = &f->blocks[bi];
    uint32_t newidom = REF_NONE;
    cur++;
    for (uint32_t p = 0; p < b->npreds; p++) {
      uint32_t pi = b->preds[p];
      if (f->blocks[pi].rpo >= i) continue;       /* an edge back */
      if (newidom == REF_NONE) { newidom = pi; stamp[pi] = cur; continue; }
      uint32_t x = pi, y = newidom;
      while (x != y) {
        while (f->blocks[x].rpo > f->blocks[y].rpo) {
          if (stamp[x] == cur) { x = y; break; }
          stamp[x] = cur;
          x = f->blocks[x].idom;
        }
        while (f->blocks[y].rpo > f->blocks[x].rpo) {
          stamp[y] = cur;
          y = f->blocks[y].idom;
        }
      }
      newidom = x;
      stamp[x] = cur;
    }
    if (newidom != REF_NONE) { b->idom = newidom; continue; }
    /* no way in from before it: out of reach, and its edges with it */
    mark[bi] |= 2;
    if (dead0 == UINT32_MAX) dead0 = i;
    for (uint32_t s = 0; s < b->nsuccs; s++) pred_drop(&f->blocks[b->succs[s].target], bi);
  }
  if (dead0 != UINT32_MAX) {
    uint32_t k = dead0;
    for (uint32_t i = dead0; i < n; i++) {
      uint32_t bi = f->order[i];
      Block *b = &f->blocks[bi];
      if (mark[bi] & 2) {
        b->reachable = false;
        b->rpo = 0xffffffffu;
        b->idom = REF_NONE;
        continue;
      }
      f->order[k] = bi;
      b->rpo = k++;
    }
    f->norder = k;
  }
  f->nthr_edges = f->nthr_copies = 0;
  f->ord_nblocks = nb;
  f->dom_stale = true;
  f->order_whole = false;
  f->order_sig_valid = false;
  return true;
}

/* ir_order_light for the repair after a threading (opt.c thread_repair),
   made from the last ordering where order_threaded can; WARMC_NO_ORDER_INC=1
   orders anew every time, and WARMC_VERIFY_GATES=1 does that too after each
   and checks that every block's facts are the same. */
void ir_order_threaded(IrFunc *f) {
  pthread_once(&g_dom_check_once, dom_check_init);
  if (!g_order_light || !g_order_inc || !order_threaded(f)) {
    g_stats.thread_orders_whole++;
    ir_order_light(f);
    return;
  }
  g_stats.thread_orders++;
  if (g_order_light == 2) {
    /* checked against a whole ordering, and then on from what this one
       left, as without the check: its order, its numbers, and what it
       noted for the next */
    uint32_t nb = f->nblocks, no = f->norder;
    uint32_t ne = f->nthr_edges, nc = f->nthr_copies, nb0 = f->ord_nblocks;
    uint64_t *facts = xmalloc((nb ? nb : 1) * sizeof(uint64_t));
    uint32_t *was = xmalloc(((size_t)no + 4 * (size_t)nb + 1) * sizeof(uint32_t));
    for (uint32_t i = 0; i < no; i++)
      if (f->blocks[f->order[i]].rpo != i)
        warmc_fatal("WARMC_VERIFY_GATES: block %u is the order's %u-th after threading "
                    "and numbered %u", f->order[i], i, f->blocks[f->order[i]].rpo);
    memcpy(was, f->order, no * sizeof(uint32_t));
    for (uint32_t i = 0; i < nb; i++) {
      const Block *b = &f->blocks[i];
      uint32_t *k = was + no + 4 * (size_t)i;
      k[0] = b->rpo; k[1] = b->loop_depth; k[2] = b->dom_in; k[3] = b->dom_out;
      facts[i] = order_facts(f, i);
      if (!b->reachable && b->npreds)
        warmc_fatal("WARMC_VERIFY_GATES: block %u is out of reach after threading and "
                    "has predecessors listed", i);
    }
    ir_order_light(f);
    if (!f->reducible || f->norder != no)
      warmc_fatal("WARMC_VERIFY_GATES: the ordering after threading has %u blocks, reducible, "
                  "and ir_order_light %u, %sreducible", no, f->norder, f->reducible ? "" : "not ");
    for (uint32_t i = 0; i < nb; i++)
      if (facts[i] != order_facts(f, i))
        warmc_fatal("WARMC_VERIFY_GATES: the ordering after threading and ir_order_light "
                    "differ on block %u (reachable %d idom %u preds %u)", i,
                    f->blocks[i].reachable, f->blocks[i].idom, f->blocks[i].npreds);
    memcpy(f->order, was, no * sizeof(uint32_t));
    for (uint32_t i = 0; i < nb; i++) {
      Block *b = &f->blocks[i];
      const uint32_t *k = was + no + 4 * (size_t)i;
      b->rpo = k[0]; b->loop_depth = k[1]; b->dom_in = k[2]; b->dom_out = k[3];
    }
    f->nthr_edges = ne; f->nthr_copies = nc; f->ord_nblocks = nb0;
    f->dom_stale = true;
    f->order_sig_valid = false;
    xfree(facts); xfree(was);
  }
}

/* What ir_order finds, worked out from what the last one found, where all
   that has changed since is a loop with none inside it, and that blocks were
   put ahead of it: the loop vectoriser's, those from nb0 on, once for each
   loop of a function -- where a whole ordering each time takes the square of
   their number.  pre did nothing but jump to the loop's header, loop[0], and
   jumps to the first of the new blocks now; those lead to each other, to the
   header, or to where the loop goes when it is done.  loop[] is the whole
   loop, which one edge goes round, from its latch, and which is left for one
   block alone, forward, from its latch and maybe from others; blocks it had
   besides, as the ways of an if that is a select now, are out of reach.

   A search enters the loop from pre alone and comes by its latch before it
   is done with any of its blocks, and so to the one block it is left for:
   the loop's blocks finish after all that is past them and lie together in
   the order, and so will the new ones with them.  Neither the blocks ahead
   of them nor those behind move among themselves, as nothing the search goes
   by has changed there.  The loops round pre are those round the new blocks,
   and what is past the loop is dominated through the block it is left for,
   the only one outside whose dominator can have been in the loop.  False,
   and nothing done but to the new blocks, where it is not such a loop;
   WARMC_VERIFY_GATES=1 makes a whole ordering after each and compares all of
   it. */
static bool order_spliced(IrFunc *f, uint32_t nb0, uint32_t pre, const uint32_t *loop, uint32_t nl) {
  uint32_t nb = f->nblocks, nn = nb - nb0, n = f->norder, hb = loop[0], nr = nl + nn;
  if (!f->order_whole || !f->reducible || f->dom_stale || f->ord_nblocks != nb0 || nb <= nb0 ||
      f->nthr_edges || f->cap_loop_head < nb0)
    return false;
  const Block *pb = &f->blocks[pre];
  if (pre >= nb0 || pb->term != T_JUMP || pb->nsuccs != 1 || pb->succs[0].target < nb0) return false;
  uint32_t at = f->blocks[hb].rpo, xb = UINT32_MAX, latch = UINT32_MAX;
  if (pb->rpo >= at || f->blocks[hb].loop_depth != pb->loop_depth + 1) return false;
  /* the blocks the loop had */
  uint32_t was = 0;
  while (at + was < n && f->loop_head[f->order[at + was]] == hb) was++;
  for (uint32_t i = 0; i < nl; i++) {
    const Block *b = &f->blocks[loop[i]];
    if (loop[i] >= nb0 || !b->reachable || b->rpo < at || b->rpo >= at + was) return false;
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      uint32_t t = b->succs[s].target;
      if (b->succs[s].eh || t >= nb0) return false;
      if (t == hb) {
        if (latch != UINT32_MAX) return false;
        latch = loop[i];
      } else if (f->blocks[t].rpo < at || f->blocks[t].rpo >= at + was) {
        if ((xb != UINT32_MAX && xb != t) || f->blocks[t].rpo < at) return false;
        xb = t;
      }
    }
  }
  if (xb == UINT32_MAX || latch == UINT32_MAX || f->blocks[xb].is_pad) return false;
  const Block *lb = &f->blocks[latch];
  if (lb->nsuccs != 2 || (lb->succs[0].target != xb && lb->succs[1].target != xb)) return false;
  for (uint32_t z = nb0; z < nb; z++)
    for (uint32_t s = 0; s < f->blocks[z].nsuccs; s++) {
      uint32_t t = f->blocks[z].succs[s].target;
      if (f->blocks[z].succs[s].eh || (t < nb0 && t != hb && t != xb)) return false;
    }

  if (f->cap_loop_head < nb) {
    f->cap_loop_head = nb + nb / 2 + 8;
    f->loop_head = xrealloc(f->loop_head, f->cap_loop_head * sizeof(uint32_t));
  }
  for (uint32_t z = nb0; z < nb; z++) {
    Block *b = &f->blocks[z];
    bool self = false;
    for (uint32_t s = 0; s < b->nsuccs; s++) self |= b->succs[s].target == z;
    b->loop_depth = pb->loop_depth + self;
    f->loop_head[z] = self ? z : f->loop_head[pre];
    b->diverges = f->blocks[hb].diverges;
  }

  /* the loop and the new blocks in the order the search takes them, all
     else as if it had been there already */
  uint32_t *w = ord_tmp(f);
  uint32_t *post = w;             w += nb;
  uint32_t *dstk = w;             w += 2 * ((size_t)nb + 8);
  uint8_t *seen = (uint8_t *)w;
  memset(seen, 1, nb0);
  memset(seen + nb0, 0, nn);
  for (uint32_t i = 0; i < was; i++) seen[f->order[at + i]] = 0;
  uint32_t np = 0;
  dfs_post(f, pb->succs[0].target, seen, post, &np, true, false, false, dstk, nb + 8);
  if (np != nr) return false;
  for (uint32_t i = 0; i < was; i++) {
    Block *b = &f->blocks[f->order[at + i]];
    if (seen[f->order[at + i]]) continue;
    b->reachable = false;
    b->rpo = b->idom = f->loop_head[f->order[at + i]] = UINT32_MAX;
    b->loop_depth = b->npreds = 0;
    b->diverges = b->term != T_RETURN;
  }

  if (n + nn > f->cap_order) {
    uint32_t cap = n + nn + (n + nn) / 4 + 8;
    f->order = ir_grow(f, f->order, (size_t)f->cap_order * sizeof(uint32_t), (size_t)cap * sizeof(uint32_t));
    f->cap_order = cap;
  }
  memmove(&f->order[at + nr], &f->order[at + was], (size_t)(n - at - was) * sizeof(uint32_t));
  for (uint32_t i = 0; i < nr; i++) f->order[at + i] = post[nr - 1 - i];
  n = f->norder = n - was + nr;
  for (uint32_t i = at; i < n; i++) f->blocks[f->order[i]].rpo = i;

  /* the predecessors, by number and then by edge, of the blocks that have
     others: the new ones have the highest numbers, and the loop's own go by
     theirs */
  for (uint32_t k = 0; k < 2; k++) {
    Block *b = &f->blocks[k ? xb : hb];
    uint32_t m = 0;
    for (uint32_t p = 0; p < b->npreds; p++)
      if (b->preds[p] < nb0 && b->preds[p] != pre) b->preds[m++] = b->preds[p];
    b->npreds = m;
  }
  uint32_t *own = dstk;
  for (uint32_t i = 0; i < nl; i++) {
    uint32_t k = i;
    for (; k && own[k - 1] > loop[i]; k--) own[k] = own[k - 1];
    own[k] = loop[i];
    if (loop[i] != hb) f->blocks[loop[i]].npreds = 0;
  }
  for (uint32_t z = nb0; z < nb; z++) { f->blocks[z].reachable = true; f->blocks[z].npreds = 0; }
#define OS_PRED(t_, p_) do {                                                   \
    Block *tb_ = &f->blocks[t_];                                               \
    GROW(f, tb_->preds, tb_->npreds, tb_->cap_preds, uint32_t);                \
    tb_->preds[tb_->npreds++] = (p_);                                          \
  } while (0)
  OS_PRED(pb->succs[0].target, pre);
  for (uint32_t i = 0; i < nl; i++)
    for (uint32_t s = 0; s < f->blocks[own[i]].nsuccs; s++) {
      uint32_t t = f->blocks[own[i]].succs[s].target;
      if (t != hb && t != xb) OS_PRED(t, own[i]);
    }
  for (uint32_t z = nb0; z < nb; z++)
    for (uint32_t s = 0; s < f->blocks[z].nsuccs; s++) OS_PRED(f->blocks[z].succs[s].target, z);
#undef OS_PRED

  for (uint32_t i = 0; i <= nr; i++) {
    uint32_t bi = i < nr ? f->order[at + i] : xb;
    Block *b = &f->blocks[bi];
    uint32_t d = REF_NONE;
    for (uint32_t p = 0; p < b->npreds; p++) {
      uint32_t x = b->preds[p];
      if (f->blocks[x].rpo >= b->rpo) continue;
      if (d == REF_NONE) { d = x; continue; }
      while (x != d) {
        while (f->blocks[x].rpo > f->blocks[d].rpo) x = f->blocks[x].idom;
        while (f->blocks[d].rpo > f->blocks[x].rpo) d = f->blocks[d].idom;
      }
    }
    b->idom = d;
  }
  dom_intervals(f, ord_tmp(f));
  f->ord_nblocks = nb;
  f->order_sig_valid = false;
  return true;
}

/* everything an ordering finds, for WARMC_VERIFY_GATES */
static uint64_t order_whole_facts(const IrFunc *f, uint32_t i) {
  const Block *b = &f->blocks[i];
  uint64_t h = order_facts(f, i);
  uint64_t v[] = { b->rpo, b->dom_in, b->dom_out, b->loop_depth, b->diverges,
                   b->reachable ? f->loop_head[i] : 0 };
  for (uint32_t k = 0; k < sizeof v / sizeof v[0]; k++) h = (h ^ v[k]) * 1099511628211ull;
  return h;
}

void ir_order_spliced(IrFunc *f, uint32_t nb0, uint32_t pre, const uint32_t *loop, uint32_t nl) {
  pthread_once(&g_dom_check_once, dom_check_init);
  if (!g_order_light || !order_spliced(f, nb0, pre, loop, nl)) { ir_order(f); return; }
  g_stats.spliced_orders++;
  if (g_order_light != 2) return;
  uint32_t nb = f->nblocks, no = f->norder;
  uint64_t *facts = xmalloc((nb ? nb : 1) * sizeof(uint64_t));
  for (uint32_t i = 0; i < nb; i++) facts[i] = order_whole_facts(f, i);
  ir_order(f);
  if (!f->reducible || f->norder != no)
    warmc_fatal("WARMC_VERIFY_GATES: the order spliced has %u blocks and ir_order's %u, %sreducible",
                no, f->norder, f->reducible ? "" : "not ");
  for (uint32_t i = 0; i < nb; i++)
    if (facts[i] != order_whole_facts(f, i))
      warmc_fatal("WARMC_VERIFY_GATES: the order spliced and ir_order differ on block %u of %s "
                  "(rpo %u idom %u depth %u)", i, f->m->funcs[f->func_index].sym,
                  f->blocks[i].rpo, f->blocks[i].idom, f->blocks[i].loop_depth);
  xfree(facts);
}

bool ir_order_changed(IrFunc *f) {
  pthread_once(&g_dom_check_once, dom_check_init);
  if (order_sig_same(f)) return false;

  bool reducible = order_once(f, false, OK_NONE, false);
  f->reducible = reducible;

  mark_diverging(f);
  order_once(f, true, reducible ? OK_ALL : OK_DOMS, false);

  f->order_sig_len = order_sig_len_of(f);
  order_sig_fill(f, f->order_sig);
  f->order_sig_valid = true;
  f->order_whole = true;
  return true;
}

/* Before code generation: number the instructions densely, in their old
   order, dropping those nothing holds -- by then twice as many have been
   made as are left, and every array instruction selection and the
   allocator keep per value (some fifty) is sized by the count.  Kept: every
   instruction a block lists, live or not (collect_refs reads unreachable
   blocks too), every param, and whatever those, a branch, a return or an
   edge reads.  The order is kept, so every comparison of values decides as
   it did; the few decisions that read the whole array rather than the code
   get what it held from made_insts, made_maxargs and the ghost flags.
   Substitutions are applied first, and the renumbering starts the map
   afresh: refusing to compact while any was recorded skipped all but six of
   stdgotests/webtext's 5243 functions, since one applied stays recorded. */
void ir_compact(IrFunc *f) {
  ir_apply_subst(f);
  uint32_t n = f->ninsts;
  uint8_t *keep = xcalloc(n ? n : 1, 1);
  Ref *stack = xmalloc((n ? n : 1) * sizeof(Ref));
  uint32_t sp = 0;
#define KEEP(r) do { Ref r_ = (r); if (r_ < n && !keep[r_]) { keep[r_] = 1; stack[sp++] = r_; } } while (0)
  for (uint32_t bi = 0; bi < f->nblocks; bi++) {
    Block *b = &f->blocks[bi];
    for (uint32_t p = 0; p < b->nparams; p++) KEEP(b->params[p]);
    for (uint32_t i = 0; i < b->ninsts; i++) KEEP(b->insts[i]);
    KEEP(b->term_arg);
    for (uint32_t i = 0; i < b->nret; i++) KEEP(b->ret_args[i]);
    for (uint32_t s = 0; s < b->nsuccs; s++)
      for (uint32_t j = 0; j < b->succs[s].nargs; j++) KEEP(b->succs[s].args[j]);
  }
  while (sp) {
    Ref v = stack[--sp];
    const Ref *a = &f->argpool[f->insts[v].args_off];
    for (uint32_t j = 0; j < f->insts[v].nargs; j++) KEEP(a[j]);
  }
#undef KEEP
  xfree(stack);

  uint32_t newn = 0, maxargs = 0, nargs = 0;
  bool gsp = false, gref = false;
  for (uint32_t v = 0; v < n; v++) {
    const Inst *in = &f->insts[v];
    if (in->nargs > maxargs) maxargs = in->nargs;
    if (keep[v]) { newn++; nargs += in->nargs; continue; }
    if (ir_op_is_gc_safepoint(in->op)) gsp = true;
    if (vt_is_ref((ValType)in->type)) gref = true;
  }
  if (newn == n) { xfree(keep); return; }

  Ref *map = xmalloc((n ? n : 1) * sizeof(Ref));
  Inst *ni = ir_alloc(f, (size_t)(newn ? newn : 1) * sizeof(Inst));
  Ref *na = ir_alloc(f, (size_t)(nargs ? nargs : 1) * sizeof(Ref));
  Ref *ns = ir_alloc(f, (size_t)(newn ? newn : 1) * sizeof(Ref));
  uint32_t k = 0;
  for (uint32_t v = 0; v < n; v++) map[v] = keep[v] ? k++ : REF_NONE;
  uint32_t off = 0;
  for (uint32_t v = 0; v < n; v++) {
    if (!keep[v]) continue;
    Inst in = f->insts[v];
    const Ref *a = &f->argpool[in.args_off];
    for (uint32_t j = 0; j < in.nargs; j++) na[off + j] = map[a[j]];
    in.args_off = off;
    off += in.nargs;
    ni[map[v]] = in;
    ns[map[v]] = map[v];
  }
#define MAP(r) ((r) < n ? map[(r)] : (r))
  for (uint32_t bi = 0; bi < f->nblocks; bi++) {
    Block *b = &f->blocks[bi];
    for (uint32_t p = 0; p < b->nparams; p++) b->params[p] = MAP(b->params[p]);
    for (uint32_t i = 0; i < b->ninsts; i++) b->insts[i] = MAP(b->insts[i]);
    b->term_arg = MAP(b->term_arg);
    for (uint32_t i = 0; i < b->nret; i++) b->ret_args[i] = MAP(b->ret_args[i]);
    for (uint32_t s = 0; s < b->nsuccs; s++)
      for (uint32_t j = 0; j < b->succs[s].nargs; j++)
        b->succs[s].args[j] = MAP(b->succs[s].args[j]);
  }
#undef MAP
  f->insts = ni;
  f->ninsts = f->cap_insts = newn;
  f->argpool = na;
  f->nargpool = f->cap_argpool = nargs;
  f->subst = ns;
  xfree(f->kb_epoch); xfree(f->kb_bits);
  f->kb_epoch = NULL; f->kb_bits = NULL; f->kb_cap = 0; f->kb_gen = 0;
  f->made_insts = n;
  f->made_maxargs = maxargs;
  f->ghost_safepoint = gsp;
  f->ghost_ref = gref;
  xfree(map);
  xfree(keep);
}

int ir_const_cost(uint64_t bits, bool wide) {
  return g_target->const_cost(bits, wide);
}

int ir_vconst_cost(uint64_t lo, uint64_t hi) {
  return g_target->vconst_cost(lo, hi);
}

uint32_t ir_vec_copies(void) {
  return g_target->vec_copies;
}

bool ir_wrap_alias(void) {
  return g_target->wrap_alias;
}

bool ir_has_bitrev(void) {
  return !g_target->is_x64;
}

/* whether an address is a base, a scaled index and an offset at once */
bool ir_addr_index_disp(void) {
  return g_target->is_x64;
}

bool ir_vec_shl_sat(void) {
  return g_target->vec_shl_sat;
}

bool ir_vec_mul_one(uint32_t lane) {
  return !VLANE_IS_FLOAT(lane) && ((g_target->vec_mul_lanes >> VLANE_SIZE(lane)) & 1);
}

bool ir_has_result(const Inst *in) {
  return in->type != 0;
}

static uint64_t branch_bound(IrFunc *f, Block *pb, uint32_t si, Ref v,
                             int depth) {
  if (pb->term != T_BRIF || si > 1 || pb->nsuccs < 2) return ~0ull;
  if (pb->succs[si].eh) return ~0ull;
  Ref c = pb->term_arg;
  Inst *ci = &f->insts[c];
  Ref *ca = ir_args(f, c);
  bool taken = (si == 0);
  if (ci->op == I_EQZ && ci->nargs == 1)
    return (ca[0] == v && taken) ? 0 : ~0ull;
  if (ci->nargs != 2) return ~0ull;
  if (f->insts[ca[0]].type != f->insts[ca[1]].type) return ~0ull;

  IrOp rel = (IrOp)ci->op;
  Ref other;
  if (ca[0] == v) other = ca[1];
  else if (ca[1] == v) {
    other = ca[0];
    switch (rel) {
      case I_LTU: rel = I_GTU; break;
      case I_GTU: rel = I_LTU; break;
      case I_LEU: rel = I_GEU; break;
      case I_GEU: rel = I_LEU; break;
      case I_EQ: case I_NE: break;
      default: return ~0ull;
    }
  } else return ~0ull;

  bool strict;
  switch (rel) {
    case I_LTU: if (!taken) return ~0ull; strict = true;  break;
    case I_LEU: if (!taken) return ~0ull; strict = false; break;
    case I_GTU: if (taken) return ~0ull;  strict = false; break;
    case I_GEU: if (taken) return ~0ull;  strict = true;  break;
    case I_EQ:  if (!taken) return ~0ull; strict = false; break;
    default: return ~0ull;
  }
  uint64_t om = ir_value_max(f, other, depth - 1);
  if (!strict) return om;
  return om == 0 ? 0 : om - 1;
}

/* The bound the branches above block pbi put on v, for blocks entered from
   one predecessor only: that predecessor's branch holds wherever the block
   runs, and so do the branches above it.  Jump threading leaves an edge from
   a block below the test that bounded its value -- the clamp
   `n > 1024 ? 1024 : n` and then `n == 0` -- and a parameter's bound must not
   end at the first block up. */
static uint64_t chain_bound(IrFunc *f, uint32_t pbi, Ref v, int depth) {
  uint64_t best = ~0ull;
  for (int up = 0; up < 3; up++) {
    Block *pb = &f->blocks[pbi];
    if (pb->npreds != 1) break;
    uint32_t qi = pb->preds[0];
    Block *qb = &f->blocks[qi];
    uint32_t sidx = 0, n = 0;
    for (uint32_t s = 0; s < qb->nsuccs; s++)
      if (qb->succs[s].target == pbi) { sidx = s; n++; }
    if (n != 1) break;
    uint64_t bb = branch_bound(f, qb, sidx, v, depth);
    if (bb < best) best = bb;
    pbi = qi;
  }
  return best;
}

bool ir_not_int_min(IrFunc *f, Ref v) {
  Inst *in = &f->insts[v];
  bool w64 = vt_is_64((ValType)in->type);
  uint64_t sign = w64 ? 1ull << 63 : 1ull << 31;
  uint64_t all = w64 ? ~0ull : 0xffffffffu;
  if (!(ir_known_bits(f, v, 4) & sign)) return true;
  Ref *a = ir_args(f, v);
  /* an or that sets a bit below the sign: rsbench/div64's x | 1 */
  if (in->op == I_OR && in->nargs == 2)
    for (int k = 0; k < 2; k++)
      if (f->insts[a[k]].op == I_CONST && (f->insts[a[k]].imm & all & ~sign)) return true;
  /* an i32 widened (to an i64): at least -2^31 */
  return in->op == I_EXTENDS;
}

bool ir_nonzero_with(IrFunc *f, Ref c, Ref d) {
  if (c == d) return true;
  const Inst *ci = &f->insts[c], *di = &f->insts[d];
  bool cext = ci->op == I_EXTENDU || ci->op == I_EXTENDS || ci->op == I_WRAP;
  bool dext = di->op == I_EXTENDU || di->op == I_EXTENDS;
  return (dext && ir_args(f, d)[0] == c) || (cext && ir_args(f, c)[0] == d);
}

uint64_t ir_value_max(IrFunc *f, Ref v, int depth) {
  Inst *in = &f->insts[v];
  int width = vt_is_64((ValType)in->type) ? 64 : 32;
  uint64_t all = (width == 64) ? ~0ull : 0xffffffffu;

  if (in->op == I_CONST) return in->imm & all;
  if (depth <= 0) return all;
  Ref *a = ir_args(f, v);
  switch (in->op) {
    case I_PARAM: {

      uint32_t bi = in->block;
      if (bi >= f->nblocks) return all;
      Block *b = &f->blocks[bi];
      uint32_t k = b->nparams;
      for (uint32_t i = 0; i < b->nparams; i++) if (b->params[i] == v) k = i;
      if (k == b->nparams || b->npreds == 0) return all;
      if (b->npreds > 4) return all;
      uint64_t r = 0;
      for (uint32_t pi = 0; pi < b->npreds; pi++) {
        /* (a table's block is listed once for each of its ways here) */
        if (pi && b->preds[pi] == b->preds[pi - 1]) continue;
        Block *pb = &f->blocks[b->preds[pi]];
        bool seen = false;
        for (uint32_t si = 0; si < pb->nsuccs; si++) {
          if (pb->succs[si].target != bi) continue;
          if (k >= pb->succs[si].nargs) return all;
          Ref inv = pb->succs[si].args[k];
          uint64_t m = ir_value_max(f, inv, depth - 1);
          uint64_t bb = branch_bound(f, pb, si, inv, depth - 1);
          if (bb < m) m = bb;
          bb = chain_bound(f, b->preds[pi], inv, depth - 1);
          if (bb < m) m = bb;
          if (m > r) r = m;
          seen = true;
        }
        if (!seen) return all;
        if (r >= all) return all;
      }
      return r & all;
    }
    case I_AND: {

      uint64_t lo = ir_value_max(f, a[0], depth - 1);
      uint64_t hi = ir_value_max(f, a[1], depth - 1);
      return (lo < hi ? lo : hi) & all;
    }
    case I_ADD: {

      uint64_t x = ir_value_max(f, a[0], depth - 1);
      uint64_t y = ir_value_max(f, a[1], depth - 1);
      if (x > all - y) return all;
      return x + y;
    }
    case I_MUL: {
      uint64_t x = ir_value_max(f, a[0], depth - 1);
      uint64_t y = ir_value_max(f, a[1], depth - 1);
      if (x && y > all / x) return all;
      return x * y;
    }
    case I_OR: case I_XOR: {

      uint64_t m = ir_value_max(f, a[0], depth - 1) | ir_value_max(f, a[1], depth - 1);
      m |= m >> 1; m |= m >> 2; m |= m >> 4;
      m |= m >> 8; m |= m >> 16; m |= m >> 32;
      return m & all;
    }
    case I_SHRU:
      if (f->insts[a[1]].op == I_CONST)
        return ir_value_max(f, a[0], depth - 1) >> (f->insts[a[1]].imm % (uint64_t)width);
      return all;
    case I_SHL:

      if (f->insts[a[1]].op == I_CONST) {
        uint64_t mx = ir_value_max(f, a[0], depth - 1);
        uint64_t k = f->insts[a[1]].imm % (uint64_t)width;
        if (k && (mx >> (uint64_t)(width - (int)k))) return all;
        return (mx << k) & all;
      }
      return all;
    case I_SELECT: {
      uint64_t x = ir_value_max(f, a[0], depth - 1);
      uint64_t y = ir_value_max(f, a[1], depth - 1);
      return (x > y ? x : y) & all;
    }
    /* (a field's and an element's size and sign are where a load's are) */
    case I_LOAD: case I_FIELD_GET: case I_ARRAY_GET: {
      uint32_t size = (uint32_t)MEMF_SIZE(in->imm2);
      if (in->imm2 & MEMF_SIGNED) return all;
      if (size >= 3) return all;
      return ((1ull << (8u << size)) - 1) & all;
    }
    case I_ARRAY_LEN: return ARRAY_MAX_LEN;

    case I_EXTENDU: return ir_value_max(f, a[0], depth - 1) & 0xffffffffu;

    case I_WRAP: {
      uint64_t x = ir_value_max(f, a[0], depth - 1);
      return x <= 0xffffffffu ? x : 0xffffffffu;
    }
    case I_CLZ: case I_CTZ: case I_POPCNT: return (uint64_t)width;
    case I_REMU:
      if (f->insts[a[1]].op == I_CONST && (f->insts[a[1]].imm & all))
        return (f->insts[a[1]].imm & all) - 1;
      return all;
    case I_DIVU:
      if (f->insts[a[1]].op == I_CONST && (f->insts[a[1]].imm & all))
        return ir_value_max(f, a[0], depth - 1) / (f->insts[a[1]].imm & all);
      return all;
    case I_EQ: case I_NE: case I_LTS: case I_LTU: case I_GTS: case I_GTU:
    case I_LES: case I_LEU: case I_GES: case I_GEU: case I_EQZ:
    case I_FEQ: case I_FNE: case I_FLT: case I_FGT: case I_FLE: case I_FGE:
    case I_REF_IS_NULL: case I_REF_TEST: case I_REF_SLOT:
      return 1;
    default: return all;
  }
}

static uint64_t bit_smear(uint64_t m) {
  m |= m >> 1; m |= m >> 2; m |= m >> 4;
  m |= m >> 8; m |= m >> 16; m |= m >> 32;
  return m;
}

static uint64_t kb_rec(IrFunc *f, Ref v, int depth);

static uint64_t kb_compute(IrFunc *f, Ref v, int depth) {
  Inst *in = &f->insts[v];
  int width = vt_is_64((ValType)in->type) ? 64 : 32;
  uint64_t all = (width == 64) ? ~0ull : 0xffffffffu;
  if (depth <= 0) return all;
  Ref *a = ir_args(f, v);
  switch (in->op) {
    case I_CONST: return in->imm & all;
    case I_PARAM: {

      uint32_t bi = in->block;
      if (bi >= f->nblocks) return all;
      Block *b = &f->blocks[bi];
      uint32_t k = b->nparams;
      for (uint32_t i = 0; i < b->nparams; i++) if (b->params[i] == v) k = i;
      if (k == b->nparams || b->npreds == 0) return all;
      uint64_t r = 0;
      for (uint32_t pi = 0; pi < b->npreds && r != all; pi++) {
        /* (a table's block is listed once for each of its ways here) */
        if (pi && b->preds[pi] == b->preds[pi - 1]) continue;
        Block *pb = &f->blocks[b->preds[pi]];
        bool seen = false;
        for (uint32_t si = 0; si < pb->nsuccs; si++) {
          if (pb->succs[si].target != bi) continue;
          if (k >= pb->succs[si].nargs) return all;
          r |= kb_rec(f, pb->succs[si].args[k], depth - 1);
          seen = true;
        }
        if (!seen) return all;
      }
      return r & all;
    }
    case I_AND:
      return kb_rec(f, a[0], depth - 1) &
             kb_rec(f, a[1], depth - 1) & all;
    case I_OR: case I_XOR: case I_SELECT:
      return (kb_rec(f, a[0], depth - 1) |
              kb_rec(f, a[1], depth - 1)) & all;
    case I_SHL:
      if (f->insts[a[1]].op != I_CONST) return all;
      return (kb_rec(f, a[0], depth - 1)
                << (f->insts[a[1]].imm % (uint64_t)width)) & all;
    case I_SHRU:
      if (f->insts[a[1]].op != I_CONST) return all;
      return (kb_rec(f, a[0], depth - 1) & all)
                >> (f->insts[a[1]].imm % (uint64_t)width);
    case I_LOAD: case I_FIELD_GET: case I_ARRAY_GET: {
      uint32_t size = (uint32_t)MEMF_SIZE(in->imm2);
      if ((in->imm2 & MEMF_SIGNED) || size >= 3) return all;
      return ((1ull << (8u << size)) - 1) & all;
    }
    case I_ARRAY_LEN: return ARRAY_MAX_LEN;
    case I_EXTENDU: case I_WRAP:
      return kb_rec(f, a[0], depth - 1) & all;
    case I_EQ: case I_NE: case I_LTS: case I_LTU: case I_GTS: case I_GTU:
    case I_LES: case I_LEU: case I_GES: case I_GEU: case I_EQZ:
    case I_FEQ: case I_FNE: case I_FLT: case I_FGT: case I_FLE: case I_FGE:
    case I_REF_IS_NULL: case I_REF_TEST: case I_REF_SLOT:
      return 1;

    case I_CLZ: case I_CTZ: case I_POPCNT:
      return bit_smear((uint64_t)width) & all;
    case I_REMU:
      if (f->insts[a[1]].op == I_CONST && (f->insts[a[1]].imm & all))
        return bit_smear((f->insts[a[1]].imm & all) - 1) & all;
      return all;
    case I_DIVU:
      if (f->insts[a[1]].op == I_CONST && (f->insts[a[1]].imm & all))
        return bit_smear(ir_value_max(f, a[0], depth - 1) /
                         (f->insts[a[1]].imm & all)) & all;
      return all;
    default: return all;
  }
}

#define KB_MAXD 4

static uint64_t kb_rec(IrFunc *f, Ref v, int depth) {
  if (depth < 0) depth = 0;
  if (depth > KB_MAXD || v >= f->ninsts || !f->kb_epoch)
    return kb_compute(f, v, depth);
  size_t idx = (size_t)v * (KB_MAXD + 1) + (size_t)depth;
  if (f->kb_epoch[idx] == f->kb_gen) return f->kb_bits[idx];
  uint64_t r = kb_compute(f, v, depth);
  f->kb_epoch[idx] = f->kb_gen;
  f->kb_bits[idx] = r;
  return r;
}

uint64_t ir_known_bits(IrFunc *f, Ref v, int depth) {
  size_t need = (size_t)f->ninsts * (KB_MAXD + 1);
  if (need > f->kb_cap) {
    size_t want = f->kb_cap ? f->kb_cap : (size_t)1024;
    while (want < need) want *= 2;
    xfree(f->kb_epoch);
    xfree(f->kb_bits);
    f->kb_epoch = xcalloc(want, sizeof(uint32_t));
    f->kb_bits = xmalloc(want * sizeof(uint64_t));
    f->kb_cap = want;
    f->kb_gen = 0;
  }

  if (++f->kb_gen == 0) {
    memset(f->kb_epoch, 0, f->kb_cap * sizeof(uint32_t));
    f->kb_gen = 1;
  }
  return kb_rec(f, v, depth);
}

/* a less or a greater, strict or not, signed or not */
static bool lex_rel(uint16_t op, bool *less, bool *strict, bool *sgn) {
  switch (op) {
    case I_LTU: *less = true;  *strict = true;  *sgn = false; return true;
    case I_LEU: *less = true;  *strict = false; *sgn = false; return true;
    case I_GTU: *less = false; *strict = true;  *sgn = false; return true;
    case I_GEU: *less = false; *strict = false; *sgn = false; return true;
    case I_LTS: *less = true;  *strict = true;  *sgn = true;  return true;
    case I_LES: *less = true;  *strict = false; *sgn = true;  return true;
    case I_GTS: *less = false; *strict = true;  *sgn = true;  return true;
    case I_GES: *less = false; *strict = false; *sgn = true;  return true;
    default: return false;
  }
}

bool ir_lex_pair(IrFunc *f, Ref eq, Ref cm, Ref cn, bool negn, IrLex *x) {
  const Inst *ei = &f->insts[eq], *mi = &f->insts[cm], *ni = &f->insts[cn];
  if (ei->nargs != 2 || mi->nargs != 2 || ni->nargs != 2) return false;
  const Ref *ea = ir_args(f, eq), *ma = ir_args(f, cm), *na = ir_args(f, cn);
  if (!(ma[0] == ea[0] && ma[1] == ea[1]) && !(ma[0] == ea[1] && ma[1] == ea[0])) return false;
  bool ml, ms, mg, nl, ns, ng;
  if (!lex_rel(mi->op, &ml, &ms, &mg) || !lex_rel(ni->op, &nl, &ns, &ng)) return false;
  /* not less is greater or equal */
  if (negn) { nl = !nl; ns = !ns; }
  uint32_t wm = vt_is_64((ValType)f->insts[ma[0]].type) ? 64 : 32;
  uint32_t wn = vt_is_64((ValType)f->insts[na[0]].type) ? 64 : 32;
  /* a signed compare of two values that are not negative is the unsigned
     one: the firsts' may be either, the seconds' has to be that */
  if (mg && !((ir_known_bits(f, ma[0], KB_MAXD) | ir_known_bits(f, ma[1], KB_MAXD)) >> (wm - 1)))
    mg = false;
  if (ng && ((ir_known_bits(f, na[0], KB_MAXD) | ir_known_bits(f, na[1], KB_MAXD)) >> (wn - 1)))
    return false;
  /* the lesser side first: a > b is b < a */
  x->m[0] = ma[ml ? 0 : 1]; x->m[1] = ma[ml ? 1 : 0];
  x->n[0] = na[nl ? 0 : 1]; x->n[1] = na[nl ? 1 : 0];
  x->strict = ns;
  x->sgn = mg;
  x->wm = wm;
  return true;
}

bool ir_lex_select(IrFunc *f, Ref v, Ref *eq, Ref *cm, Ref *cn) {
  const Inst *in = &f->insts[v];
  if (in->nargs != 3) return false;
  const Ref *a = ir_args(f, v);
  uint16_t cop = f->insts[a[2]].op;
  if (cop != I_EQ && cop != I_NE) return false;
  *eq = a[2];
  *cn = a[cop == I_EQ ? 0 : 1];
  *cm = a[cop == I_EQ ? 1 : 0];
  return true;
}

/* What ir_sign_ge's walk has asked: values, and the copies each needs.  A
   yes takes a yes of everything asked on the way to it, so the first no
   ends the walk, and what was asked before needs no second answer: where
   two ways meet, for the walk would double at each merge and each sum, and
   round a loop, whose value then has the copies as long as those it is
   made from, computed before it, had them.  No yes in the benchmarks'
   programs asks more than 31 values. */
#define SG_MAX 64
typedef struct { Ref x[SG_MAX]; uint32_t need[SG_MAX], n; } SgWalk;

static bool sign_ge(IrFunc *f, Ref x, uint32_t n, SgWalk *W) {
  const Inst *in = &f->insts[x];
  if (in->type != VT_I32 && in->type != VT_I64) return false;
  uint32_t w = in->type == VT_I64 ? 64 : 32;
  if (n <= 1) return true;
  if (n > w) return false;
  if (in->op == I_CONST) {
    uint64_t c = w == 64 ? in->imm : (uint64_t)(int64_t)(int32_t)(uint32_t)in->imm;
    if ((int64_t)c < 0) c = ~c;
    return (c >> (w - n)) == 0;
  }
  for (uint32_t i = 0; i < W->n; i++)
    if (W->x[i] == x && W->need[i] >= n) return true;
  if (W->n == SG_MAX) return false;
  W->x[W->n] = x;
  W->need[W->n++] = n;
  /* zeros from bit w - n up are a zero sign and its copies */
  if ((ir_known_bits(f, x, KB_MAXD) >> (w - n)) == 0) return true;
  const Ref *a = ir_args(f, x);
  uint32_t from = 0;
  switch (in->op) {
    case I_EXTENDS: if (n <= 33) return true; break;
    case I_EXT8S: from = 8; break;
    case I_EXT16S: from = 16; break;
    case I_EXT32S: from = 32; break;
    case I_LOAD: case I_FIELD_GET: case I_ARRAY_GET: {
      uint32_t bits = 8u << MEMF_SIZE(in->imm2);
      return (in->imm2 & MEMF_SIGNED) && n <= w - bits + 1;
    }
    default: break;
  }
  if (from && n <= w - from + 1) return true;
#define SG(v, need) sign_ge(f, (v), (need), W)
  switch (in->op) {
    /* the i32's own copies beyond the 33 */
    case I_EXTENDS: return in->nargs == 1 && SG(a[0], n - 32);
    case I_WRAP: return in->nargs == 1 && SG(a[0], n + 32);
    case I_SHRS: {
      if (in->nargs != 2 || f->insts[a[1]].op != I_CONST) return false;
      uint32_t k = (uint32_t)(f->insts[a[1]].imm % w);
      return n <= k || SG(a[0], n - k);
    }
    case I_SHL: {
      if (in->nargs != 2 || f->insts[a[1]].op != I_CONST) return false;
      return SG(a[0], n + (uint32_t)(f->insts[a[1]].imm % w));
    }
    case I_AND: case I_OR: case I_XOR:
      return in->nargs == 2 && SG(a[0], n) && SG(a[1], n);
    case I_SELECT:
      return in->nargs == 3 && SG(a[0], n) && SG(a[1], n);
    /* a sum of two is one bit wider than the wider of them */
    case I_ADD: case I_SUB:
      return in->nargs == 2 && SG(a[0], n + 1) && SG(a[1], n + 1);
    /* a product's bits are its operands' together: of values with s and t
       copies it has s + t - w - 1 */
    case I_MUL: {
      if (in->nargs != 2) return false;
      uint32_t each = (n + w + 2) / 2;
      return SG(a[0], each) && SG(a[1], each);
    }
    case I_PARAM: {
      const Block *b = &f->blocks[in->block];
      uint32_t q = 0;
      while (q < b->nparams && b->params[q] != x) q++;
      if (q == b->nparams || !b->npreds) return false;
      for (uint32_t pk = 0; pk < b->npreds; pk++) {
        /* (a table's block is listed once for each of its ways here) */
        if (pk && b->preds[pk] == b->preds[pk - 1]) continue;
        const Block *pb = &f->blocks[b->preds[pk]];
        for (uint32_t si = 0; si < pb->nsuccs; si++) {
          const Edge *e = &pb->succs[si];
          if (e->target != in->block) continue;
          if (e->nargs != b->nparams || !SG(e->args[q], n)) return false;
        }
      }
      return true;
    }
    default:
      return false;
  }
#undef SG
}

bool ir_sign_ge(IrFunc *f, Ref x, uint32_t n) {
  SgWalk W;
  W.n = 0;
  return sign_ge(f, x, n, &W);
}

bool ir_imm_ok(IrFunc *f, Ref user, uint32_t idx, uint64_t cval, ValType ct) {
  return g_target->imm_ok(f, user, idx, cval, ct);
}

bool ir_mem_disp_ok(uint64_t off, uint32_t size_log2) {
  return g_target->mem_disp_ok(off, size_log2);
}

const Target *g_target = &warmc_target_a64;

bool ir_has_no_effect(const Inst *in) {
  switch (in->op) {
    case I_PARAM: case I_CONST: case I_COPY:
    case I_ADD: case I_SUB: case I_MUL: case I_MULHU: case I_MULHS:
    case I_AND: case I_OR: case I_XOR:
    case I_SHL: case I_SHRS: case I_SHRU: case I_ROTL: case I_ROTR:
    case I_CLZ: case I_CTZ: case I_POPCNT: case I_BSWAP: case I_BITREV:
    case I_EQ: case I_NE: case I_LTS: case I_LTU: case I_GTS: case I_GTU:
    case I_LES: case I_LEU: case I_GES: case I_GEU: case I_EQZ:
    case I_FADD: case I_FSUB: case I_FMUL: case I_FDIV:
    case I_FMIN: case I_FMAX: case I_FCOPYSIGN:
    case I_FABS: case I_FNEG: case I_FSQRT:
    case I_FCEIL: case I_FFLOOR: case I_FTRUNC: case I_FNEAREST: case I_FMA:
    case I_FEQ: case I_FNE: case I_FLT: case I_FGT: case I_FLE: case I_FGE:
    case I_WRAP: case I_EXTENDS: case I_EXTENDU:
    case I_TRUNC_SATS: case I_TRUNC_SATU:
    case I_CONVERTS: case I_CONVERTU: case I_DEMOTE: case I_PROMOTE:
    case I_REINTERPRET:
    case I_EXT8S: case I_EXT16S: case I_EXT32S:
    case I_GLOBAL_GET:
    case I_SELECT:
    case I_REF_NULL: case I_REF_IS_NULL: case I_REF_FUNC:
    case I_MEM_ADDR: case I_MEM_PTR: case I_MEM_BASE:

    case I_VADD: case I_VSUB: case I_VMUL:
    case I_VAND: case I_VOR: case I_VXOR:
    case I_VSMAX: case I_VSMIN: case I_VUMAX: case I_VUMIN:
    case I_VUZP1: case I_VUZP2: case I_VZIP1: case I_VZIP2:
    case I_VCMP: case I_VSEL:
    case I_VSHL: case I_VSHRU: case I_VSHRS:
    case I_VFADD: case I_VFSUB: case I_VFMUL: case I_VFDIV:
    case I_VFMIN: case I_VFMAX:
    case I_VFNEG: case I_VFABS: case I_VFSQRT:
    case I_VSPLAT: case I_VREDUCE:
    case I_VNOT: case I_VANDNOT:
    case I_VNEG: case I_VABS: case I_VPOPCNT: case I_VREV:
    case I_VADDSATS: case I_VADDSATU: case I_VSUBSATS: case I_VSUBSATU:
    case I_VSHLSATU:
    case I_VAVGRU: case I_VQ15MULR: case I_VDOT:
    case I_VEXTADD: case I_VEXTMUL: case I_VEXTEND: case I_VNARROW:
    case I_VEXTMLA: case I_VADDHN:
    case I_VSHLV: case I_VSHRUV: case I_VSHRSV:
    case I_VANYTRUE: case I_VALLTRUE: case I_VBITMASK:
    case I_VEXTRACTS: case I_VEXTRACTU: case I_VREPLACE:
    case I_VSHUFFLE: case I_VSWIZZLE:
    case I_VFPMIN: case I_VFPMAX:
    case I_VFCEIL: case I_VFFLOOR: case I_VFTRUNC: case I_VFNEAREST:
    case I_VTRUNCSAT: case I_VCONVERT: case I_VDEMOTE: case I_VPROMOTE:
    case I_VFMADD: case I_VDOTI7: case I_VDOTI7ADD:

    case I_EXN_OBJ: case I_EXN_PAYLOAD:

    case I_REF_I31:

    case I_REF_TEST: case I_REF_CONVERT: case I_ANY_OF_EXTERN:
    case I_EXTERN_OF_ANY:
    case I_NOP:
      return true;

    /* a vector loop's, unless a guard page is all that stops it */
    case I_VLOAD: case I_VLDN:
      return !(in->flags & IRF_TRAPS);

    /* one that traps on null in place of an access after it does not */
    case I_REF_SLOT:
      return !(RTEST_KIND(in->imm) & RTK_NULLTRAP);

    case I_STRUCT_NEW: case I_ARRAY_NEW: case I_ARRAY_NEW_SEG:
      return false;

    /* none, but that two are not always one (pass_escape drops an unused
       one) */
    case I_BOX:
      return false;

    case I_ARRAY_OP:
      return false;

    case I_FIELD_GET: case I_FIELD_SET:
    case I_ARRAY_GET: case I_ARRAY_SET:
      return false;

    case I_ARRAY_LEN:
      return false;

    case I_I31_GET:
      return false;

    case I_DIVS: case I_DIVU: case I_REMS: case I_REMU:
    case I_TRUNCS: case I_TRUNCU:
      return false;

    case I_LOAD:
      return (in->imm2 & MEMF_NOCHECK) != 0;

    case I_TABLE_GET:
      return false;

    case I_MEM_SIZE: case I_TABLE_SIZE:
      return false;

    case I_MEM_LIMIT:
      return false;

    default:
      return false;
  }
}

/* What reads state its operands do not carry: memory, a mutable global,
   the exception being caught.  It has no effect, but two of it are not one
   value, nor is one of it the same before a write as after. */
static bool ir_reads_state(const Inst *in) {
  switch (in->op) {
    case I_GLOBAL_GET: case I_VLOAD: case I_VLDN: case I_EXN_OBJ:
      return true;
    case I_LOAD:
      return (in->imm2 & MEMF_NOCHECK) != 0;
    default:
      return false;
  }
}

bool ir_is_pure(const Inst *in) {
  return ir_has_no_effect(in) && !ir_reads_state(in);
}

const char *ir_op_name(uint16_t op) {

#define N(op, str) [op] = str
  static const char *names[I_OP_COUNT] = {
    N(I_PARAM, "param"), N(I_CONST, "const"),
    N(I_ADD, "add"), N(I_SUB, "sub"), N(I_MUL, "mul"), N(I_MULHU, "mulhu"), N(I_MULHS, "mulhs"),
    N(I_DIVS, "divs"), N(I_DIVU, "divu"), N(I_REMS, "rems"), N(I_REMU, "remu"),
    N(I_AND, "and"), N(I_OR, "or"), N(I_XOR, "xor"),
    N(I_SHL, "shl"), N(I_SHRS, "shrs"), N(I_SHRU, "shru"),
    N(I_ROTL, "rotl"), N(I_ROTR, "rotr"),
    N(I_CLZ, "clz"), N(I_CTZ, "ctz"), N(I_POPCNT, "popcnt"), N(I_BSWAP, "bswap"), N(I_BITREV, "bitrev"),
    N(I_EQ, "eq"), N(I_NE, "ne"), N(I_LTS, "lts"), N(I_LTU, "ltu"),
    N(I_GTS, "gts"), N(I_GTU, "gtu"), N(I_LES, "les"), N(I_LEU, "leu"),
    N(I_GES, "ges"), N(I_GEU, "geu"), N(I_EQZ, "eqz"),
    N(I_FADD, "fadd"), N(I_FSUB, "fsub"), N(I_FMUL, "fmul"), N(I_FDIV, "fdiv"),
    N(I_FMIN, "fmin"), N(I_FMAX, "fmax"), N(I_FCOPYSIGN, "fcopysign"),
    N(I_FABS, "fabs"), N(I_FNEG, "fneg"), N(I_FSQRT, "fsqrt"),
    N(I_FCEIL, "fceil"), N(I_FFLOOR, "ffloor"), N(I_FTRUNC, "ftrunc"),
    N(I_FNEAREST, "fnearest"), N(I_FMA, "fma"),
    N(I_FEQ, "feq"), N(I_FNE, "fne"), N(I_FLT, "flt"), N(I_FGT, "fgt"),
    N(I_FLE, "fle"), N(I_FGE, "fge"),
    N(I_WRAP, "wrap"), N(I_EXTENDS, "extends"), N(I_EXTENDU, "extendu"),
    N(I_TRUNCS, "truncs"), N(I_TRUNCU, "truncu"),
    N(I_TRUNC_SATS, "trunc_sats"), N(I_TRUNC_SATU, "trunc_satu"),
    N(I_CONVERTS, "converts"), N(I_CONVERTU, "convertu"),
    N(I_DEMOTE, "demote"), N(I_PROMOTE, "promote"),
    N(I_REINTERPRET, "reinterpret"),
    N(I_EXT8S, "ext8s"), N(I_EXT16S, "ext16s"), N(I_EXT32S, "ext32s"),
    N(I_LOAD, "load"), N(I_STORE, "store"),
    N(I_MEM_SIZE, "mem.size"), N(I_MEM_GROW, "mem.grow"),
    N(I_MEM_COPY, "mem.copy"), N(I_MEM_FILL, "mem.fill"),
    N(I_MEM_INIT, "mem.init"), N(I_DATA_DROP, "data.drop"),
    N(I_GLOBAL_GET, "global.get"), N(I_GLOBAL_SET, "global.set"),
    N(I_SELECT, "select"), N(I_CALL, "call"),
    N(I_CALL_INDIRECT, "call_indirect"), N(I_CALL_REF, "call_ref"),
    N(I_RETURN_CALL, "return_call"),
    N(I_RETURN_CALL_INDIRECT, "return_call_indirect"),
    N(I_RETURN_CALL_REF, "return_call_ref"), N(I_RESULT, "result"),
    N(I_TRAP, "trap"), N(I_TRAP_IF, "trap_if"),
    N(I_TABLE_GET, "table.get"), N(I_TABLE_SET, "table.set"),
    N(I_TABLE_SIZE, "table.size"), N(I_TABLE_GROW, "table.grow"),
    N(I_TABLE_FILL, "table.fill"), N(I_TABLE_COPY, "table.copy"),
    N(I_TABLE_INIT, "table.init"), N(I_ELEM_DROP, "elem.drop"),
    N(I_REF_NULL, "ref.null"), N(I_REF_IS_NULL, "ref.is_null"),
    N(I_REF_FUNC, "ref.func"),
    N(I_MEM_ADDR, "mem_addr"), N(I_BOUNDS_CHECK, "bounds_check"),
    N(I_MEM_PTR, "mem_ptr"), N(I_MEM_BASE, "mem_base"),
    N(I_VLOAD, "vload"), N(I_VSTORE, "vstore"), N(I_VLDN, "vldn"),
    N(I_VADD, "vadd"), N(I_VSUB, "vsub"), N(I_VMUL, "vmul"),
    N(I_VAND, "vand"), N(I_VOR, "vor"), N(I_VXOR, "vxor"),
    N(I_VSMAX, "vsmax"), N(I_VSMIN, "vsmin"),
    N(I_VUMAX, "vumax"), N(I_VUMIN, "vumin"),
    N(I_VUZP1, "vuzp1"), N(I_VUZP2, "vuzp2"),
    N(I_VZIP1, "vzip1"), N(I_VZIP2, "vzip2"),
    N(I_VCMP, "vcmp"), N(I_VSEL, "vsel"),
    N(I_VSHL, "vshl"), N(I_VSHRU, "vshru"), N(I_VSHRS, "vshrs"),
    N(I_VFADD, "vfadd"), N(I_VFSUB, "vfsub"), N(I_VFMUL, "vfmul"),
    N(I_VFDIV, "vfdiv"), N(I_VFMIN, "vfmin"), N(I_VFMAX, "vfmax"),
    N(I_VFNEG, "vfneg"), N(I_VFABS, "vfabs"), N(I_VFSQRT, "vfsqrt"),
    N(I_VSPLAT, "vsplat"), N(I_VREDUCE, "vreduce"),
    N(I_VNOT, "vnot"), N(I_VANDNOT, "vandnot"),
    N(I_VNEG, "vneg"), N(I_VABS, "vabs"), N(I_VPOPCNT, "vpopcnt"),
    N(I_VREV, "vrev"),
    N(I_VADDSATS, "vaddsats"), N(I_VADDSATU, "vaddsatu"),
    N(I_VSUBSATS, "vsubsats"), N(I_VSUBSATU, "vsubsatu"), N(I_VSHLSATU, "vshlsatu"),
    N(I_VAVGRU, "vavgru"), N(I_VQ15MULR, "vq15mulr"), N(I_VDOT, "vdot"),
    N(I_VEXTADD, "vextadd"), N(I_VEXTMUL, "vextmul"),
    N(I_VEXTEND, "vextend"), N(I_VNARROW, "vnarrow"),
    N(I_VEXTMLA, "vextmla"), N(I_VADDHN, "vaddhn"),
    N(I_VSHLV, "vshlv"), N(I_VSHRUV, "vshruv"), N(I_VSHRSV, "vshrsv"),
    N(I_VANYTRUE, "vanytrue"), N(I_VALLTRUE, "valltrue"),
    N(I_VBITMASK, "vbitmask"),
    N(I_VEXTRACTS, "vextracts"), N(I_VEXTRACTU, "vextractu"),
    N(I_VREPLACE, "vreplace"),
    N(I_VSHUFFLE, "vshuffle"), N(I_VSWIZZLE, "vswizzle"),
    N(I_VFPMIN, "vfpmin"), N(I_VFPMAX, "vfpmax"),
    N(I_VFCEIL, "vfceil"), N(I_VFFLOOR, "vffloor"),
    N(I_VFTRUNC, "vftrunc"), N(I_VFNEAREST, "vfnearest"),
    N(I_VFMADD, "vfmadd"),
    N(I_VDOTI7, "vdoti7"), N(I_VDOTI7ADD, "vdoti7add"),
    N(I_VTRUNCSAT, "vtruncsat"), N(I_VCONVERT, "vconvert"),
    N(I_VDEMOTE, "vdemote"), N(I_VPROMOTE, "vpromote"),
    N(I_THROW, "throw"), N(I_THROW_REF, "throw_ref"), N(I_CONT_OP, "cont.op"), N(I_CONT_GET, "cont.get"),
    N(I_EXN_OBJ, "exn.obj"), N(I_EXN_PAYLOAD, "exn.payload"),
    N(I_MEM_LIMIT, "mem.limit"),
    N(I_STRUCT_NEW, "struct.new"), N(I_FIELD_GET, "field.get"),
    N(I_FIELD_SET, "field.set"),
    N(I_ARRAY_NEW, "array.new"), N(I_ARRAY_NEW_SEG, "array.new_seg"),
    N(I_ARRAY_OP, "array.op"),
    N(I_ARRAY_GET, "array.get"), N(I_ARRAY_SET, "array.set"),
    N(I_ARRAY_LEN, "array.len"), N(I_ARRAY_DATA, "array.data"), N(I_ELEM_PTR, "elem_ptr"),
    N(I_GC_LAB_OPEN, "gc.lab_open"), N(I_GC_LAB_FLUSH, "gc.lab_flush"),
    N(I_GC_BADMASK, "gc.badmask"),
    N(I_REF_TEST, "ref.test"), N(I_REF_SLOT, "ref.test.slot"), N(I_REF_CONVERT, "ref.convert"), N(I_REF_I31, "ref.i31"), N(I_I31_GET, "i31.get"),
    N(I_ANY_OF_EXTERN, "any.convert_extern"), N(I_EXTERN_OF_ANY, "extern.convert_any"),
    N(I_COPY, "copy"), N(I_BOX, "box"),
    N(I_NOP, "nop"),
  };
#undef N
  return op < I_OP_COUNT && names[op] ? names[op] : "?";
}

void ir_print(IrFunc *f, const char *stage) {
  const Func *fn = &f->m->funcs[f->func_index];
  fprintf(stderr, "; ---- %s: wasm_func_%u (%s) ----\n", stage, f->func_index,
          fn->name ? fn->name : fn->sym);
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    uint32_t bi = f->order[oi];
    Block *b = &f->blocks[bi];
    fprintf(stderr, "b%u", bi);
    if (b->nparams) {
      fprintf(stderr, "(");
      for (uint32_t i = 0; i < b->nparams; i++)
        fprintf(stderr, "%sv%u:%s", i ? ", " : "", b->params[i],
                vt_name((ValType)f->insts[b->params[i]].type));
      fprintf(stderr, ")");
    }
    fprintf(stderr, ":  ; depth=%u%s preds=", b->loop_depth, b->cold ? " cold" : "");
    for (uint32_t i = 0; i < b->npreds; i++) fprintf(stderr, "%sb%u", i ? "," : "", b->preds[i]);
    if (b->is_pad) fprintf(stderr, " pad(kind=%u tag=%u)", b->pad_kind, b->pad_tag);
    for (uint32_t i = 0; i < b->nsuccs; i++)
      if (b->succs[i].eh) fprintf(stderr, " unwind->b%u", b->succs[i].target);
    fprintf(stderr, "\n");
    for (uint32_t i = 0; i < b->ninsts; i++) {
      Ref r = b->insts[i];
      Inst *in = &f->insts[r];
      if (in->op == I_NOP) continue;
      fprintf(stderr, "    ");
      if (ir_has_result(in)) fprintf(stderr, "v%u:%s = ", r, vt_name((ValType)in->type));
      fprintf(stderr, "%s", ir_op_name(in->op));
      Ref *a = ir_args(f, r);
      for (uint32_t j = 0; j < in->nargs; j++) fprintf(stderr, " v%u", a[j]);
      if (in->op == I_CONST) fprintf(stderr, " #%llu (0x%llx)",
                                     (unsigned long long)in->imm, (unsigned long long)in->imm);
      else if (in->imm || in->imm2) fprintf(stderr, " [imm=%llu imm2=%llu]",
                                            (unsigned long long)in->imm,
                                            (unsigned long long)in->imm2);
      fprintf(stderr, "\n");
    }
    switch (b->term) {
      case T_JUMP: fprintf(stderr, "    jump"); break;
      case T_BRIF: fprintf(stderr, "    brif v%u ->", b->term_arg); break;
      case T_BRTABLE: fprintf(stderr, "    br_table v%u ->", b->term_arg); break;
      default: break;
    }
    if (b->term == T_JUMP || b->term == T_BRIF || b->term == T_BRTABLE) {
      for (uint32_t s = 0; s < b->nsuccs; s++) {
        const Edge *e = &b->succs[s];
        if (e->eh) continue;
        fprintf(stderr, "%s b%u", s ? "," : "", e->target);
        for (uint32_t j = 0; j < e->nargs; j++)
          fprintf(stderr, "%sv%u%s", j ? " " : "(", e->args[j], j + 1 == e->nargs ? ")" : "");
      }
      fprintf(stderr, "\n");
    }
    switch (b->term) {
      case T_JUMP: case T_BRIF: case T_BRTABLE: break;
      case T_RETURN: fprintf(stderr, "    return");
                     for (uint32_t i = 0; i < b->nret; i++) fprintf(stderr, " v%u", b->ret_args[i]);
                     fprintf(stderr, "\n"); break;
      case T_TRAP: fprintf(stderr, "    trap #%llu\n", (unsigned long long)b->term_imm); break;
      default: fprintf(stderr, "    <no terminator>\n"); break;
    }
  }
}

static uint32_t ir_vec_arity(uint16_t op) {
  switch (op) {
    case I_VLOAD: case I_VLDN: case I_VSPLAT: case I_VREDUCE:
    case I_VSHL: case I_VSHRU: case I_VSHRS:
    case I_VFNEG: case I_VFABS: case I_VFSQRT:
    case I_VNOT: case I_VNEG: case I_VABS: case I_VPOPCNT: case I_VREV:
    case I_VEXTADD: case I_VEXTEND:
    case I_VANYTRUE: case I_VALLTRUE:
    case I_VEXTRACTS: case I_VEXTRACTU:
    case I_VFCEIL: case I_VFFLOOR: case I_VFTRUNC: case I_VFNEAREST:
    case I_VTRUNCSAT: case I_VCONVERT: case I_VDEMOTE: case I_VPROMOTE:
      return 1;
    case I_VSTORE:
    case I_VADD: case I_VSUB: case I_VMUL:
    case I_VAND: case I_VOR: case I_VXOR:
    case I_VSMAX: case I_VSMIN: case I_VUMAX: case I_VUMIN:
    case I_VUZP1: case I_VUZP2: case I_VZIP1: case I_VZIP2:
    case I_VCMP:
    case I_VFADD: case I_VFSUB: case I_VFMUL: case I_VFDIV:
    case I_VFMIN: case I_VFMAX:
    case I_VANDNOT:
    case I_VADDSATS: case I_VADDSATU: case I_VSUBSATS: case I_VSUBSATU:
    case I_VSHLSATU:
    case I_VAVGRU: case I_VQ15MULR: case I_VDOT:
    case I_VEXTMUL: case I_VNARROW:
    case I_VSHLV: case I_VSHRUV: case I_VSHRSV:
    case I_VREPLACE: case I_VSWIZZLE:
    case I_VFPMIN: case I_VFPMAX:

    case I_VBITMASK:
    case I_VDOTI7:
      return 2;
    case I_VSEL:
    case I_VFMADD: case I_VDOTI7ADD: case I_VEXTMLA:
      return 3;
    case I_VADDHN:
      return 4;
    default:
      return 0xffffffffu;
  }
}

/* Every use is dominated by its definition: an argument by an earlier
   instruction or a param of its own block, or by a block dominating it; an
   edge's arguments and a terminator's operands likewise at the end of the
   block they leave.  Off unless WARMC_VERIFY_SSA is set -- it is what finds
   the pass that moved a definition away from a use it left behind. */
static void ir_verify_ssa(IrFunc *f, const char *stage) {
  int32_t *pos = xmalloc((f->ninsts ? f->ninsts : 1) * sizeof(int32_t));
  for (uint32_t v = 0; v < f->ninsts; v++) pos[v] = -1;
  for (uint32_t bi = 0; bi < f->nblocks; bi++) {
    Block *b = &f->blocks[bi];
    if (!b->reachable) continue;
    for (uint32_t i = 0; i < b->nparams + b->ninsts; i++) {
      Ref v = i < b->nparams ? b->params[i] : b->insts[i - b->nparams];
      if (pos[v] >= 0 || f->insts[v].block != bi)
        warmc_fatal("ir_verify(%s): b%u of %s holds v%u, %s, which %s b%u", stage, bi,
                    f->m->funcs[f->func_index].sym, v, ir_op_name(f->insts[v].op),
                    pos[v] >= 0 ? "it or another holds already, and which says" : "says it is in",
                    f->insts[v].block);
      pos[v] = i < b->nparams ? 0 : (int32_t)(i - b->nparams) + 1;
    }
  }
#define SSA_SEE(use_, bi_, at_, what_) do {                                     \
    Ref d_ = ir_resolve(f, (use_));                                           \
    uint32_t db_ = f->insts[d_].block;                                        \
    bool ok_ = pos[d_] >= 0 &&                                                \
               (db_ == (bi_) ? pos[d_] < (at_)                                \
                             : ir_dominates_checked(f, db_, (bi_)));          \
    if (!ok_)                                                                 \
      warmc_fatal("ir_verify(%s): %s in b%u of %s uses v%u, which b%u does "  \
                  "not have by then", stage, (what_), (bi_),                  \
                  f->m->funcs[f->func_index].sym, d_, (bi_));                 \
  } while (0)
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    uint32_t bi = f->order[oi];
    Block *b = &f->blocks[bi];
    for (uint32_t i = 0; i < b->ninsts; i++) {
      Inst *in = &f->insts[b->insts[i]];
      Ref *a = ir_args(f, b->insts[i]);
      for (uint32_t j = 0; j < in->nargs; j++)
        SSA_SEE(a[j], bi, (int32_t)i + 1, ir_op_name(in->op));
    }
    int32_t end = (int32_t)b->ninsts + 1;
    if (b->term == T_BRIF || b->term == T_BRTABLE) SSA_SEE(b->term_arg, bi, end, "a branch");
    for (uint32_t i = 0; i < b->nret; i++) SSA_SEE(b->ret_args[i], bi, end, "a return");
    for (uint32_t s = 0; s < b->nsuccs; s++)
      for (uint32_t j = 0; j < b->succs[s].nargs; j++)
        SSA_SEE(b->succs[s].args[j], bi, end, "an edge");
  }
#undef SSA_SEE
  xfree(pos);
}

/* a mem_base, or a copy or a block's param the spiller made to hold one,
   which the back ends take for the mem_base itself (ra2_of) */
static bool ir_is_mem_base(const IrFunc *f, Ref x) {
  if (f->ra2_of && x < f->ra2_nof && f->ra2_of[x] != REF_NONE) x = f->ra2_of[x];
  return f->insts[x].op == I_MEM_BASE;
}

/* Whether no way from where x was made to position at of block bi, where it
   is read, passes a safepoint; seen is by block, stamp a number new to it */
static bool ir_no_safepoint_since(const IrFunc *f, Ref x, uint32_t bi, uint32_t at,
                                  uint32_t *seen, uint32_t stamp, uint32_t *work) {
  uint32_t nwork = 0;
  for (;;) {
    const Block *b = &f->blocks[bi];
    for (; at > 0 && b->insts[at - 1] != x; at--)
      if (ir_op_is_gc_safepoint(f->insts[b->insts[at - 1]].op)) return false;
    if (at == 0 && !(f->insts[x].op == I_PARAM && f->insts[x].block == bi))
      for (uint32_t p = 0; p < b->npreds; p++)
        if (seen[b->preds[p]] != stamp) {
          seen[b->preds[p]] = stamp;
          work[nwork++] = b->preds[p];
        }
    if (!nwork) return true;
    bi = work[--nwork];
    at = f->blocks[bi].ninsts;
  }
}

/* Where an access reads or writes.  A native address is made by mem_ptr, or
   of mem_base, or of another native one; every other address is an index,
   counted from its memory's base.  The back ends tell which of the two a
   load or a store has by the instructions that make it, a mem_ptr or a
   mem_addr of a mem_base, and add the base to any other.  So a merge, a copy
   or a sum of native addresses serves a vector access, which takes native
   ones alone, and no load or store; and the offset of a load's or a store's
   own, imm, is read only beside a mem_ptr.  An address in an array is made
   by elem_ptr, for the vector accesses that say so (VMEM_ELEMS), or by
   array.data, for a call, and no safepoint comes between it and what reads
   it: the collector may move the array there.  Off unless WARMC_VERIFY_SSA
   is set. */
static void ir_verify_addrs(IrFunc *f, const char *stage) {
  enum { AT_MEM = 1, AT_ELEM = 2, AT_DATA = 4 };
  uint8_t *native = xcalloc(f->ninsts ? f->ninsts : 1, 1);
#define NATIVE(x_) native[ir_resolve(f, (x_))]
  for (bool again = true; again;) {
    again = false;
    for (uint32_t oi = 0; oi < f->norder; oi++) {
      Block *b = &f->blocks[f->order[oi]];
      for (uint32_t i = 0; i < b->ninsts; i++) {
        Ref v = b->insts[i];
        Inst *in = &f->insts[v];
        Ref *a = ir_args(f, v);
        uint8_t n = native[v];
        switch (in->op) {
          case I_MEM_PTR: case I_MEM_BASE: n = AT_MEM; break;
          case I_ELEM_PTR: n = AT_ELEM; break;
          case I_ARRAY_DATA: n = AT_DATA; break;
          case I_MEM_ADDR: n = in->nargs == 2 ? NATIVE(a[1]) : 0; break;
          case I_ADD: case I_SELECT: n = NATIVE(a[0]) | NATIVE(a[1]); break;
          case I_SUB: n = NATIVE(a[1]) ? 0 : NATIVE(a[0]); break;
          case I_COPY: n = NATIVE(a[0]); break;
          default: break;
        }
        if (n != native[v]) { native[v] = n; again = true; }
      }
      for (uint32_t s = 0; s < b->nsuccs; s++) {
        Edge *e = &b->succs[s];
        for (uint32_t j = 0; j < e->nargs; j++) {
          Ref p = f->blocks[e->target].params[j];
          uint8_t n = native[p] | NATIVE(e->args[j]);
          if (n != native[p]) { native[p] = n; again = true; }
        }
      }
    }
  }
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    Block *b = &f->blocks[f->order[oi]];
    for (uint32_t i = 0; i < b->ninsts; i++) {
      Ref v = b->insts[i];
      Inst *in = &f->insts[v];
      bool addr = in->op == I_MEM_ADDR || in->op == I_MEM_PTR;
      bool vec = in->op == I_VLOAD || in->op == I_VSTORE || in->op == I_VLDN;
      if (!addr && !vec && in->op != I_LOAD && in->op != I_STORE) continue;
      Ref at = ir_resolve(f, ir_args(f, v)[0]);
      const Inst *ai = &f->insts[at];
      const char *bad = NULL;
      if (vec) {
        if (!native[at]) bad = "takes an index for a native address";
        else if (native[at] != (in->imm2 & VMEM_ELEMS ? AT_ELEM : AT_MEM))
          bad = "takes an element's address for the memory's, or the other way round";
      } else if (addr) {
        if (native[at]) bad = "takes a native address for an index";
      } else if (native[at] && ai->op != I_MEM_PTR &&
                 !(ai->op == I_MEM_ADDR && ir_is_mem_base(f, ir_resolve(f, ir_args(f, at)[1])))) {
        bad = "takes a native address the back ends do not tell";
      } else if (in->imm && ai->op != I_MEM_PTR) {
        bad = "has an offset, and no mem_ptr";
      }
      if (bad)
        warmc_fatal("ir_verify(%s): v%u in %s, a %s, %s (v%u, %s)", stage, v,
                    f->m->funcs[f->func_index].sym, ir_op_name(in->op), bad, at, ir_op_name(ai->op));
    }
  }
  uint32_t *seen = xcalloc(f->nblocks ? f->nblocks : 1, sizeof *seen), stamp = 0;
  uint32_t *work = xmalloc((f->nblocks ? f->nblocks : 1) * sizeof *work);
  for (uint32_t oi = 0; oi < f->norder; oi++) {
    uint32_t bi = f->order[oi];
    const Block *b = &f->blocks[bi];
    for (uint32_t i = 0; i < b->ninsts + b->nsuccs; i++) {
      const Edge *e = i < b->ninsts ? NULL : &b->succs[i - b->ninsts];
      const Ref *a = e ? e->args : ir_args(f, b->insts[i]);
      uint32_t na = e ? e->nargs : f->insts[b->insts[i]].nargs;
      for (uint32_t j = 0; j < na; j++) {
        Ref x = ir_resolve(f, a[j]);
        if ((native[x] & (AT_ELEM | AT_DATA)) &&
            !ir_no_safepoint_since(f, x, bi, e ? b->ninsts : i, seen, ++stamp, work))
          warmc_fatal("ir_verify(%s): b%u of %s reads v%u, an address in an array, behind a "
                      "safepoint", stage, bi, f->m->funcs[f->func_index].sym, x);
      }
    }
  }
  xfree(work);
  xfree(seen);
#undef NATIVE
  xfree(native);
}

/* WARMC_CHECK_TYPES=1: what the passes take for granted of references,
   tested where the program runs.  A conversion's, a param's and a select's
   type holds where the value is made, an access that checks for no null
   reads an object, and one that checks no bounds reads an element its array
   has; here each gets a test and a trap of its own (TRAP_ASSUMED).  A pass
   that is wrong about one shows by itself only where the object happens to
   be null, or of another type, on a way the program takes; a conversion
   moved above its cast is wrong on every way that does not pass the cast.
   A vector of an array's elements has them all in the array: one too far
   reads or writes what lies behind it, mostly zeros or nothing's.
   test/fuzz_gc.py and test/fuzz_loops.py run programs so. */
typedef struct {
  IrFunc *f;
  uint32_t bi;
} TyChk;

/* x, a condition or a reference, is not 0 (as I_TRAP_IF traps where it is) */
static void ct_holds(TyChk *c, Ref x) {
  ir_emit(c->f, c->bi, I_TRAP_IF, 0, &x, 1, TRAP_ASSUMED, 0);
}

/* x is of heap type ht, or null */
static void ct_heap(TyChk *c, Ref x, HeapType ht) {
  const Module *m = c->f->m;
  uint32_t kind, depth = 0;
  uint64_t id = 0;
  if (ht >= 0) {
    kind = m->types[ht].kind == CT_FUNC ? RTK_CONCRETE_FUNC : RTK_CONCRETE_ANY;
    if (m->types[ht].kind == CT_CONT) return;
    depth = m->types[ht].depth;
    id = m->types[ht].id;
  } else {
    switch (ht) {
      case HT_EQ: kind = RTK_EQ; break;
      case HT_I31: kind = RTK_I31; break;
      case HT_STRUCT: kind = RTK_STRUCT; break;
      case HT_ARRAY: kind = RTK_ARRAY; break;
      default: return;
    }
  }
  Ref t = ir_emit(c->f, c->bi, I_REF_TEST, VT_I32, &x, 1,
                  RTEST_MK(kind | RTK_NULLABLE, depth, ht), id);
  ct_holds(c, t);
}

static void ct_value(TyChk *c, Ref v) {
  ValType t = (ValType)c->f->insts[v].type;
  if (!vt_is_ref(t)) return;
  if (!vt_nullable(t)) ct_holds(c, v);
  ct_heap(c, v, vt_heap(t));
}

/* The I_ELEM_PTR the address at is made from, by whatever sums, copies and
   params, into *ptr; false where there are two of different arrays.  seen has
   a byte for each value. */
static bool ct_elem_ptr(IrFunc *f, Ref at, Ref *ptr, uint8_t *seen) {
  at = ir_resolve(f, at);
  if (seen[at]) return true;
  seen[at] = 1;
  const Inst *in = &f->insts[at];
  switch (in->op) {
    case I_ELEM_PTR:
      if (*ptr != REF_NONE &&
          (ir_resolve(f, ir_args(f, *ptr)[0]) != ir_resolve(f, ir_args(f, at)[0]) ||
           f->insts[*ptr].imm != in->imm || f->insts[*ptr].imm2 != in->imm2))
        return false;
      *ptr = at;
      return true;
    case I_ADD: case I_SUB: case I_COPY:
      for (uint32_t i = 0; i < in->nargs; i++)
        if (!ct_elem_ptr(f, ir_args(f, at)[i], ptr, seen)) return false;
      return true;
    case I_PARAM: {
      const uint32_t t = in->block;
      uint32_t j = 0;
      while (f->blocks[t].params[j] != at) j++;
      for (uint32_t p = 0; p < f->nblocks; p++) {
        const Block *q = &f->blocks[p];
        if (!q->reachable) continue;
        for (uint32_t k = 0; k < q->nsuccs; k++)
          if (q->succs[k].target == t && !ct_elem_ptr(f, q->succs[k].args[j], ptr, seen))
            return false;
      }
      return true;
    }
    default: return true;
  }
}

static Ref ct_op(TyChk *c, IrOp op, ValType t, Ref x, Ref y) {
  Ref a[2] = { x, y };
  return ir_emit(c->f, c->bi, op, t, a, y == REF_NONE ? 1 : 2, 0, 0);
}

/* what the vector access in reads or writes, from the address at on, are
   elements of its array */
static void ct_elems(TyChk *c, const Inst *in, Ref at) {
  IrFunc *f = c->f;
  Ref ptr = REF_NONE;
  uint8_t *seen = xcalloc(f->ninsts, 1);
  bool one = ct_elem_ptr(f, at, &ptr, seen);
  xfree(seen);
  if (!one || ptr == REF_NONE) return;
  const Inst from = f->insts[ptr];
  Ref bytes = ir_const(f, c->bi, VT_I64, in->op == I_VLDN ? 16 * VLDN_M(in->imm2) : 16);
  Ref a[2] = { ir_args(f, ptr)[0], ir_const(f, c->bi, VT_I32, 0) };
  ct_holds(c, a[0]);
  Ref first = ir_emit(f, c->bi, I_ELEM_PTR, VT_I64, a, 2, from.imm, from.imm2);
  Ref len = ct_op(c, I_EXTENDU, VT_I64, ct_op(c, I_ARRAY_LEN, VT_I32, a[0], REF_NONE), REF_NONE);
  Ref size = ct_op(c, I_SHL, VT_I64, len, ir_const(f, c->bi, VT_I64, from.imm2));
  Ref off = ct_op(c, I_ADD, VT_I64, ct_op(c, I_SUB, VT_I64, at, first), ir_const(f, c->bi, VT_I64, in->imm));
  /* (an address below the first element is one far above the last) */
  ct_holds(c, ct_op(c, I_LEU, VT_I32, bytes, size));
  ct_holds(c, ct_op(c, I_LEU, VT_I32, off, ct_op(c, I_SUB, VT_I64, size, bytes)));
}

static void ir_check_types(IrFunc *f) {
  for (uint32_t bi = 0; bi < f->nblocks; bi++) {
    if (!f->blocks[bi].reachable) continue;
    TyChk c = { f, bi };
    uint32_t n = f->blocks[bi].ninsts;
    uint32_t *old = xmalloc((n ? n : 1) * sizeof *old);
    if (n) memcpy(old, f->blocks[bi].insts, n * sizeof *old);
    f->blocks[bi].ninsts = 0;
    if (bi != f->entry && !f->blocks[bi].is_pad)
      for (uint32_t p = 0; p < f->blocks[bi].nparams; p++) ct_value(&c, f->blocks[bi].params[p]);
    for (uint32_t i = 0; i < n; i++) {
      Ref v = old[i];
      const Inst in = f->insts[v];
      Ref a0 = in.nargs ? ir_args(f, v)[0] : REF_NONE;
      switch (in.op) {
        case I_FIELD_GET: case I_FIELD_SET: case I_ARRAY_GET: case I_ARRAY_SET:
        case I_ARRAY_LEN: case I_I31_GET:
          if (in.imm2 & GCF_NULLCHK) break;
          ct_holds(&c, a0);
          if ((in.op == I_ARRAY_GET || in.op == I_ARRAY_SET) && (in.imm2 & GCF_NOBOUND) &&
              !(in.imm2 & GCF_INIT)) {
            Ref a[2] = { ir_args(f, v)[1], ir_emit(f, bi, I_ARRAY_LEN, VT_I32, &a0, 1, 0, 0) };
            ct_holds(&c, ir_emit(f, bi, I_LTU, VT_I32, a, 2, 0, 0));
          }
          break;
        case I_VLOAD: case I_VLDN: case I_VSTORE:
          if (in.imm2 & VMEM_ELEMS) ct_elems(&c, &in, a0);
          break;
        default: break;
      }
      Block *b = &f->blocks[bi];
      GROW(f, b->insts, b->ninsts, b->cap_insts, uint32_t);
      b->insts[b->ninsts++] = v;
      if (ir_op_retypes(in.op)) ct_value(&c, v);
    }
    xfree(old);
  }
}

static bool g_verify_ssa, g_check_types;
static pthread_once_t g_verify_ssa_once = PTHREAD_ONCE_INIT;
static void verify_ssa_init(void) {
  g_verify_ssa = warmc_getenv("WARMC_VERIFY_SSA") != NULL;
  g_check_types = warmc_getenv("WARMC_CHECK_TYPES") != NULL;
}

void ir_check_assumed(IrFunc *f) {
  pthread_once(&g_verify_ssa_once, verify_ssa_init);
  if (g_check_types) ir_check_types(f);
}

void ir_verify(IrFunc *f, const char *stage) {
  pthread_once(&g_verify_ssa_once, verify_ssa_init);
  if (g_verify_ssa) {
    ir_verify_ssa(f, stage);
    ir_verify_addrs(f, stage);
  }

  /* Landing pads are only created, never destroyed, so the count must
     reconcile; and a result must still name a call that lives in a block --
     the inliner's whole-function result rewiring corrupts silently when it
     misses one, which is exactly what this turns into a fatal. */
  uint32_t pads = 0;
  uint8_t *inblock = xcalloc(f->ninsts ? f->ninsts : 1, 1);
  for (uint32_t bi = 0; bi < f->nblocks; bi++) {
    if (f->blocks[bi].is_pad) pads++;
    for (uint32_t i = 0; i < f->blocks[bi].ninsts; i++)
      inblock[f->blocks[bi].insts[i]] = 1;
  }
  if (pads != f->npads)
    warmc_fatal("ir_verify(%s): %s has %u pad blocks but npads says %u",
                stage, f->m->funcs[f->func_index].sym, pads, f->npads);

  for (uint32_t oi = 0; oi < f->norder; oi++) {
    uint32_t bi = f->order[oi];
    Block *b = &f->blocks[bi];
    if (b->term == T_NONE)
      warmc_fatal("ir_verify(%s): block b%u in %s has no terminator",
                  stage, bi, f->m->funcs[f->func_index].sym);

    if (ir_block_has_eh(f, bi)) {
      if (b->ninsts == 0)
        warmc_fatal("ir_verify(%s): b%u in %s reaches a landing pad from an "
                    "empty block", stage, bi, f->m->funcs[f->func_index].sym);
      uint16_t last = f->insts[b->insts[b->ninsts - 1]].op;
      if (!ir_op_raises(last))
        warmc_fatal("ir_verify(%s): b%u in %s reaches a landing pad but ends "
                    "in %s", stage, bi, f->m->funcs[f->func_index].sym,
                    ir_op_name(last));
      /* what adds to the end of a block that branches, or counts its ways,
         need not think of handlers */
      if (b->term == T_BRIF || b->term == T_BRTABLE)
        warmc_fatal("ir_verify(%s): b%u in %s reaches a landing pad and branches",
                    stage, bi, f->m->funcs[f->func_index].sym);
      bool seen_eh = false;
      for (uint32_t s = 0; s < b->nsuccs; s++) {
        if (b->succs[s].eh) { seen_eh = true; continue; }
        if (seen_eh)
          warmc_fatal("ir_verify(%s): b%u in %s has an ordinary successor "
                      "behind an exceptional one", stage, bi,
                      f->m->funcs[f->func_index].sym);
      }
    }
    for (uint32_t s = 0; s < b->nsuccs; s++) {
      Edge *e = &b->succs[s];
      Block *t = &f->blocks[e->target];
      if (e->eh && !t->is_pad)
        warmc_fatal("ir_verify(%s): edge b%u->b%u is exceptional but b%u is "
                    "not a landing pad", stage, bi, e->target, e->target);
      if (e->nargs != t->nparams)
        warmc_fatal("ir_verify(%s): edge b%u->b%u passes %u args but b%u takes %u params",
                    stage, bi, e->target, e->nargs, e->target, t->nparams);
      for (uint32_t j = 0; j < e->nargs; j++)
        if (e->args[j] >= f->ninsts)
          warmc_fatal("ir_verify(%s): edge b%u->b%u arg %u is out of range", stage, bi, e->target, j);
    }
    for (uint32_t i = 0; i < b->ninsts; i++) {
      Inst *in = &f->insts[b->insts[i]];
      Ref *a = ir_args(f, b->insts[i]);
      for (uint32_t j = 0; j < in->nargs; j++)
        if (a[j] >= f->ninsts)
          warmc_fatal("ir_verify(%s): v%u arg %u out of range", stage, b->insts[i], j);

      if (in->op == I_VSHUFFLE && in->nargs != 3 && in->nargs != 4)
        warmc_fatal("ir_verify(%s): v%u is vshuffle with %u operands, not 3 or 4",
                    stage, b->insts[i], in->nargs);
      uint32_t want = ir_vec_arity(in->op);
      if (want != 0xffffffffu && in->nargs != want)
        warmc_fatal("ir_verify(%s): v%u is %s with %u operands, not %u",
                    stage, b->insts[i], ir_op_name(in->op), in->nargs, want);

      if ((in->op == I_RETURN_CALL || in->op == I_RETURN_CALL_INDIRECT ||
           in->op == I_RETURN_CALL_REF ||
           in->op == I_THROW || in->op == I_THROW_REF) &&
          i != b->ninsts - 1)
        warmc_fatal("ir_verify(%s): b%u in %s has %s before the end of the block",
                    stage, bi, f->m->funcs[f->func_index].sym, ir_op_name(in->op));

      if (in->op == I_RESULT) {
        uint16_t p = in->nargs ? f->insts[a[0]].op : I_NOP;
        if ((p != I_CALL && p != I_CALL_INDIRECT && p != I_CALL_REF) ||
            !inblock[a[0]])
          warmc_fatal("ir_verify(%s): v%u in %s is a result of v%u, which is "
                      "not a call in a block",
                      stage, b->insts[i], f->m->funcs[f->func_index].sym,
                      in->nargs ? a[0] : 0);
      }
    }
  }
  xfree(inblock);
}

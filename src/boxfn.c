/* Functions that box an integer, and keep the boxes they have made.

   Generic code takes an Int as an object.  Kotlin has kotlin.wasm.internal's
   getOrBoxInt make it: for -128..127 the one in a cache the function fills
   as it goes, for any other number a fresh one.  What that returns, inlined,
   is a merge of an element of the cache and a new object, of which escape
   analysis can say nothing, so every number a lambda was handed was an
   object in memory -- ktbench/lambda made 738 MB of them.

   What such a function F(x) does is known whole, though.  box_resolve runs
   F's body on every x there is: on ranges of them, cut in two where a test
   of x changes its answer inside one, and both ways where it asks whether
   something it kept is there.  It takes F for a box function when

   - F returns, for every x it does not trap for, an object of one exact
     type, each field of which is x, or a constant, or an immutable global
     (one written elsewhere too only starts as what x alone says, and then
     nothing more is said of it);
   - F writes nothing but globals that are its own -- no other function of
     the module reads or writes them, nor can anything outside it -- and the
     array one of them holds;
   - it writes those once: a global where it has just found it null, an
     element of the array where it has just found that null, and with the box
     of the only x whose box goes there;
   - whether the box of an x is kept does not depend on what F finds: it is
     a fresh one every time, or the same one every time;
   - F does not call itself, whose call would be a box like any other in F's
     own body, where it matters what the call writes.

   So two calls return one object exactly when both are for one x whose box
   F keeps (or for two whose boxes are one global's), and a call that is left
   out, or made later, changes nothing another call returns.  A call of F is
   an I_BOX from then on (ir_build.c box_site): x, as an object.  Reading a
   field of it is x, testing its type is decided, and one that never leaves
   the function is never made (opt.c pass_escape).  Those still there when
   inlining is over are made calls of F again, and those are inlined as any
   other (opt.c box_expand).  -fno-boxes: none of it.

   One thing is not so: F may run out of heap or of stack between two boxes
   it keeps together, a true and a false, and leave one of them there and the
   other null, for whoever calls into the instance after the trap.  What
   globals hold after a trap is promised under -fexact-trap alone, which
   refuses such an F; without it a call of F that is still made is checked
   (BoxFn.torn), so that the null traps where an object was promised. */
#include "warmc.h"
#include "ir.h"

#include <stdio.h>
#include <string.h>

typedef __int128 Wide;

#define BX_RANGES 32u   /* of x */
#define BX_PATHS  64u   /* through F, for one range */
#define BX_FORKS  10u   /* questions on a path */
#define BX_STEPS  2000u /* instructions and blocks on a path */
#define BX_WORK   (1u << 22) /* and on all of them, for every F of the module */
#define BX_DEPTH  4u    /* calls */
#define BX_BODIES 6u    /* functions F calls, and F */
#define BX_KEPT   4u    /* globals F keeps things in */
#define BX_OBJS   4u    /* objects a path makes */
#define BX_FIELDS 16u

/* A value of F's, for every x of the range being run */
enum {
  V_ANY,     /* not known */
  V_INT,     /* a number, its bits (a float's too) */
  V_ARG,     /* x + c, which for no x of the range leaves t's signed numbers */
  V_NULL,
  V_GLOBAL,  /* what immutable global i holds */
  V_NEW,     /* object i of the path's */
  V_KEPT,    /* what the global of kept[i] held when F was called */
  V_ELEM     /* what x's element of the array there held then */
};
typedef struct {
  uint8_t k;
  ValType t;
  uint32_t i;
  uint64_t bits;
  Wide c;
} Val;

/* An answer the path has had: none yet, null, an object */
enum { ASK, NUL, OBJ };

/* A global F keeps a box in, or an array of them */
typedef struct {
  uint32_t g;
  bool arr;
  uint32_t ati, len;       /* the array's type and length */
  bool has;                /* one box: its fields, the same at every store */
  Val box[BX_FIELDS];
  bool placed;             /* an array: x's element is x + c */
  Wide c;
  /* on the path being run: what was there, and what F has put there */
  uint8_t was, ewas;
  bool set, eset;
  uint32_t now, enow;
} Kept;

typedef struct {
  bool arr, stored;
  Val fld[BX_FIELDS];
} Obj;

/* What F does for a range of x: a box of its own every time, the one kept
   in a global, the one at x's element, or a trap */
enum { C_NONE, C_FRESH, C_GLOBAL, C_ELEM, C_TRAP };
typedef struct {
  Wide lo, hi;
  uint8_t cls;
  uint32_t kept;
  uint32_t code;           /* the trap */
  bool has;                /* the fields below are the box's */
  Val fld[BX_FIELDS];
} Range;

typedef enum { X_ON, X_RET, X_TRAP, X_CUT, X_NO } End;

typedef struct {
  Module *m;
  const OptOpts *o;
  uint32_t fi, ti;
  const CompType *t;
  bool known[BX_FIELDS];
  ValType at;              /* x's type */

  uint32_t body_of[BX_BODIES];
  IrFunc *body[BX_BODIES];
  uint32_t nbody;

  Kept kept[BX_KEPT];
  uint32_t nkept, nboxes;  /* those that keep one box */
  bool torn;               /* a trap can leave some of those null and some not */

  Range r;                 /* the range being run */
  End end;
  Wide cut;                /* X_CUT: the first x of its upper part */
  uint32_t code;           /* X_TRAP */
  const char *why;         /* X_NO */
  uint32_t steps, work;

  uint8_t way[BX_FORKS];   /* the path: the answers it takes, in order */
  uint32_t nway, at_way;
  uint8_t boxwas;          /* the one-box globals are null together */
  Obj obj[BX_OBJS];
  uint32_t nobj, arrobj;

  Range done[BX_RANGES];
  struct { Wide lo, hi; } todo[BX_RANGES];
} Bx;

static Val bx_no(Bx *x, const char *why) {
  if (x->end == X_ON) { x->end = X_NO; x->why = why; }
  return (Val){ .k = V_ANY };
}

static Val bx_cut(Bx *x, Wide at) {
  if (at <= x->r.lo || at > x->r.hi) return bx_no(x, "a cut outside the range");
  if (x->end == X_ON) { x->end = X_CUT; x->cut = at; }
  return (Val){ .k = V_ANY };
}

static Val bx_trap(Bx *x, uint32_t code) {
  if (x->end == X_ON) { x->end = X_TRAP; x->code = code; }
  return (Val){ .k = V_ANY };
}

static Val bx_int(ValType t, uint64_t bits) {
  if (t == VT_I32 || t == VT_F32) bits &= 0xffffffffu;
  return (Val){ .k = V_INT, .t = t, .bits = bits };
}

static int64_t bx_signed(ValType t, uint64_t bits) {
  return t == VT_I64 ? (int64_t)bits : (int64_t)(int32_t)(uint32_t)bits;
}

/* The one number a value is, for every x of the range */
static bool bx_const(const Bx *x, Val a, uint64_t *out) {
  if (a.k == V_INT) { *out = a.bits; return true; }
  if (a.k != V_ARG || x->r.lo != x->r.hi) return false;
  *out = (uint64_t)(x->r.lo + a.c);
  if (a.t == VT_I32) *out &= 0xffffffffu;
  return true;
}

/* x + c as t holds it, c brought back by 2^width where every x + c is past
   t's numbers, the range cut where only some are */
static Val bx_arg(Bx *x, ValType t, Wide c) {
  Wide span = (Wide)1 << (t == VT_I64 ? 64 : 32), top = span / 2 - 1, bot = -(span / 2);
  if (x->r.lo + c > top) c -= span;
  else if (x->r.hi + c < bot) c += span;
  if (x->r.lo + c < bot) return bx_cut(x, bot - c);
  if (x->r.hi + c > top) return bx_cut(x, top + 1 - c);
  return (Val){ .k = V_ARG, .t = t, .c = c };
}

/* Whether x + c is in lo..hi: 1 for every x of the range, 0 for none, -1
   where the range is cut */
static int bx_within(Bx *x, Val a, Wide lo, Wide hi) {
  Wide l = x->r.lo + a.c, h = x->r.hi + a.c;
  if (l >= lo && h <= hi) return 1;
  if (h < lo || l > hi) return 0;
  bx_cut(x, l < lo ? lo - a.c : hi + 1 - a.c);
  return -1;
}

static bool bx_is_cmp(uint16_t op) { return op >= I_EQ && op <= I_GEU; }

static bool bx_cmp_at(uint16_t op, ValType t, Val a, uint64_t k, bool swap, Wide at) {
  uint64_t v = (uint64_t)(at + a.c), r = 0;
  opt_fold_int(op, t, swap ? k : v, swap ? v : k, &r);
  return r != 0;
}

/* x + c against a number, or (swap) the number against it */
static Val bx_compare(Bx *x, uint16_t op, ValType t, Val a, uint64_t k, bool swap) {
  if (op == I_EQ || op == I_NE) {
    Wide at = (Wide)bx_signed(t, k) - a.c;
    if (at < x->r.lo || at > x->r.hi) return bx_int(VT_I32, op == I_NE);
    if (x->r.lo == x->r.hi) return bx_int(VT_I32, op == I_EQ);
    return bx_cut(x, at == x->r.lo ? at + 1 : at);
  }
  /* unsigned, the numbers below zero come after the others */
  if ((op == I_LTU || op == I_GTU || op == I_LEU || op == I_GEU) &&
      x->r.lo + a.c < 0 && x->r.hi + a.c >= 0)
    return bx_cut(x, -a.c);
  /* so over the range the answer changes once, or not */
  bool first = bx_cmp_at(op, t, a, k, swap, x->r.lo);
  if (bx_cmp_at(op, t, a, k, swap, x->r.hi) == first) return bx_int(VT_I32, first);
  Wide l = x->r.lo, h = x->r.hi;
  while (h - l > 1) {
    Wide mid = l + (h - l) / 2;
    if (bx_cmp_at(op, t, a, k, swap, mid) == first) l = mid; else h = mid;
  }
  return bx_cut(x, h);
}

/* An operator on two integers of type t, its result of type rt */
static Val bx_binop(Bx *x, uint16_t op, ValType t, ValType rt, Val a, Val b) {
  if (op == I_ADD && a.k == V_ARG && b.k == V_INT) return bx_arg(x, t, a.c + bx_signed(t, b.bits));
  if (op == I_ADD && b.k == V_ARG && a.k == V_INT) return bx_arg(x, t, b.c + bx_signed(t, a.bits));
  if (op == I_SUB && a.k == V_ARG && b.k == V_INT) return bx_arg(x, t, a.c - bx_signed(t, b.bits));
  if (op == I_AND && (a.k == V_ARG) != (b.k == V_ARG)) {
    /* the low bits, which are all of it where it is no more than they hold */
    Val v = a.k == V_ARG ? a : b, w = a.k == V_ARG ? b : a;
    if (w.k == V_INT && w.bits && !(w.bits & (w.bits + 1)) && bx_signed(t, w.bits) > 0) {
      int in = bx_within(x, v, 0, (Wide)w.bits);
      if (in < 0) return (Val){ .k = V_ANY };
      if (in) return v;
    }
  }
  uint64_t p, q, r;
  if (bx_const(x, a, &p) && bx_const(x, b, &q) && opt_fold_int(op, t, p, q, &r)) return bx_int(rt, r);
  if (bx_is_cmp(op)) {
    if (a.k == V_ARG && b.k == V_INT) return bx_compare(x, op, t, a, b.bits, false);
    if (a.k == V_INT && b.k == V_ARG) return bx_compare(x, op, t, b, a.bits, true);
  }
  return (Val){ .k = V_ANY };
}

static Val bx_unop(Bx *x, uint16_t op, ValType t, ValType rt, Val a) {
  if (op == I_EQZ && a.k == V_ARG) return bx_compare(x, I_EQ, t, a, 0, false);
  if (a.k == V_ARG) {
    int in = 0;
    switch (op) {
      case I_EXTENDS: return (Val){ .k = V_ARG, .t = VT_I64, .c = a.c };
      case I_EXTENDU:
        in = bx_within(x, a, 0, INT32_MAX);
        if (in >= 0) return (Val){ .k = V_ARG, .t = VT_I64, .c = a.c + (in ? 0 : (Wide)1 << 32) };
        break;
      case I_WRAP: case I_EXT32S: in = bx_within(x, a, INT32_MIN, INT32_MAX); break;
      case I_EXT8S: in = bx_within(x, a, INT8_MIN, INT8_MAX); break;
      case I_EXT16S: in = bx_within(x, a, INT16_MIN, INT16_MAX); break;
      default: break;
    }
    if (in < 0) return (Val){ .k = V_ANY };
    if (in) return (Val){ .k = V_ARG, .t = rt, .c = a.c };
  }
  uint64_t p, r;
  if (bx_const(x, a, &p) && opt_fold_int1(op, t, p, &r)) return bx_int(rt, r);
  return (Val){ .k = V_ANY };
}

/* What the path takes the next open question to be: 0 or 1, as the way
   being run says, and 0 the first time it is asked */
static int bx_ask(Bx *x) {
  if (x->at_way == x->nway) {
    if (x->nway == BX_FORKS) { bx_no(x, "too many questions"); return -1; }
    x->way[x->nway++] = 0;
  }
  return x->way[x->at_way++];
}

/* Whether a reference is an object: 1, 0 or, having given up, -1 */
static int bx_nonnull(Bx *x, Val a) {
  uint8_t *was;
  switch (a.k) {
    case V_NULL: return 0;
    case V_NEW: return 1;
    case V_GLOBAL:
      if (!vt_nullable(x->m->globals[a.i].type)) return 1;
      break;
    case V_KEPT: case V_ELEM:
      was = a.k == V_ELEM ? &x->kept[a.i].ewas : x->kept[a.i].arr ? &x->kept[a.i].was : &x->boxwas;
      if (*was == ASK) {
        int r = bx_ask(x);
        if (r < 0) return -1;
        *was = r ? NUL : OBJ;
      }
      return *was == OBJ;
    default: break;
  }
  bx_no(x, "a null test of a reference not known");
  return -1;
}

/* Which way a condition goes: 1, 0, or -1 where the range is cut or it is
   not known */
static int bx_truth(Bx *x, Val a) {
  uint64_t v;
  if (a.k == V_ARG) a = bx_compare(x, I_NE, a.t, a, 0, false);
  if (x->end != X_ON) return -1;
  if (bx_const(x, a, &v)) return v != 0;
  bx_no(x, "a branch on something not known");
  return -1;
}

static Kept *bx_kept(Bx *x, uint64_t g) {
  for (uint32_t k = 0; k < x->nkept; k++)
    if (x->kept[k].g == g) return &x->kept[k];
  return NULL;
}

static uint32_t bx_field(const Bx *x, uint64_t off) {
  for (uint32_t j = 0; j < x->t->nfields; j++)
    if ((uint64_t)x->t->hdr_size + x->t->fields[j].offset == off) return j;
  return UINT32_MAX;
}

static bool bx_same(Val a, Val b) {
  if (a.k != b.k) return false;
  switch (a.k) {
    case V_INT: return a.bits == b.bits;
    case V_ARG: return a.t == b.t && a.c == b.c;
    case V_NULL: return true;
    case V_GLOBAL: return a.i == b.i;
    default: return false;
  }
}

/* The fields of the box F has for each x of the range: those of one it makes
   for x on this path, V_ANY where another path's differ */
static void bx_note(Bx *x, const Obj *b) {
  for (uint32_t j = 0; j < x->t->nfields; j++)
    if (!x->r.has || !bx_same(x->r.fld[j], b->fld[j]))
      x->r.fld[j] = x->r.has ? (Val){ .k = V_ANY } : b->fld[j];
  x->r.has = true;
}

/* How many of the one-box globals the path has written */
static uint32_t bx_nset(const Bx *x) {
  uint32_t n = 0;
  for (uint32_t k = 0; k < x->nkept; k++) n += !x->kept[k].arr && x->kept[k].set;
  return n;
}

/* An allocation or a call, either of which can trap: not between the writes
   of the globals that are null together, where a trap shows what they hold */
static bool bx_may_trap(Bx *x) {
  uint32_t n = bx_nset(x);
  if (!n || n == x->nboxes) return false;
  x->torn = true;
  if (x->o->exact_trap) bx_no(x, "a trap could leave one box of several");
  return x->o->exact_trap;
}

static Val bx_new(Bx *x, bool arr) {
  if (x->nobj == BX_OBJS || (arr && x->arrobj != UINT32_MAX)) return bx_no(x, "too many objects");
  if (bx_may_trap(x)) return (Val){ .k = V_ANY };
  Obj *b = &x->obj[x->nobj];
  memset(b, 0, sizeof *b);
  b->arr = arr;
  if (arr) x->arrobj = x->nobj;
  else
    for (uint32_t j = 0; j < x->t->nfields; j++) {
      ValType ft = vt_unpacked(x->t->fields[j].type);
      b->fld[j] = vt_is_ref(ft) ? (Val){ .k = V_NULL } : ft == VT_V128 ? (Val){ .k = V_ANY } : bx_int(ft, 0);
    }
  return (Val){ .k = V_NEW, .i = x->nobj++ };
}

static void bx_global_set(Bx *x, uint64_t g, Val v) {
  Kept *s = bx_kept(x, g);
  if (!s) { bx_no(x, "a global that is not its own"); return; }
  if (v.k != V_NEW || x->obj[v.i].arr != s->arr || x->obj[v.i].stored) {
    bx_no(x, "keeps something it did not just make");
    return;
  }
  if (s->set || (s->arr ? s->was : x->boxwas) != NUL) { bx_no(x, "a global written over"); return; }
  Obj *b = &x->obj[v.i];
  b->stored = true;
  s->set = true;
  s->now = v.i;
  if (s->arr) return;
  /* one box, for every x it is returned for: a field that is not one thing
     for all of them is V_ANY */
  for (uint32_t j = 0; j < x->t->nfields; j++) {
    Val f = b->fld[j];
    uint64_t bits;
    if (bx_const(x, f, &bits)) f = bx_int(vt_unpacked(x->t->fields[j].type), bits);
    bool one = f.k == V_INT || f.k == V_NULL || f.k == V_GLOBAL;
    s->box[j] = one && (!s->has || bx_same(s->box[j], f)) ? f : (Val){ .k = V_ANY };
  }
  s->has = true;
}

/* An access of the array, an element of which is x's: the global that keeps
   it, or NULL once the path has ended */
static Kept *bx_element(Bx *x, Val arr, Val idx) {
  Kept *s = NULL;
  for (uint32_t k = 0; k < x->nkept; k++)
    if (x->kept[k].arr) s = &x->kept[k];
  bool made = arr.k == V_NEW && x->obj[arr.i].arr;
  if (!s || (!made && (arr.k != V_KEPT || &x->kept[arr.i] != s))) {
    bx_no(x, "an array that is not its own");
    return NULL;
  }
  int there = bx_nonnull(x, arr);
  if (there == 0) bx_trap(x, TRAP_NULL_REF);
  if (there <= 0) return NULL;
  uint64_t k;
  Wide c;
  Val in;
  if (idx.k == V_ARG) {
    in = bx_compare(x, I_LTU, VT_I32, idx, s->len, false);
    c = idx.c;
  } else if (bx_const(x, idx, &k) && x->r.lo == x->r.hi) {
    in = bx_int(VT_I32, k < s->len);
    c = (Wide)k - x->r.lo;
  } else {
    bx_no(x, "an element that is not its number's");
    return NULL;
  }
  if (x->end != X_ON) return NULL;
  if (!in.bits) { bx_trap(x, TRAP_ARRAY_OOB); return NULL; }
  if (s->placed && s->c != c) { bx_no(x, "two elements for one number"); return NULL; }
  s->placed = true;
  s->c = c;
  return s;
}

static Val bx_run(Bx *x, uint32_t fi, Val arg, uint32_t depth);

static Val bx_call(Bx *x, IrFunc *g, Ref v, const Val *val, uint32_t depth) {
  const Inst *in = &g->insts[v];
  const Func *fn = &x->m->funcs[in->imm];
  const CompType *sig = &x->m->types[fn->type_index];
  if (depth == BX_DEPTH || fn->imported || !fn->body || sig->nparams != 1 || sig->nresults != 1)
    return bx_no(x, "a call");
  if (in->imm == x->fi) return bx_no(x, "a call of itself");
  if (bx_may_trap(x)) return (Val){ .k = V_ANY };
  return bx_run(x, (uint32_t)in->imm, val[ir_resolve(g, ir_args(g, v)[0])], depth + 1);
}

static Val bx_inst(Bx *x, IrFunc *g, Ref v, const Val *val, uint32_t depth) {
  const Inst *in = &g->insts[v];
  const Ref *a = ir_args(g, v);
#define A(k_) val[ir_resolve(g, a[k_])]
#define AT(k_) ((ValType)g->insts[ir_resolve(g, a[k_])].type)
  switch (in->op) {
    case I_CONST:
      if (vt_is_ref((ValType)in->type)) return (Val){ .k = in->imm ? V_ANY : V_NULL };
      return in->type == VT_V128 ? (Val){ .k = V_ANY } : bx_int((ValType)in->type, in->imm);
    case I_REF_NULL: return (Val){ .k = V_NULL };
    case I_REF_CONVERT: case I_COPY: return A(0);
    case I_SELECT: {
      int c = bx_truth(x, A(2));
      return c < 0 ? (Val){ .k = V_ANY } : A(c ? 0 : 1);
    }
    case I_GLOBAL_GET: {
      const Global *G = &x->m->globals[in->imm];
      Kept *s = bx_kept(x, in->imm);
      if (s) return s->set ? (Val){ .k = V_NEW, .i = s->now }
                           : (Val){ .k = V_KEPT, .i = (uint32_t)(s - x->kept) };
      if (G->mutable_) return (Val){ .k = V_ANY };
      if (vt_is_ref(G->type)) return (Val){ .k = V_GLOBAL, .i = (uint32_t)in->imm };
      if (!G->imported && G->init.n == 1 &&
          (G->init.ins[0].op == IOP_I32_CONST || G->init.ins[0].op == IOP_I64_CONST))
        return bx_int(G->type, G->init.ins[0].lo);
      return (Val){ .k = V_ANY };
    }
    case I_GLOBAL_SET:
      bx_global_set(x, in->imm, A(0));
      return (Val){ .k = V_ANY };
    case I_REF_IS_NULL: {
      int r = bx_nonnull(x, A(0));
      return r < 0 ? (Val){ .k = V_ANY } : bx_int(VT_I32, !r);
    }
    case I_REF_TEST: {
      Val r = A(0);
      if (r.k == V_NEW ? x->obj[r.i].arr : r.k == V_KEPT ? x->kept[r.i].arr : r.k != V_ELEM && r.k != V_NULL)
        return bx_no(x, "a type test of something not a box");
      int n = bx_nonnull(x, r);
      if (n < 0) return (Val){ .k = V_ANY };
      int yes = n ? opt_ref_test(x->m, x->ti, in->imm, in->imm2)
                  : (RTEST_KIND(in->imm) & RTK_NULLABLE) != 0;
      return yes < 0 ? bx_no(x, "a type test not decided") : bx_int(VT_I32, (uint64_t)yes);
    }
    case I_TRAP_IF: {
      int r = vt_is_ref(AT(0)) ? bx_nonnull(x, A(0)) : bx_truth(x, A(0));
      return r == 0 ? bx_trap(x, (uint32_t)in->imm) : (Val){ .k = V_ANY };
    }
    case I_STRUCT_NEW:
      return in->imm == x->ti ? bx_new(x, false) : bx_no(x, "an object of another type");
    case I_ARRAY_NEW: {
      uint64_t len;
      for (uint32_t k = 0; k < x->nkept; k++)
        if (x->kept[k].arr && x->kept[k].ati == in->imm && in->nargs == 1 &&
            bx_const(x, A(0), &len) && len == x->kept[k].len)
          return bx_new(x, true);
      return bx_no(x, "an array of another kind");
    }
    case I_FIELD_SET: {
      Val b = A(0);
      uint32_t j = bx_field(x, in->imm);
      if (b.k != V_NEW || x->obj[b.i].arr || x->obj[b.i].stored || j == UINT32_MAX)
        return bx_no(x, "a write to an object");
      x->obj[b.i].fld[j] = A(1);
      return (Val){ .k = V_ANY };
    }
    case I_ARRAY_GET: {
      Kept *s = bx_element(x, A(0), A(1));
      if (!s) return (Val){ .k = V_ANY };
      if (s->eset) return (Val){ .k = V_NEW, .i = s->enow };
      return A(0).k == V_NEW ? (Val){ .k = V_NULL } : (Val){ .k = V_ELEM, .i = (uint32_t)(s - x->kept) };
    }
    case I_ARRAY_SET: {
      Kept *s = bx_element(x, A(0), A(1));
      if (!s) return (Val){ .k = V_ANY };
      Val b = A(2);
      if (b.k != V_NEW || x->obj[b.i].arr || x->obj[b.i].stored)
        return bx_no(x, "keeps something it did not just make");
      if (s->eset || (A(0).k != V_NEW && s->ewas != NUL)) return bx_no(x, "an element written over");
      x->obj[b.i].stored = true;
      s->eset = true;
      s->enow = b.i;
      bx_note(x, &x->obj[b.i]);
      return (Val){ .k = V_ANY };
    }
    case I_CALL: return bx_call(x, g, v, val, depth);
    case I_TRAP: return bx_trap(x, (uint32_t)in->imm);
    default: break;
  }
  Val r = { .k = V_ANY };
  if (in->nargs == 2 && (AT(0) == VT_I32 || AT(0) == VT_I64) && AT(1) == AT(0))
    r = bx_binop(x, in->op, AT(0), (ValType)in->type, A(0), A(1));
  else if (in->nargs == 1 && (AT(0) == VT_I32 || AT(0) == VT_I64) &&
           (in->type == VT_I32 || in->type == VT_I64))
    r = bx_unop(x, in->op, AT(0), (ValType)in->type, A(0));
  /* a number not known may still be made of anything, but not by anything
     that traps, or that something else sees */
  if (r.k == V_ANY && x->end == X_ON && !ir_is_pure(in)) return bx_no(x, ir_op_name(in->op));
  return r;
#undef A
#undef AT
}

static IrFunc *bx_body(Bx *x, uint32_t fi) {
  for (uint32_t k = 0; k < x->nbody; k++)
    if (x->body_of[k] == fi) return x->body[k];
  if (x->nbody == BX_BODIES) return NULL;
  IrFunc *g = ir_build(x->m, fi, x->o);
  x->body_of[x->nbody] = fi;
  x->body[x->nbody++] = g;
  return g;
}

/* One path through function fi, for the range: what it returns, with
   x->end X_ON, or whatever else ended the path */
static Val bx_run(Bx *x, uint32_t fi, Val arg, uint32_t depth) {
  IrFunc *g = bx_body(x, fi);
  if (!g || g->npads || g->blocks[g->entry].nparams != 1) return bx_no(x, "a body it does not run");
  Val *val = xcalloc(g->ninsts ? g->ninsts : 1, sizeof(Val));
  Val ret = { .k = V_ANY };
  uint32_t bi = g->entry;
  val[g->blocks[bi].params[0]] = arg;
  while (x->end == X_ON) {
    const Block *b = &g->blocks[bi];
    x->work += b->ninsts + 1;
    if ((x->steps += b->ninsts + 1) > BX_STEPS) { bx_no(x, "too long a path"); break; }
    for (uint32_t i = 0; i < b->ninsts && x->end == X_ON; i++) {
      Ref v = b->insts[i];
      if (g->insts[v].op == I_NOP) continue;
      Val r = bx_inst(x, g, v, val, depth);
      val[v] = r;
    }
    if (x->end != X_ON) break;
    uint32_t s = 0;
    if (b->term == T_RETURN) {
      if (b->nret == 1) ret = val[ir_resolve(g, b->ret_args[0])];
      else bx_no(x, "no result");
      break;
    }
    if (b->term == T_BRIF) {
      Ref c = ir_resolve(g, b->term_arg);
      int r = bx_truth(x, val[c]);
      if (r < 0) break;
      s = r ? 0 : 1;
    } else if (b->term == T_TRAP) {
      bx_trap(x, (uint32_t)b->term_imm);
      break;
    } else if (b->term != T_JUMP) {
      bx_no(x, "a way on it does not take");
      break;
    }
    const Edge *e = &b->succs[s];
    const Block *t = &g->blocks[e->target];
    Val pass[8];
    if (e->eh || e->nargs != t->nparams || e->nargs > 8) { bx_no(x, "a way on it does not take"); break; }
    for (uint32_t j = 0; j < e->nargs; j++) pass[j] = val[ir_resolve(g, e->args[j])];
    for (uint32_t j = 0; j < e->nargs; j++) val[t->params[j]] = pass[j];
    bi = e->target;
  }
  xfree(val);
  return ret;
}

/* What a path came to, held against the other paths of its range */
static void bx_path_end(Bx *x, Val ret) {
  uint8_t cls = C_TRAP;
  uint32_t kept = 0;
  if (x->end == X_ON) {
    if (bx_nonnull(x, ret) == 0) bx_no(x, "a null box");
    if (x->end != X_ON) return;
    if (ret.k == V_ELEM) {
      cls = C_ELEM;
    } else if (ret.k == V_KEPT && !x->kept[ret.i].arr) {
      cls = C_GLOBAL;
      kept = ret.i;
    } else if (ret.k == V_NEW && !x->obj[ret.i].arr) {
      cls = C_FRESH;
      for (uint32_t k = 0; k < x->nkept; k++) {
        if (!x->kept[k].arr && x->kept[k].set && x->kept[k].now == ret.i) { cls = C_GLOBAL; kept = k; }
        if (x->kept[k].arr && x->kept[k].eset && x->kept[k].enow == ret.i) cls = C_ELEM;
      }
      if (cls != C_GLOBAL) bx_note(x, &x->obj[ret.i]);
    } else {
      bx_no(x, "returns something not a box");
    }
  }
  if (x->end == X_CUT || x->end == X_NO) return;
  uint32_t n = bx_nset(x);
  End was = x->end;
  x->end = X_ON;
  if (n && n < x->nboxes) bx_no(x, "one box kept of several");
  for (uint32_t k = 0; k < x->nkept; k++)
    if (x->kept[k].arr && x->kept[k].eset && x->arrobj != UINT32_MAX &&
        !(x->kept[k].set && x->kept[k].now == x->arrobj))
      bx_no(x, "a box in an array it does not keep");
  if (x->end == X_ON && x->r.cls != C_NONE &&
      (x->r.cls != cls || x->r.kept != kept || (cls == C_TRAP && x->r.code != x->code)))
    bx_no(x, "a number's box is kept on some paths only");
  if (x->end != X_ON) return;
  x->end = was;
  x->r.cls = cls;
  x->r.kept = kept;
  x->r.code = x->code;
}

/* Every path for the range x->r: false where it was cut, or F is not one */
static bool bx_range(Bx *x) {
  x->nway = 0;
  for (uint32_t path = 0; path < BX_PATHS; path++) {
    x->end = X_ON;
    x->steps = x->at_way = x->nobj = 0;
    x->arrobj = UINT32_MAX;
    x->boxwas = ASK;
    for (uint32_t k = 0; k < x->nkept; k++) {
      Kept *s = &x->kept[k];
      s->was = s->ewas = ASK;
      s->set = s->eset = false;
    }
    Val ret = bx_run(x, x->fi, (Val){ .k = V_ARG, .t = x->at }, 0);
    bx_path_end(x, ret);
    if (x->end == X_CUT || x->end == X_NO) return false;
    /* the next path: the last answer that can still be the other */
    while (x->nway && x->way[x->nway - 1]) x->nway--;
    if (!x->nway) return true;
    x->way[x->nway - 1] = 1;
  }
  x->end = X_ON;
  bx_no(x, "too many paths");
  return false;
}

/* The bits field j holds, of a number's: all of them, or an i8's or i16's */
static uint64_t bx_field_bits(const Bx *x, uint32_t j, uint64_t bits) {
  ValType s = x->t->fields[j].type;
  return s == VT_I8 ? bits & 0xff : s == VT_I16 ? bits & 0xffff
       : vt_width(s) == 4 ? bits & 0xffffffffu : bits;
}

static const Val *bx_fields(const Bx *x, const Range *r) {
  return r->cls == C_GLOBAL ? x->kept[r->kept].box : r->fld;
}

/* Field j over the ranges that make a box: x itself, one number or null, or
   one global */
static bool bx_field_of(const Bx *x, const Range *r, uint32_t n, uint32_t j, bool truth, BoxField *out) {
  ValType ft = vt_unpacked(x->t->fields[j].type);
  bool arg = ft == x->at, con = true, glob = true, first = true;
  uint64_t c = 0;
  uint32_t g = 0;
  for (uint32_t k = 0; k < n; k++) {
    if (r[k].cls == C_TRAP) continue;
    Val f = bx_fields(x, &r[k])[j];
    bool one = r[k].lo == r[k].hi, num = f.k == V_INT || f.k == V_NULL;
    uint64_t bits = f.k == V_INT ? f.bits : 0;
    if (f.k == V_ARG && one) { num = true; bits = (uint64_t)(r[k].lo + f.c); }
    bits = bx_field_bits(x, j, bits);
    uint64_t want = truth ? r[k].lo != 0 || !one : (uint64_t)r[k].lo;
    if (f.k == V_ARG && !one && !truth) arg = arg && f.c == 0 && f.t == x->at;
    else arg = arg && num && (one || truth) && bits == bx_field_bits(x, j, want);
    if (first) { c = bits; g = f.i; }
    con = con && num && bits == c;
    glob = glob && f.k == V_GLOBAL && f.i == g;
    first = false;
  }
  if (glob) *out = (BoxField){ BOXF_GLOBAL, g };
  else if (con) *out = (BoxField){ BOXF_CONST, c };
  else if (arg) *out = (BoxField){ BOXF_ARG, 0 };
  else return false;
  return true;
}

/* Whether what field j starts as, for each number, is that number's alone:
   not what a mutable global holds, or a box made for another number, or one
   thing where F has found something it keeps and another where not.  A call
   of F made later than it stands would find something else.  (Nor F's array:
   whoever reads it out of the field could write it.) */
static bool bx_starts_known(const Bx *x, const Range *r, uint32_t n, uint32_t j) {
  for (uint32_t k = 0; k < n; k++) {
    if (r[k].cls == C_TRAP) continue;
    uint8_t was = bx_fields(x, &r[k])[j].k;
    if (was != V_INT && was != V_ARG && was != V_NULL && was != V_GLOBAL) return false;
  }
  return true;
}

/* Whether field j starts as one thing for every number but 0 (not as an
   object F has made too, a field of which could be the number) */
static bool bx_of_truth(const Bx *x, const Range *r, uint32_t n, uint32_t j) {
  Val was = { .k = V_ANY };
  for (uint32_t k = 0; k < n; k++) {
    if (r[k].lo <= 0 && r[k].hi >= 0) continue;
    Val f = bx_fields(x, &r[k])[j];
    if (f.k == V_ARG && r[k].lo == r[k].hi) f = bx_int(f.t, (uint64_t)(r[k].lo + f.c));
    if (f.k != V_INT && f.k != V_NULL && f.k != V_GLOBAL) return false;
    if (was.k != V_ANY && !bx_same(was, f)) return false;
    was = f;
  }
  return true;
}

/* What F is, from what it does for each range, in order: b filled in */
static const char *bx_verdict(const Bx *x, const Range *r, uint32_t n, BoxFn *b) {
  uint32_t lo = UINT32_MAX, hi = 0, nbox = 0;
  for (uint32_t k = 0; k < n; k++) {
    if (r[k].cls == C_TRAP) {
      if (b->trap && b->trap != r[k].code) return "two kinds of trap";
      b->trap = r[k].code;
      continue;
    }
    if (r[k].cls == C_GLOBAL ? !x->kept[r[k].kept].has : !r[k].has) return "a box never made";
    if (lo == UINT32_MAX) lo = k;
    hi = k;
    nbox++;
  }
  if (!nbox || hi - lo + 1 != nbox) return "traps between two boxes";
  b->lo = (int64_t)r[lo].lo;
  b->hi = (int64_t)r[hi].hi;
  /* x's own box; or, of an i32 taken for true or false, the box of
     x != 0: every number but 0 has the one box, or a fresh one each time
     (0 has to have a range of its own, or no field tells it from others) */
  for (int truth = 0; truth < 2; truth++) {
    if (truth) {
      const Range *t = NULL;
      bool ok = x->at == VT_I32 && !b->trap;
      for (uint32_t k = 0; k < n && ok; k++) {
        if (r[k].lo <= 0 && r[k].hi >= 0) continue;
        if (!t) t = &r[k];
        ok = r[k].cls != C_ELEM && r[k].cls == t->cls && r[k].kept == t->kept;
      }
      if (!ok) break;
    }
    bool any = false, all = true;
    for (uint32_t j = 0; j < x->t->nfields && all; j++) {
      b->fld[j] = (BoxField){ BOXF_UNKNOWN, 0 };
      if (x->known[j]) all = bx_field_of(x, r, n, j, truth, &b->fld[j]);
      /* (no read is answered from one that others write too, but a call of F
         made later has to make the same box, and so has one handed x != 0
         for x) */
      else all = bx_starts_known(x, r, n, j) && (!truth || bx_of_truth(x, r, n, j));
      any = any || b->fld[j].kind == BOXF_ARG;
    }
    if (all && any) { b->truth = truth; return NULL; }
  }
  return "a field that is neither its number nor one thing";
}

/* The globals F writes, each its own, and the types of what it makes */
static const char *bx_setup(Bx *x, const uint32_t *touch, const uint8_t *exported) {
  Module *m = x->m;
  IrFunc *g = bx_body(x, x->fi);
  x->ti = UINT32_MAX;
  x->at = (ValType)g->insts[g->blocks[g->entry].params[0]].type;
  for (uint32_t oi = 0; oi < g->norder; oi++) {
    const Block *b = &g->blocks[g->order[oi]];
    for (uint32_t i = 0; i < b->ninsts; i++) {
      const Inst *in = &g->insts[b->insts[i]];
      if (in->op == I_STRUCT_NEW) {
        /* (one of another type ends the path that makes it: bx_inst) */
        x->ti = (uint32_t)in->imm;
      }
      if (in->op != I_GLOBAL_SET || bx_kept(x, in->imm)) continue;
      const Global *G = &m->globals[in->imm];
      if (touch[in->imm] != x->fi || exported[in->imm] || G->imported || !vt_is_ref(G->type) ||
          G->init.n != 1 || G->init.ins[0].op != IOP_REF_NULL)
        return "a global that is not its own";
      if (x->nkept == BX_KEPT) return "too many globals";
      Kept *s = &x->kept[x->nkept++];
      s->g = (uint32_t)in->imm;
      const Inst *v = &g->insts[ir_resolve(g, ir_args(g, b->insts[i])[0])];
      s->arr = v->op == I_ARRAY_NEW;
      if (!s->arr) { x->nboxes++; continue; }
      for (uint32_t k = 0; k + 1 < x->nkept; k++)
        if (x->kept[k].arr) return "two arrays";
      const Inst *len = &g->insts[ir_resolve(g, g->argpool[v->args_off])];
      if (v->nargs != 1 || len->op != I_CONST) return "an array of no one length";
      s->ati = (uint32_t)v->imm;
      s->len = (uint32_t)len->imm;
    }
  }
  if (x->ti == UINT32_MAX || !x->nkept) return "keeps no box";
  x->t = &m->types[x->ti];
  if (x->t->kind != CT_STRUCT || x->t->nfields > BX_FIELDS) return "too many fields";
  for (uint32_t j = 0; j < x->t->nfields; j++)
    x->known[j] = !x->t->fields[j].mutable_ || module_field_unwritten(m, x->ti, j);
  return NULL;
}

static bool box_function(Module *m, const OptOpts *o, uint32_t fi, const uint32_t *touch,
                         const uint8_t *exported, uint32_t *work, BoxFn *b) {
  Bx *x = xcalloc(1, sizeof *x);
  x->m = m;
  x->o = o;
  x->fi = fi;
  memset(b, 0, sizeof *b);
  b->fi = fi;
  uint32_t ndone = 0, ntodo = 0;
  const char *why = bx_setup(x, touch, exported);
  if (!why) {
    b->ti = x->ti;
    b->arg = x->at;
    b->fld = xcalloc(x->t->nfields ? x->t->nfields : 1, sizeof(BoxField));
    Wide half = (Wide)1 << (x->at == VT_I64 ? 63 : 31);
    x->todo[0].lo = -half;
    x->todo[0].hi = half - 1;
    ntodo = 1;
  }
  /* the lowest range first */
  while (!why && ntodo) {
    Wide lo = x->todo[--ntodo].lo, hi = x->todo[ntodo].hi;
    memset(&x->r, 0, sizeof x->r);
    x->r.lo = lo;
    x->r.hi = hi;
    bool whole = bx_range(x);
    *work -= x->work < *work ? x->work : *work;
    x->work = 0;
    if (!*work) { why = "too much work"; break; }
    if (whole) {
      x->done[ndone++] = x->r;
    } else if (x->end == X_CUT) {
      if (ndone + ntodo + 2 > BX_RANGES) { why = "too many ranges"; break; }
      x->todo[ntodo].lo = x->cut;
      x->todo[ntodo++].hi = hi;
      x->todo[ntodo].lo = lo;
      x->todo[ntodo++].hi = x->cut - 1;
    } else {
      why = x->why;
    }
  }
  if (!why) why = bx_verdict(x, x->done, ndone, b);
  b->torn = x->torn;
  if (warmc_getenv("WARMC_BOX_DEBUG")) {
    const char *nm = m->funcs[fi].name ? m->funcs[fi].name : m->funcs[fi].sym;
    if (why) fprintf(stderr, "box %s: no: %s\n", nm, why);
    else {
      fprintf(stderr, "box %s: type %u, %lld..%lld trap %u%s, fields", nm, b->ti, (long long)b->lo,
              (long long)b->hi, b->trap, b->truth ? ", of its truth" : "");
      for (uint32_t j = 0; j < x->t->nfields; j++)
        fprintf(stderr, b->fld[j].kind == BOXF_ARG ? " x" : b->fld[j].kind == BOXF_CONST ? " %llu"
                        : b->fld[j].kind == BOXF_GLOBAL ? " g%llu" : " ?", (unsigned long long)b->fld[j].v);
      fprintf(stderr, "\n");
    }
  }
  for (uint32_t k = 0; k < x->nbody; k++) ir_free(x->body[k]);
  xfree(x);
  if (why) { xfree(b->fld); b->fld = NULL; }
  return !why;
}

void box_release(Module *m) {
  for (uint32_t k = 0; k < m->nbox; k++) xfree(m->box[k].fld);
  xfree(m->box);
  xfree(m->box_of);
  m->box = NULL;
  m->box_of = NULL;
  m->nbox = 0;
}

/* The box functions among the n candidates (opt.c fx_scan_direct), given for
   each global the one function that reads or writes it, if there is one */
void box_resolve(Module *m, const OptOpts *o, const uint32_t *cand, uint32_t n, const uint32_t *touch) {
  box_release(m);
  if (!n) return;
  uint8_t *exported = xcalloc(m->nglobals ? m->nglobals : 1, 1);
  for (uint32_t i = 0; i < m->nexports; i++)
    if (m->exports[i].kind == EK_GLOBAL) exported[m->exports[i].index] = 1;
  BoxFn *box = xmalloc(n * sizeof *box);
  uint32_t nbox = 0, work = BX_WORK;
  for (uint32_t k = 0; k < n && work; k++)
    if (box_function(m, o, cand[k], touch, exported, &work, &box[nbox])) nbox++;
  xfree(exported);
  g_stats.box_fns += nbox;
  if (!nbox) { xfree(box); return; }
  m->box = box;
  m->nbox = nbox;
  m->box_of = xmalloc(m->nfuncs * sizeof(uint32_t));
  memset(m->box_of, 0xff, m->nfuncs * sizeof(uint32_t));
  for (uint32_t k = 0; k < nbox; k++) m->box_of[box[k].fi] = k;
}

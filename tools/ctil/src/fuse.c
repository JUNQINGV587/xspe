/* fuse.c - DAG fusion cover, range analysis, and demanded-bit analysis
 * (port of ucas src/fuse.c).
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Implements:
 *  - ctil_fg_ranges: sound interval propagation with machine-width wrapping;
 *  - ctil_fg_demanded: backward demanded-bit mask propagation (#45);
 *  - ctil_fg_cover: exact DP cover over a DAG split into trees at shared and
 *    pinned nodes, supporting source modifiers, result modifiers, width-guarded
 *    pattern fusions (via proved range or demanded bits + low-bit closure),
 *    shift-as-mul/div matching, commutativity, and k-feasible LUT cuts;
 *  - ctil_fg_cover_path: critical path latency over the covered DAG.
 */
#include "fuse.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#ifndef CTIL_FUSE_STANDALONE
#include "lisp.h"

/* Each primitive's arguments, and its definition, as every ctil source spells them (mca.c) */
#define A0 car(args)
#define A1 car(cdr(args))
#define A2 car(cdr(cdr(args)))
#define A3 car(cdr(cdr(cdr(args))))
#define A4 car(cdr(cdr(cdr(cdr(args)))))
#define A5 car(cdr(cdr(cdr(cdr(cdr(args))))))
#define A6 car(cdr(cdr(cdr(cdr(cdr(cdr(args)))))))
#define DEF(name) static L name(L args, L form)
#endif

static void *fuse_malloc(size_t sz)
{
	void *p = malloc(sz ? sz : 1);
	if (!p) {
#ifndef CTIL_FUSE_STANDALONE
		ctil_error(ABSENT, "fuse: out of memory");
#else
		abort();
#endif
	}
	return p;
}

static void *fuse_calloc(size_t n, size_t sz)
{
	void *p = calloc(n ? n : 1, sz ? sz : 1);
	if (!p) {
#ifndef CTIL_FUSE_STANDALONE
		ctil_error(ABSENT, "fuse: out of memory");
#else
		abort();
#endif
	}
	return p;
}

static int fop_arity(uint8_t op)
{
	switch (op) {
	case FOP_NEG:
	case FOP_NOT:
	case FOP_WRAP:
		return 1;
	case FOP_ADD:
	case FOP_SUB:
	case FOP_MUL:
	case FOP_DIV:
	case FOP_MOD:
	case FOP_AND:
	case FOP_OR:
	case FOP_XOR:
	case FOP_SHL:
	case FOP_SHR:
	case FOP_MIN:
	case FOP_MAX:
		return 2;
	case FOP_SEL:
		return 3;
	default:
		return 0;
	}
}

static int fop_comm(uint8_t op)
{
	return op == FOP_ADD || op == FOP_MUL || op == FOP_AND || op == FOP_OR ||
	       op == FOP_XOR || op == FOP_MIN || op == FOP_MAX;
}

void ctil_fg_init(struct ctil_fgraph *g, int n)
{
	int alloc = n > 0 ? n : 1;
	memset(g, 0, sizeof *g);
	g->n = n;
	g->op = fuse_calloc((size_t)alloc, 1);
	g->fp = fuse_calloc((size_t)alloc, 1);
	g->f64 = fuse_calloc((size_t)alloc, 1);
	g->isk = fuse_calloc((size_t)alloc, 1);
	g->uns = fuse_calloc((size_t)alloc, 1);
	g->isbool = fuse_calloc((size_t)alloc, 1);
	g->nocontract = fuse_calloc((size_t)alloc, 1);
	g->pinned = fuse_calloc((size_t)alloc, 1);
	g->islane = fuse_calloc((size_t)alloc, 1);
	g->kv = fuse_calloc((size_t)alloc, sizeof *g->kv);
	g->kr = fuse_calloc((size_t)alloc, sizeof *g->kr);
	g->arg = fuse_malloc((size_t)alloc * sizeof *g->arg);
	memset(g->arg, 0xff, (size_t)alloc * sizeof *g->arg);
	g->uses = fuse_calloc((size_t)alloc, sizeof *g->uses);
	g->own = fuse_calloc((size_t)alloc, sizeof *g->own);
	g->own0 = fuse_calloc((size_t)alloc, sizeof *g->own0);
	g->cls = fuse_malloc((size_t)alloc * sizeof *g->cls);
	memset(g->cls, 0xff, (size_t)alloc * sizeof *g->cls);
	g->eff = fuse_calloc((size_t)alloc, sizeof *g->eff);
	g->fz = fuse_malloc((size_t)alloc * sizeof *g->fz);
	memset(g->fz, 0xff, (size_t)alloc * sizeof *g->fz);
	g->by = fuse_malloc((size_t)alloc * sizeof *g->by);
	memset(g->by, 0xff, (size_t)alloc * sizeof *g->by);
	g->wrap_w = fuse_calloc((size_t)alloc, sizeof *g->wrap_w);
}

void ctil_fg_free(struct ctil_fgraph *g)
{
	free(g->op);
	free(g->fp);
	free(g->f64);
	free(g->isk);
	free(g->uns);
	free(g->isbool);
	free(g->nocontract);
	free(g->pinned);
	free(g->islane);
	free(g->kv);
	free(g->kr);
	free(g->arg);
	free(g->uses);
	free(g->own);
	free(g->own0);
	free(g->cls);
	free(g->eff);
	free(g->fz);
	free(g->by);
	free(g->lo);
	free(g->hi);
	free(g->ranged);
	free(g->dem);
	free(g->known0);
	free(g->known1);
	free(g->wrap_w);
	memset(g, 0, sizeof *g);
}

/* ---- range propagation (matches ucas/src/fuse.c:node_range & fg_ranges) ---- */

static int bits_for_u64(uint64_t v)
{
	int b = 0;
	while (v) {
		v >>= 1;
		b++;
	}
	return b;
}

static int mul_fits(int64_t a, int64_t b, int64_t *r)
{
	const int64_t lim = 1LL << 31;
	if (a <= -lim || a >= lim || b <= -lim || b >= lim)
		return 0;
	*r = a * b;
	return 1;
}

static int node_range(const struct ctil_fgraph *g, int op, int a, int b, int c,
                      int wrap_w, int64_t *plo, int64_t *phi)
{
	const int64_t big = 1LL << 61;
	int ra = a >= 0 && g->ranged[a], rb = b >= 0 && g->ranged[b], ok = 0, j;
	int64_t lo = 0, hi = 0, x[4];

	switch (op) {
	case FOP_ADD:
		ok = ra && rb;
		lo = ok ? g->lo[a] + g->lo[b] : 0;
		hi = ok ? g->hi[a] + g->hi[b] : 0;
		break;
	case FOP_SUB:
		ok = ra && rb;
		lo = ok ? g->lo[a] - g->hi[b] : 0;
		hi = ok ? g->hi[a] - g->lo[b] : 0;
		break;
	case FOP_NEG:
		ok = ra && g->lo[a] > -big && g->hi[a] < big;
		lo = ok ? -g->hi[a] : 0;
		hi = ok ? -g->lo[a] : 0;
		break;
	case FOP_MUL:
		ok = ra && rb && mul_fits(g->lo[a], g->lo[b], &x[0]) &&
		     mul_fits(g->lo[a], g->hi[b], &x[1]) &&
		     mul_fits(g->hi[a], g->lo[b], &x[2]) &&
		     mul_fits(g->hi[a], g->hi[b], &x[3]);
		if (ok) {
			lo = hi = x[0];
			for (j = 1; j < 4; j++) {
				if (x[j] < lo) lo = x[j];
				if (x[j] > hi) hi = x[j];
			}
		}
		break;
	case FOP_AND:
		if (ra && g->lo[a] >= 0 && rb && g->lo[b] >= 0) {
			ok = 1;
			hi = g->hi[a] < g->hi[b] ? g->hi[a] : g->hi[b];
		} else if (ra && g->lo[a] >= 0) {
			ok = 1;
			hi = g->hi[a];
		} else if (rb && g->lo[b] >= 0) {
			ok = 1;
			hi = g->hi[b];
		}
		break;
	case FOP_OR:
	case FOP_XOR:
		if (ra && rb && g->lo[a] >= 0 && g->lo[b] >= 0) {
			int64_t m = g->hi[a] > g->hi[b] ? g->hi[a] : g->hi[b];
			int bb = bits_for_u64((uint64_t)m);
			ok = bb < 62;
			hi = ok ? (1LL << bb) - 1 : 0;
		}
		break;
	case FOP_SHR:
		if (ra && rb && g->lo[a] >= 0 && g->lo[b] >= 0 && g->hi[b] < 63) {
			ok = 1;
			lo = g->lo[a] >> g->hi[b];
			hi = g->hi[a] >> g->lo[b];
		}
		break;
	case FOP_SHL:
		if (ra && rb && g->lo[a] >= 0 && g->lo[b] >= 0 &&
		    g->hi[b] < 61 && g->hi[a] < (big >> g->hi[b])) {
			ok = 1;
			lo = g->lo[a] << g->lo[b];
			hi = g->hi[a] << g->hi[b];
		}
		break;
	case FOP_DIV:
		if (ra && rb && g->lo[a] >= 0 && g->lo[b] > 0) {
			ok = 1;
			lo = g->lo[a] / g->hi[b];
			hi = g->hi[a] / g->lo[b];
		}
		break;
	case FOP_MOD:
		if (ra && rb && g->lo[a] >= 0 && g->lo[b] > 0) {
			ok = 1;
			hi = g->hi[a] < g->hi[b] - 1 ? g->hi[a] : g->hi[b] - 1;
		}
		break;
	case FOP_MIN:
	case FOP_MAX:
		if (ra && rb) {
			ok = 1;
			if (op == FOP_MIN) {
				lo = g->lo[a] < g->lo[b] ? g->lo[a] : g->lo[b];
				hi = g->hi[a] < g->hi[b] ? g->hi[a] : g->hi[b];
			} else {
				lo = g->lo[a] > g->lo[b] ? g->lo[a] : g->lo[b];
				hi = g->hi[a] > g->hi[b] ? g->hi[a] : g->hi[b];
			}
		}
		break;
	case FOP_SEL:
		if (rb && c >= 0 && g->ranged[c]) {
			ok = 1;
			lo = g->lo[b] < g->lo[c] ? g->lo[b] : g->lo[c];
			hi = g->hi[b] > g->hi[c] ? g->hi[b] : g->hi[c];
		}
		break;
	case FOP_WRAP:
		if (wrap_w > 0 && wrap_w < 62) {
			int64_t wmax = (1LL << wrap_w) - 1;
			ok = 1;
			if (ra && g->lo[a] >= 0 && g->hi[a] <= wmax) {
				lo = g->lo[a];
				hi = g->hi[a];
			} else {
				lo = 0;
				hi = wmax;
			}
		}
		break;
	}
	*plo = lo;
	*phi = hi;
	return ok;
}

void ctil_fg_ranges(struct ctil_fgraph *g, const int64_t *tlo, const int64_t *thi)
{
	int i, alloc = g->n > 0 ? g->n : 1;

	free(g->lo);
	free(g->hi);
	free(g->ranged);
	g->lo = fuse_calloc((size_t)alloc, sizeof *g->lo);
	g->hi = fuse_calloc((size_t)alloc, sizeof *g->hi);
	g->ranged = fuse_calloc((size_t)alloc, 1);

	for (i = 0; i < g->n; i++) {
		int64_t lo = 0, hi = 0;
		int ok = 0;

		if (tlo[i] > thi[i])
			continue;
		if (g->isk[i]) {
			lo = g->kv[i];
			/* signed negative constant stored as unsigned bit pattern */
			if (lo > thi[i] && tlo[i] < 0)
				lo -= thi[i] - tlo[i] + 1;
			ok = lo >= tlo[i] && lo <= thi[i];
			hi = lo;
		} else if (g->op[i] == FOP_VAR || g->op[i] == FOP_NONE) {
			ok = 1;
			lo = tlo[i];
			hi = thi[i];
		} else {
			ok = node_range(g, g->op[i], g->arg[i][0], g->arg[i][1],
			                g->arg[i][2], g->wrap_w[i], &lo, &hi);
		}
		if (!ok || lo < tlo[i] || hi > thi[i]) {
			lo = tlo[i];
			hi = thi[i];
		}
		g->lo[i] = lo;
		g->hi[i] = hi;
		g->ranged[i] = 1;
	}
}

/* ---- demanded-bit analysis (exact port of ucas/src/fuse.c:fg_demanded) ---- */

static uint64_t lowmask(uint64_t d)
{
	int b = 63;
	if (!d)
		return 0;
	while (!(d >> b & 1))
		b--;
	return b == 63 ? ~0ULL : (2ULL << b) - 1;
}

void ctil_fg_demanded(struct ctil_fgraph *g, const int *width)
{
	int i, k, alloc = g->n > 0 ? g->n : 1;
	uint64_t *full = fuse_calloc((size_t)alloc, sizeof *full);

	free(g->dem);
	g->dem = fuse_calloc((size_t)alloc, sizeof *g->dem);

	for (i = 0; i < g->n; i++) {
		int w = width[i];
		full[i] = w <= 0 ? 0 : w >= 64 ? ~0ULL : (1ULL << w) - 1ULL;
		if (g->pinned[i] || g->uses[i] == 0 || g->op[i] == FOP_NONE)
			g->dem[i] = full[i];
	}
	for (i = 0; i < g->n; i++)
		if (g->op[i] == FOP_NONE && !g->isk[i])
			for (k = 0; k < 3; k++)
				if (g->arg[i][k] >= 0)
					g->dem[g->arg[i][k]] = full[g->arg[i][k]];

	for (i = g->n - 1; i >= 0; i--) {
		int a = g->arg[i][0], b = g->arg[i][1];
		uint64_t D = g->dem[i] & full[i], m;
		int sh;

		if (g->isk[i] || g->op[i] == FOP_NONE || !full[i])
			continue;
		switch (g->op[i]) {
		case FOP_ADD:
		case FOP_SUB:
		case FOP_MUL:
		case FOP_NEG:
			m = lowmask(D);
			if (a >= 0) g->dem[a] |= m;
			if (b >= 0) g->dem[b] |= m;
			break;
		case FOP_AND:
			if (b >= 0 && g->isk[b])
				g->dem[a] |= D & (uint64_t)g->kv[b];
			else if (a >= 0 && g->isk[a])
				g->dem[b] |= D & (uint64_t)g->kv[a];
			else {
				if (a >= 0) g->dem[a] |= D;
				if (b >= 0) g->dem[b] |= D;
			}
			break;
		case FOP_OR:
			if (b >= 0 && g->isk[b])
				g->dem[a] |= D & ~(uint64_t)g->kv[b];
			else if (a >= 0 && g->isk[a])
				g->dem[b] |= D & ~(uint64_t)g->kv[a];
			else {
				if (a >= 0) g->dem[a] |= D;
				if (b >= 0) g->dem[b] |= D;
			}
			break;
		case FOP_XOR:
		case FOP_NOT:
			if (a >= 0) g->dem[a] |= D;
			if (b >= 0) g->dem[b] |= D;
			break;
		case FOP_SHL:
			sh = b >= 0 && g->isk[b] && g->kv[b] >= 0 && g->kv[b] < width[i]
			     ? (int)g->kv[b] : -1;
			if (a >= 0)
				g->dem[a] |= sh >= 0 ? D >> sh : lowmask(D);
			if (b >= 0)
				g->dem[b] = full[b];
			break;
		case FOP_SHR:
			sh = b >= 0 && g->isk[b] && g->kv[b] > 0 && g->kv[b] < width[i]
			     ? (int)g->kv[b] : -1;
			if (a >= 0)
				g->dem[a] |= sh < 0 ? full[a]
				    : ((D << sh) & full[a]) |
				      (D >> (width[i] - sh) ? 1ULL << (width[a] - 1) : 0ULL);
			if (b >= 0)
				g->dem[b] = full[b];
			break;
		case FOP_WRAP:
			if (a >= 0) {
				int ww = g->wrap_w[i];
				uint64_t wm = (ww <= 0 || ww >= 64) ? ~0ULL : (1ULL << ww) - 1ULL;
				g->dem[a] |= D & wm;
			}
			break;
		default:
			for (k = 0; k < 3; k++)
				if (g->arg[i][k] >= 0)
					g->dem[g->arg[i][k]] = full[g->arg[i][k]];
			break;
		}
	}
	free(full);
}

/* ---- forward known-bits analysis & block-level contract propagation ---- */

static uint64_t fuse_wmask(int w)
{
	return w <= 0 ? 0ULL : w >= 64 ? ~0ULL : (1ULL << w) - 1ULL;
}

static int fuse_ctz_u64(uint64_t x, int w)
{
	int n = 0;
	if (w <= 0)
		return 0;
	if (w > 64)
		w = 64;
	while (n < w && !(x & 1ULL)) {
		x >>= 1;
		n++;
	}
	return n;
}

void ctil_fg_known_bits(struct ctil_fgraph *g, const int *width,
                        const uint64_t *in_k0, const uint64_t *in_k1)
{
	int i, alloc = g->n > 0 ? g->n : 1;

	free(g->known0);
	free(g->known1);
	g->known0 = fuse_calloc((size_t)alloc, sizeof *g->known0);
	g->known1 = fuse_calloc((size_t)alloc, sizeof *g->known1);

	for (i = 0; i < g->n; i++) {
		int w = width[i];
		uint64_t fm = fuse_wmask(w);
		uint64_t k0 = 0ULL, k1 = 0ULL;
		int a = g->arg[i][0], b = g->arg[i][1], c = g->arg[i][2];
		uint64_t k0a = (a >= 0 && a < i) ? g->known0[a] : 0ULL;
		uint64_t k1a = (a >= 0 && a < i) ? g->known1[a] : 0ULL;
		uint64_t k0b = (b >= 0 && b < i) ? g->known0[b] : 0ULL;
		uint64_t k1b = (b >= 0 && b < i) ? g->known1[b] : 0ULL;
		uint64_t k0c = (c >= 0 && c < i) ? g->known0[c] : 0ULL;
		uint64_t k1c = (c >= 0 && c < i) ? g->known1[c] : 0ULL;

		if (!fm)
			continue;

		switch (g->op[i]) {
		case FOP_CONST: {
			uint64_t v = (uint64_t)g->kv[i] & fm;
			k1 = v;
			k0 = (~v) & fm;
			break;
		}
		case FOP_NOT:
			if (a >= 0 && a < i) {
				k0 = k1a & fm;
				k1 = k0a & fm;
			}
			break;
		case FOP_AND:
			if (a >= 0 && a < i && b >= 0 && b < i) {
				k0 = (k0a | k0b) & fm;
				k1 = (k1a & k1b) & fm;
			}
			break;
		case FOP_OR:
			if (a >= 0 && a < i && b >= 0 && b < i) {
				k0 = (k0a & k0b) & fm;
				k1 = (k1a | k1b) & fm;
			}
			break;
		case FOP_XOR:
			if (a >= 0 && a < i && b >= 0 && b < i) {
				k0 = ((k0a & k0b) | (k1a & k1b)) & fm;
				k1 = ((k0a & k1b) | (k1a & k0b)) & fm;
			}
			break;
		case FOP_WRAP:
			if (a >= 0 && a < i) {
				uint64_t wm = fuse_wmask(g->wrap_w[i]);
				k0 = ((k0a & wm) | (~wm)) & fm;
				k1 = (k1a & wm) & fm;
			}
			break;
		case FOP_SHL:
			if (a >= 0 && a < i && b >= 0 && b < i && g->isk[b] &&
			    g->kv[b] >= 0 && g->kv[b] < w) {
				int sh = (int)g->kv[b];
				uint64_t low = sh == 0 ? 0ULL : (1ULL << sh) - 1ULL;
				k0 = ((k0a << sh) | low) & fm;
				k1 = (k1a << sh) & fm;
			}
			break;
		case FOP_SHR:
			if (a >= 0 && a < i && b >= 0 && b < i && g->isk[b] &&
			    g->kv[b] >= 0 && g->kv[b] < w && width[a] == w) {
				int sh = (int)g->kv[b];
				uint64_t high = sh == 0 ? 0ULL : (fm & ~(fm >> sh));
				k0 = ((k0a >> sh) | high) & fm;
				k1 = (k1a >> sh) & fm;
			}
			break;
		case FOP_ADD:
			if (a >= 0 && a < i && b >= 0 && b < i) {
				uint64_t min_a = k1a & fm, max_a = (~k0a) & fm;
				uint64_t min_b = k1b & fm, max_b = (~k0b) & fm;
				uint64_t sum_min = (min_a + min_b) & fm;
				uint64_t sum_max = (max_a + max_b) & fm;
				uint64_t c_min = (sum_min ^ min_a ^ min_b) & fm;
				uint64_t c_max = (sum_max ^ max_a ^ max_b) & fm;
				uint64_t known = (k0a | k1a) & (k0b | k1b) & ~(c_min ^ c_max) & fm;
				k1 = known & sum_min;
				k0 = known & (~sum_min) & fm;
			}
			break;
		case FOP_SUB:
			if (a >= 0 && a < i && b >= 0 && b < i) {
				uint64_t min_a = k1a & fm, max_a = (~k0a) & fm;
				uint64_t min_bi = k0b & fm, max_bi = (~k1b) & fm;
				uint64_t sum_min = (min_a + min_bi + 1ULL) & fm;
				uint64_t sum_max = (max_a + max_bi + 1ULL) & fm;
				uint64_t c_min = (sum_min ^ min_a ^ min_bi) & fm;
				uint64_t c_max = (sum_max ^ max_a ^ max_bi) & fm;
				uint64_t known = (k0a | k1a) & (k0b | k1b) & ~(c_min ^ c_max) & fm;
				k1 = known & sum_min;
				k0 = known & (~sum_min) & fm;
			}
			break;
		case FOP_NEG:
			if (a >= 0 && a < i) {
				uint64_t min_ai = k0a & fm, max_ai = (~k1a) & fm;
				uint64_t sum_min = (min_ai + 1ULL) & fm;
				uint64_t sum_max = (max_ai + 1ULL) & fm;
				uint64_t c_min = (sum_min ^ min_ai) & fm;
				uint64_t c_max = (sum_max ^ max_ai) & fm;
				uint64_t known = (k0a | k1a) & ~(c_min ^ c_max) & fm;
				k1 = known & sum_min;
				k0 = known & (~sum_min) & fm;
			}
			break;
		case FOP_MUL:
			if (a >= 0 && a < i && b >= 0 && b < i) {
				if (((k0a | k1a) & fm) == fm && ((k0b | k1b) & fm) == fm) {
					uint64_t prod = ((k1a & fm) * (k1b & fm)) & fm;
					k1 = prod;
					k0 = (~prod) & fm;
				} else {
					int tza = fuse_ctz_u64((~k0a) & fm, w);
					int tzb = fuse_ctz_u64((~k0b) & fm, w);
					int tz = tza + tzb;
					if (tz > w)
						tz = w;
					k0 = fuse_wmask(tz) & fm;
					if ((k1a & 1ULL) && (k1b & 1ULL))
						k1 = 1ULL & fm;
				}
			}
			break;
		case FOP_SEL:
			if (b >= 0 && b < i && c >= 0 && c < i) {
				uint64_t fma = (a >= 0 && a < i) ? fuse_wmask(width[a]) : 0ULL;
				if (a >= 0 && a < i && fma && (k0a & fma) == fma) {
					k0 = k0c & fm;
					k1 = k1c & fm;
				} else if (a >= 0 && a < i && (k1a & fma) != 0ULL) {
					k0 = k0b & fm;
					k1 = k1b & fm;
				} else {
					k0 = (k0b & k0c) & fm;
					k1 = (k1b & k1c) & fm;
				}
			}
			break;
		default:
			break;
		}

		/* Cross-tighten from proved non-negative interval bounds if available. */
		if (g->ranged && g->ranged[i] && g->lo[i] >= 0 && g->hi[i] >= g->lo[i]) {
			if (g->lo[i] == g->hi[i]) {
				uint64_t v = (uint64_t)g->lo[i] & fm;
				k1 = v;
				k0 = (~v) & fm;
			} else {
				int hb = bits_for_u64((uint64_t)g->hi[i]);
				uint64_t hm = fuse_wmask(hb);
				k0 |= (~hm) & fm;
			}
		}

		/* Merge incoming known-bit contracts without violating known0 & known1 == 0. */
		if (in_k0 || in_k1) {
			uint64_t ek0 = in_k0 ? (in_k0[i] & fm) : 0ULL;
			uint64_t ek1 = in_k1 ? (in_k1[i] & fm) : 0ULL;
			uint64_t bad = ek0 & ek1;
			ek0 &= ~bad;
			ek1 &= ~bad;
			k0 |= ek0 & ~k1;
			k1 |= ek1 & ~k0;
		}
		{
			uint64_t bad = k0 & k1;
			k0 &= ~bad;
			k1 &= ~bad;
		}
		g->known0[i] = k0 & fm;
		g->known1[i] = k1 & fm;
	}
}

void ctil_fg_block_contracts(struct ctil_fgraph *g, const int *width,
                             const int64_t *tlo, const int64_t *thi,
                             const uint64_t *in_k0, const uint64_t *in_k1,
                             const uint64_t *root_dem)
{
	int i, k, alloc = g->n > 0 ? g->n : 1;
	uint64_t *full = fuse_calloc((size_t)alloc, sizeof *full);

	if (tlo && thi)
		ctil_fg_ranges(g, tlo, thi);
	ctil_fg_known_bits(g, width, in_k0, in_k1);

	/* Tighten non-negative ranges from proved known0/known1. */
	if (g->ranged) {
		for (i = 0; i < g->n; i++) {
			if (g->ranged[i] && g->lo[i] >= 0 && width[i] > 0 && width[i] < 63) {
				uint64_t fm = fuse_wmask(width[i]);
				int64_t kmin = (int64_t)(g->known1[i] & fm);
				int64_t kmax = (int64_t)((~g->known0[i]) & fm);
				if (kmin <= kmax) {
					if (kmin > g->lo[i] && kmin <= g->hi[i])
						g->lo[i] = kmin;
					if (kmax < g->hi[i] && kmax >= g->lo[i])
						g->hi[i] = kmax;
				}
			}
		}
	}

	/* Backward demanded-bit propagation with optional per-root contracts and
	 * sound known-bit pruning for AND/OR/SEL. */
	free(g->dem);
	g->dem = fuse_calloc((size_t)alloc, sizeof *g->dem);

	for (i = 0; i < g->n; i++) {
		full[i] = fuse_wmask(width[i]);
		if (g->pinned[i] || g->uses[i] == 0 || g->op[i] == FOP_NONE)
			g->dem[i] = root_dem ? (root_dem[i] & full[i]) : full[i];
	}
	for (i = 0; i < g->n; i++) {
		if (g->op[i] == FOP_NONE && !g->isk[i] && g->dem[i] != 0ULL) {
			for (k = 0; k < 3; k++)
				if (g->arg[i][k] >= 0)
					g->dem[g->arg[i][k]] = full[g->arg[i][k]];
		}
	}

	for (i = g->n - 1; i >= 0; i--) {
		int a = g->arg[i][0], b = g->arg[i][1], c = g->arg[i][2];
		uint64_t D = g->dem[i] & full[i], m;
		int sh;

		if (g->isk[i] || g->op[i] == FOP_NONE || !full[i] || D == 0ULL)
			continue;
		switch (g->op[i]) {
		case FOP_ADD:
		case FOP_SUB:
		case FOP_MUL:
		case FOP_NEG:
			m = lowmask(D);
			if (a >= 0) g->dem[a] |= m;
			if (b >= 0) g->dem[b] |= m;
			break;
		case FOP_AND:
			if (a >= 0 && b >= 0) {
				uint64_t k0a = a < i ? g->known0[a] : 0ULL;
				uint64_t k0b = b < i ? g->known0[b] : 0ULL;
				/* Sound asymmetric rule when both sides zero a bit: drop
				 * demand on a, preserve demand on b so both masks are not
				 * deleted simultaneously. */
				g->dem[a] |= D & ~k0b;
				g->dem[b] |= D & (~k0a | k0b);
			} else {
				if (a >= 0) g->dem[a] |= D;
				if (b >= 0) g->dem[b] |= D;
			}
			break;
		case FOP_OR:
			if (a >= 0 && b >= 0) {
				uint64_t k1a = a < i ? g->known1[a] : 0ULL;
				uint64_t k1b = b < i ? g->known1[b] : 0ULL;
				g->dem[a] |= D & ~k1b;
				g->dem[b] |= D & (~k1a | k1b);
			} else {
				if (a >= 0) g->dem[a] |= D;
				if (b >= 0) g->dem[b] |= D;
			}
			break;
		case FOP_XOR:
		case FOP_NOT:
			if (a >= 0) g->dem[a] |= D;
			if (b >= 0) g->dem[b] |= D;
			break;
		case FOP_SHL:
			sh = b >= 0 && g->isk[b] && g->kv[b] >= 0 && g->kv[b] < width[i]
			     ? (int)g->kv[b] : -1;
			if (a >= 0)
				g->dem[a] |= sh >= 0 ? D >> sh : lowmask(D);
			if (b >= 0)
				g->dem[b] = full[b];
			break;
		case FOP_SHR:
			sh = b >= 0 && g->isk[b] && g->kv[b] > 0 && g->kv[b] < width[i]
			     ? (int)g->kv[b] : -1;
			if (a >= 0)
				g->dem[a] |= sh < 0 ? full[a]
				    : ((D << sh) & full[a]) |
				      (D >> (width[i] - sh) ? 1ULL << (width[a] - 1) : 0ULL);
			if (b >= 0)
				g->dem[b] = full[b];
			break;
		case FOP_WRAP:
			if (a >= 0) {
				uint64_t wm = fuse_wmask(g->wrap_w[i]);
				g->dem[a] |= D & wm;
			}
			break;
		case FOP_SEL:
			if (a >= 0)
				g->dem[a] |= full[a];
			if (a >= 0 && a < i && full[a] && (g->known0[a] & full[a]) == full[a]) {
				if (c >= 0) g->dem[c] |= D;
			} else if (a >= 0 && a < i && (g->known1[a] & full[a]) != 0ULL) {
				if (b >= 0) g->dem[b] |= D;
			} else {
				if (b >= 0) g->dem[b] |= D;
				if (c >= 0) g->dem[c] |= D;
			}
			break;
		default:
			for (k = 0; k < 3; k++)
				if (g->arg[i][k] >= 0)
					g->dem[g->arg[i][k]] = full[g->arg[i][k]];
			break;
		}
	}
	free(full);
}

/* ---- fusion pattern matching ---- */

struct mst {
	int bind[CTIL_FUSE_MAXP];
	int inter[32], ninter;
};

static void mst_init(struct mst *s)
{
	int k;
	for (k = 0; k < CTIL_FUSE_MAXP; k++)
		s->bind[k] = -1;
	s->ninter = 0;
}

static int inner_ok(const struct ctil_fgraph *g, int i)
{
	return g->uses[i] == 1 && !g->pinned[i];
}

static int is_logic(const struct ctil_fgraph *g, int i)
{
	uint8_t op = g->op[i];
	return !g->fp[i] && !g->isbool[i] &&
	       (op == FOP_AND || op == FOP_OR || op == FOP_XOR || op == FOP_NOT);
}

static int log2k(int64_t v)
{
	int k = 0;
	if (v <= 0 || (v & (v - 1)))
		return -1;
	while (v > 1) {
		v >>= 1;
		k++;
	}
	return k;
}

static int pat_lowclosed(const struct ctil_fpat_node *pat, int p)
{
	switch (pat[p].op) {
	case FOP_VAR:
	case FOP_CONST:
		return 1;
	case FOP_ADD:
	case FOP_SUB:
	case FOP_MUL:
	case FOP_AND:
	case FOP_OR:
	case FOP_XOR:
		return pat_lowclosed(pat, pat[p].a[0]) && pat_lowclosed(pat, pat[p].a[1]);
	case FOP_NEG:
	case FOP_NOT:
		return pat_lowclosed(pat, pat[p].a[0]);
	case FOP_SHL:
		return pat[pat[p].a[1]].op == FOP_CONST && pat_lowclosed(pat, pat[p].a[0]);
	default:
		return 0;
	}
}

static int fmatch(const struct ctil_fgraph *g, const struct ctil_fusion *f,
                  int p, int i, int root, struct mst *s);

static int match_amount(const struct ctil_fusion *f, int p, int kn, int e, struct mst *s)
{
	const struct ctil_fpat_node *pn = &f->pat[p];
	if (pn->op == FOP_CONST)
		return pn->ki == e;
	if (pn->op == FOP_VAR &&
	    (f->pkind[pn->a[0]] == CFP_CONST || f->pkind[pn->a[0]] == CFP_ANY)) {
		int sl = pn->a[0];
		if (s->bind[sl] >= 0)
			return s->bind[sl] == kn;
		s->bind[sl] = kn;
		return 1;
	}
	return 0;
}

static int fmatch_args(const struct ctil_fgraph *g, const struct ctil_fusion *f,
                       int p, int i, int root, struct mst *s, int swap)
{
	const struct ctil_fpat_node *pn = &f->pat[p];
	int ga[3] = {g->arg[i][0], g->arg[i][1], g->arg[i][2]};
	int ar = fop_arity(pn->op), k;

	if (swap) {
		int t = ga[0];
		ga[0] = ga[1];
		ga[1] = t;
	}
	for (k = 0; k < ar && k < 3; k++)
		if (ga[k] < 0 || pn->a[k] < 0 || !fmatch(g, f, pn->a[k], ga[k], root, s))
			return 0;
	return 1;
}

static int fmatch(const struct ctil_fgraph *g, const struct ctil_fusion *f,
                  int p, int i, int root, struct mst *s)
{
	const struct ctil_fpat_node *pn = &f->pat[p];
	uint8_t op = pn->op;

	if (op == FOP_VAR) {
		int sl = pn->a[0];
		if (sl < 0 || sl >= f->np)
			return 0;
		switch (f->pkind[sl]) {
		case CFP_INT:
			if (g->fp[i] || g->isbool[i])
				return 0;
			if (f->pbits[sl]) {
				int64_t top = 1LL << (f->pbits[sl] - f->psgn[sl]);
				if ((!g->ranged || !g->ranged[i] || g->hi[i] >= top ||
				     g->lo[i] < (f->psgn[sl] ? -top : 0)) &&
				    (f->psgn[sl] || !g->dem || (g->dem[root] >> f->pbits[sl]) ||
				     !pat_lowclosed(f->pat, f->pat_root)))
					return 0;
			}
			break;
		case CFP_FLOAT:
			if (!g->fp[i])
				return 0;
			break;
		case CFP_CONST:
			if (!g->isk[i])
				return 0;
			if (f->pbits[sl] && (g->fp[i] || g->kv[i] < 0 ||
			    g->kv[i] >= (1LL << f->pbits[sl])))
				return 0;
			break;
		case CFP_LANE:
			if (!g->islane[i])
				return 0;
			break;
		default:
			break;
		}
		if (s->bind[sl] >= 0)
			return s->bind[sl] == i;
		s->bind[sl] = i;
		return 1;
	}
	if (op == FOP_CONST) {
		if (!g->isk[i])
			return 0;
		return pn->fp ? (g->fp[i] && g->kr[i] == pn->kr)
		              : (!g->fp[i] && g->kv[i] == pn->ki);
	}
	if (g->isk[i] || (i != root && !inner_ok(g, i)))
		return 0;
	if ((g->fp[i] != 0) != (pn->fp != 0) || (g->isbool[i] != 0) != (pn->isbool != 0))
		return 0;
	if (f->contract && g->nocontract[i])
		return 0;
	if (i != root) {
		if (s->ninter == 32)
			return 0;
		s->inter[s->ninter++] = i;
	}
	if (g->op[i] != op) {
		int j, e;
		if ((op == FOP_SHL && g->op[i] == FOP_MUL && !g->fp[i]) ||
		    (op == FOP_SHR && g->op[i] == FOP_DIV && g->uns[i])) {
			for (j = (op == FOP_SHL ? 0 : 1); j < 2; j++) {
				int kn = g->arg[i][j], xn = g->arg[i][1 - j];
				struct mst save = *s;
				if (kn < 0 || xn < 0 || !g->isk[kn] || (e = log2k(g->kv[kn])) < 0)
					continue;
				if (fmatch(g, f, pn->a[0], xn, root, s) &&
				    match_amount(f, pn->a[1], kn, e, s))
					return 1;
				*s = save;
			}
		}
		return 0;
	}
	{
		struct mst save = *s;
		if (fmatch_args(g, f, p, i, root, s, 0))
			return 1;
		*s = save;
		if (fop_comm(op) && fop_arity(op) == 2 &&
		    fmatch_args(g, f, p, i, root, s, 1))
			return 1;
		*s = save;
	}
	return 0;
}

/* ---- k-feasible LUT cuts ---- */

struct cut {
	int n;
	int l[6];
};

static int cut_merge(const struct cut *a, const struct cut *b, int k, struct cut *r)
{
	int i, j;
	*r = *a;
	for (j = 0; j < b->n; j++) {
		for (i = 0; i < r->n && r->l[i] != b->l[j]; i++)
			;
		if (i == r->n) {
			if (r->n == k)
				return 0;
			r->l[r->n++] = b->l[j];
		}
	}
	return 1;
}

static int cut_same(const struct cut *a, const struct cut *b)
{
	int i, j;
	if (a->n != b->n)
		return 0;
	for (i = 0; i < a->n; i++) {
		for (j = 0; j < b->n && b->l[j] != a->l[i]; j++)
			;
		if (j == b->n)
			return 0;
	}
	return 1;
}

static int cut_cone(const struct ctil_fgraph *g, int root, const struct cut *c,
                    int *out, int max)
{
	int st[64], sp = 0, n = 0, i, k, x;

	st[sp++] = root;
	while (sp) {
		x = st[--sp];
		for (k = 0; k < c->n; k++)
			if (c->l[k] == x)
				break;
		if (k < c->n)
			continue;
		for (i = 0; i < n; i++)
			if (out[i] == x)
				break;
		if (i < n)
			continue;
		if (n == max)
			return -1;
		out[n++] = x;
		for (k = 0; k < 3; k++)
			if (g->arg[x][k] >= 0 && sp < 64)
				st[sp++] = g->arg[x][k];
	}
	return n;
}

static float fusion_cost(const struct ctil_fusion *f, int f64)
{
	return (f64 && f->price_f64 > 0.0f) ? f->price_f64 : f->price;
}

enum { CH_PLAIN = 0, CH_PAT, CH_LUT };

float ctil_fg_cover(struct ctil_fgraph *g, const struct ctil_fusion *fl, int nfl)
{
	int n = g->n, alloc = n > 0 ? n : 1;
	int i, j, k, q;
	float *best = fuse_calloc((size_t)alloc, sizeof *best);
	int *choice = fuse_calloc((size_t)alloc, sizeof *choice);
	int *which = fuse_calloc((size_t)alloc, sizeof *which);
	struct cut (*cuts)[CTIL_FUSE_MAXCUT] = NULL;
	int *ncut = NULL, lutk = 0, lutf = -1;
	struct cut *bestcut = fuse_calloc((size_t)alloc, sizeof *bestcut);
	float total = 0.0f;

	if (n > 0) {
		memcpy(g->own0, g->own, (size_t)n * sizeof *g->own);
		memset(g->fz, 0xff, (size_t)n * sizeof *g->fz);
		memset(g->by, 0xff, (size_t)n * sizeof *g->by);
		memset(g->eff, 0, (size_t)n * sizeof *g->eff);
	}

	for (q = 0; q < nfl; q++) {
		if (fl[q].lut && fl[q].lut > lutk && fl[q].lut <= 6) {
			lutk = fl[q].lut;
			lutf = q;
		}
	}

	/* Source modifiers: absorb into every user when all users accept it */
	for (q = 0; q < nfl; q++) {
		const struct ctil_fusion *f = &fl[q];
		uint8_t *bad;
		if (!f->users || f->lut)
			continue;
		bad = fuse_calloc((size_t)alloc, 1);
		for (j = 0; j < n; j++)
			for (k = 0; k < 3; k++)
				if (g->arg[j][k] >= 0 &&
				    (g->cls[j] < 0 || g->cls[j] >= 64 ||
				     !((f->users >> g->cls[j]) & 1)))
					bad[g->arg[j][k]] = 1;
		for (i = 0; i < n; i++) {
			struct mst s;
			float c;
			if (bad[i] || g->pinned[i] || g->uses[i] < 1 || g->isk[i])
				continue;
			mst_init(&s);
			if (!fmatch(g, f, f->pat_root, i, i, &s))
				continue;
			c = fusion_cost(f, g->f64[i]);
			if (c < g->own[i]) {
				int l;
				g->own[i] = c;
				g->fz[i] = q;
				for (l = 0; l < s.ninter; l++) {
					g->own[s.inter[l]] = 0.0f;
					g->fz[s.inter[l]] = q;
					g->by[s.inter[l]] = i;
				}
			}
		}
		free(bad);
	}

	if (lutk) {
		cuts = fuse_malloc((size_t)alloc * sizeof *cuts);
		ncut = fuse_calloc((size_t)alloc, sizeof *ncut);
	}

	for (i = 0; i < n; i++) {
		float plain = g->own[i];
		for (k = 0; k < 3; k++) {
			int a = g->arg[i][k];
			if (a >= 0 && inner_ok(g, a))
				plain += best[a];
		}
		best[i] = plain;
		choice[i] = CH_PLAIN;
		if (g->isk[i] || g->op[i] == FOP_NONE)
			continue;

		/* Pattern fusions rooted at i */
		for (q = 0; q < nfl; q++) {
			const struct ctil_fusion *f = &fl[q];
			struct mst s;
			float c;
			int l;
			if (f->lut || f->users)
				continue;
			mst_init(&s);
			if (!fmatch(g, f, f->pat_root, i, i, &s))
				continue;
			for (l = 0; f->makers && l < f->np; l++) {
				int b = s.bind[l];
				if (f->pkind[l] == CFP_CONST)
					continue;
				if (b < 0 || g->isk[b] || !inner_ok(g, b) ||
				    g->cls[b] < 0 || g->cls[b] >= 64 ||
				    !((f->makers >> g->cls[b]) & 1))
					break;
			}
			if (f->makers && l < f->np)
				continue;
			c = fusion_cost(f, g->f64[i]);
			for (l = 0; l < f->np; l++) {
				int b = s.bind[l], d;
				for (d = 0; d < l; d++)
					if (s.bind[d] == b)
						break;
				if (b >= 0 && d == l && inner_ok(g, b))
					c += best[b];
			}
			if (c < best[i] - 1e-6f) {
				best[i] = c;
				choice[i] = CH_PAT;
				which[i] = q;
			}
		}

		/* k-feasible LUT cuts over bitwise-logic cones */
		if (lutk && is_logic(g, i)) {
			struct cut acc[CTIL_FUSE_MAXCUT], tmp[CTIL_FUSE_MAXCUT];
			int na = 1, ar = fop_arity(g->op[i]);
			acc[0].n = 0;
			for (k = 0; k < ar && k < 3; k++) {
				int a = g->arg[i][k], nt = 0, x, y, u;
				struct cut leaf;
				struct cut *bc;
				int nb;
				if (a < 0)
					continue;
				leaf.n = 1;
				leaf.l[0] = a;
				if (inner_ok(g, a) && is_logic(g, a) && ncut[a] > 0) {
					/* operand's cuts plus operand itself as a leaf */
					struct cut sub[CTIL_FUSE_MAXCUT + 1];
					sub[0] = leaf;
					memcpy(sub + 1, cuts[a], (size_t)ncut[a] * sizeof *sub);
					nb = ncut[a] + 1;
					bc = sub;
					for (x = 0; x < na; x++)
						for (y = 0; y < nb; y++) {
							struct cut r;
							if (!cut_merge(&acc[x], &bc[y], lutk, &r))
								continue;
							for (u = 0; u < nt && !cut_same(&tmp[u], &r); u++)
								;
							if (u == nt && nt < CTIL_FUSE_MAXCUT)
								tmp[nt++] = r;
						}
				} else {
					for (x = 0; x < na; x++) {
						struct cut r;
						if (!cut_merge(&acc[x], &leaf, lutk, &r))
							continue;
						for (u = 0; u < nt && !cut_same(&tmp[u], &r); u++)
							;
						if (u == nt && nt < CTIL_FUSE_MAXCUT)
							tmp[nt++] = r;
					}
				}
				memcpy(acc, tmp, (size_t)nt * sizeof *acc);
				na = nt;
			}
			ncut[i] = na;
			memcpy(cuts[i], acc, (size_t)na * sizeof *acc);
			for (j = 0; j < na; j++) {
				float c = fusion_cost(&fl[lutf], 0);
				int l, cone[32], nc = cut_cone(g, i, &acc[j], cone, 32);
				if (nc < 2)
					continue;
				for (l = 0; l < acc[j].n; l++)
					if (inner_ok(g, acc[j].l[l]))
						c += best[acc[j].l[l]];
				if (c < best[i] - 1e-6f) {
					best[i] = c;
					choice[i] = CH_LUT;
					which[i] = lutf;
					bestcut[i] = acc[j];
				}
			}
		}
	}

	/* Reconstruct cover from tree roots (shared or pinned nodes) */
	{
		int *st = fuse_malloc((size_t)alloc * sizeof *st), sp = 0;
		for (i = 0; i < n; i++) {
			if (inner_ok(g, i))
				continue;
			total += best[i];
			st[sp++] = i;
			while (sp) {
				int x = st[--sp];
				if (choice[x] == CH_PLAIN) {
					g->eff[x] = g->own[x];
					for (k = 0; k < 3; k++) {
						int a = g->arg[x][k];
						if (a >= 0 && inner_ok(g, a))
							st[sp++] = a;
					}
				} else if (choice[x] == CH_PAT) {
					const struct ctil_fusion *f = &fl[which[x]];
					struct mst s;
					int l;
					mst_init(&s);
					fmatch(g, f, f->pat_root, x, x, &s);
					g->eff[x] = fusion_cost(f, g->f64[x]);
					g->fz[x] = which[x];
					for (l = 0; l < s.ninter; l++) {
						g->eff[s.inter[l]] = 0.0f;
						g->by[s.inter[l]] = x;
						g->fz[s.inter[l]] = which[x];
					}
					for (l = 0; l < f->np; l++) {
						int b = s.bind[l], d;
						for (d = 0; d < l; d++)
							if (s.bind[d] == b)
								break;
						if (b >= 0 && d == l && inner_ok(g, b))
							st[sp++] = b;
					}
				} else {
					int cone[32], nc, l;
					nc = cut_cone(g, x, &bestcut[x], cone, 32);
					g->eff[x] = fusion_cost(&fl[which[x]], 0);
					g->fz[x] = which[x];
					for (l = 1; l < nc; l++) {
						g->eff[cone[l]] = 0.0f;
						g->by[cone[l]] = x;
						g->fz[cone[l]] = which[x];
					}
					for (l = 0; l < bestcut[x].n; l++)
						if (inner_ok(g, bestcut[x].l[l]))
							st[sp++] = bestcut[x].l[l];
				}
			}
		}
		free(st);
	}

	free(best);
	free(choice);
	free(which);
	free(bestcut);
	free(cuts);
	free(ncut);
	return total;
}

void ctil_fg_cover_live(const struct ctil_fgraph *g, int live[3])
{
	int n = g->n, alloc = n > 0 ? n : 1, i, j, k, c;
	int *need = fuse_calloc((size_t)alloc * 3, sizeof *need);
	int *kids = fuse_calloc((size_t)alloc, sizeof *kids);
	int *cn = fuse_calloc((size_t)alloc, sizeof *cn);
	int *hold = fuse_calloc((size_t)alloc, sizeof *hold);
	uint8_t *seen = fuse_calloc((size_t)alloc, 1);

	live[0] = live[1] = live[2] = 0;
	for (i = 0; i < n; i++) {
		int nk = 0;
		if (g->by[i] >= 0 || g->isk[i])
			continue;
		/* the values root I reads: the owners of the operands of the nodes it covers */
		for (j = 0; j <= i; j++) {
			if ((g->by[j] >= 0 ? g->by[j] : j) != i || g->isk[j] || g->op[j] == FOP_VAR)
				continue;
			for (k = 0; k < 3; k++) {
				int a = g->arg[j][k], oa, m;
				if (a < 0 || a >= j)
					continue;
				oa = g->by[a] >= 0 ? g->by[a] : a;
				if (oa >= i || g->isk[oa])
					continue;
				for (m = 0; m < nk && kids[m] != oa; m++)
					;
				if (m == nk)
					kids[nk++] = oa;
			}
		}
		for (c = 1; c < 3; c++) {
			int self = (g->fp[i] ? 2 : 1) == c, need_c = 0, held = 0, a, b;
			for (j = 0; j < nk; j++) {
				hold[j] = (g->fp[kids[j]] ? 2 : 1) == c;
				cn[j] = seen[kids[j]] ? hold[j] : need[kids[j] * 3 + c];
			}
			/* Sethi-Ullman: the operand that needs more past what it holds first */
			for (a = 1; a < nk; a++)
				for (b = a; b > 0 && cn[b] - hold[b] > cn[b - 1] - hold[b - 1]; b--) {
					int t = cn[b];
					cn[b] = cn[b - 1];
					cn[b - 1] = t;
					t = hold[b];
					hold[b] = hold[b - 1];
					hold[b - 1] = t;
				}
			for (j = 0; j < nk; j++) {
				if (held + cn[j] > need_c)
					need_c = held + cn[j];
				held += hold[j];
			}
			if (self && need_c < 1)
				need_c = 1;
			need[i * 3 + c] = need_c;
			if (need_c > live[c])
				live[c] = need_c;
		}
		for (j = 0; j < nk; j++)
			seen[kids[j]] = 1;
	}
	free(seen);
	free(hold);
	free(cn);
	free(kids);
	free(need);
}

float ctil_fg_cover_regs(struct ctil_fgraph *g, const struct ctil_fusion *fl, int nfl,
                         const int nreg[3], float spill, int live[3], int *spills)
{
	float total = ctil_fg_cover(g, fl, nfl);
	int lv[3], c, s = 0;

	ctil_fg_cover_live(g, lv);
	for (c = 1; c < 3; c++)
		if (nreg && nreg[c] > 0 && lv[c] > nreg[c])
			s += lv[c] - nreg[c];
	if (live)
		for (c = 0; c < 3; c++)
			live[c] = lv[c];
	if (spills)
		*spills = s;
	return total + (spill > 0.0f ? spill : 0.0f) * (float)s;
}

float ctil_fg_cover_path(const struct ctil_fgraph *g, const struct ctil_fusion *fl,
                         const float *node_lat)
{
	int n = g->n, alloc = n > 0 ? n : 1, i, k;
	float *at = fuse_calloc((size_t)alloc, sizeof *at), path = 0.0f;

	for (i = 0; i < n; i++) {
		float in = 0.0f, lat = 0.0f;
		if (!g->isk[i] && g->op[i] != FOP_VAR) {
			for (k = 0; k < 3; k++) {
				int a = g->arg[i][k];
				if (a >= 0 && a < i && at[a] > in)
					in = at[a];
			}
		}
		if (g->by[i] < 0 && !g->isk[i] && g->op[i] != FOP_VAR) {
			if (g->fz[i] >= 0 && fl) {
				const struct ctil_fusion *f = &fl[g->fz[i]];
				if (f->users)
					lat = 0.0f;
				else
					lat = f->latency >= 0.0f ? f->latency : fusion_cost(f, g->f64[i]);
			} else if (node_lat && node_lat[i] >= 0.0f) {
				lat = node_lat[i];
			} else {
				lat = g->own0[i];
			}
		}
		at[i] = in + lat;
		if (at[i] > path)
			path = at[i];
	}
	free(at);
	return path;
}

/* ---- ctil Lisp primitives ------------------------------------------------------------ */

#ifndef CTIL_FUSE_STANDALONE

static uint8_t fuse_sym_to_op(L sym, L form)
{
	const char *s;
	if (!SYMBOLP(sym))
		ctil_error(form, "%%fuse: expected op symbol, got %s", print_to_string(sym, 1));
	/* a keyword's name keeps its colon (obj.c's pkg_intern): the op is the name after it */
	s = SYM_NAME(sym)[0] == ':' ? SYM_NAME(sym) + 1 : SYM_NAME(sym);
	if (!strcmp(s, "NONE"))  return FOP_NONE;
	if (!strcmp(s, "CONST")) return FOP_CONST;
	if (!strcmp(s, "VAR"))   return FOP_VAR;
	if (!strcmp(s, "ADD") || !strcmp(s, "+")) return FOP_ADD;
	if (!strcmp(s, "SUB") || !strcmp(s, "-")) return FOP_SUB;
	if (!strcmp(s, "MUL") || !strcmp(s, "*")) return FOP_MUL;
	if (!strcmp(s, "DIV"))   return FOP_DIV;
	if (!strcmp(s, "MOD"))   return FOP_MOD;
	if (!strcmp(s, "AND") || !strcmp(s, "LOGAND")) return FOP_AND;
	if (!strcmp(s, "OR")  || !strcmp(s, "LOGIOR")) return FOP_OR;
	if (!strcmp(s, "XOR") || !strcmp(s, "LOGXOR")) return FOP_XOR;
	if (!strcmp(s, "SHL"))   return FOP_SHL;
	if (!strcmp(s, "SHR"))   return FOP_SHR;
	if (!strcmp(s, "NEG"))   return FOP_NEG;
	if (!strcmp(s, "NOT") || !strcmp(s, "LOGNOT")) return FOP_NOT;
	if (!strcmp(s, "MIN"))   return FOP_MIN;
	if (!strcmp(s, "MAX"))   return FOP_MAX;
	if (!strcmp(s, "SEL"))   return FOP_SEL;
	if (!strcmp(s, "WRAP"))  return FOP_WRAP;
	ctil_error(form, "%%fuse: unknown op %s", s);
	return FOP_NONE;
}

static int64_t fuse_i64(L x, const char *what, L form)
{
	if (!INTP(x))
		ctil_error(form, "%%fuse: %s must be integer, got %s", what, print_to_string(x, 1));
	return (int64_t)iv_lo(INT_IV(x));
}

static double fuse_num(L x, const char *what, L form)
{
	if (INTP(x)) return iv_to_double(INT_IV(x));
	if (KIND(x) == K_FLT) return FLT_V(x);
	ctil_error(form, "%%fuse: %s must be number, got %s", what, print_to_string(x, 1));
	return 0.0;
}

static int fuse_flag(L x)
{
	if (!truthy(x)) return 0;
	if (INTP(x) && iv_sign(INT_IV(x)) == 0) return 0;
	return 1;
}

/* Parse node list: each node is (op a0 a1 a2 kv own cls pinned [wrap-w]) */
static void fuse_parse_graph(L seq, struct ctil_fgraph *g, L form)
{
	int n = KIND(seq) == K_VEC ? (int)VEC_N(seq) : list_length(seq);
	L cur = seq;
	int i, k;

	if (n < 0)
		ctil_error(form, "%%fuse: nodes must be proper list or vector");
	ctil_fg_init(g, n);
	for (i = 0; i < n; i++) {
		L nd = KIND(seq) == K_VEC ? VEC_P(seq)[i] : CAR(cur);
		L f[9];
		int nf = 0;
		L p = nd;
		if (KIND(seq) != K_VEC)
			cur = CDR(cur);
		while (CONSP(p) && nf < 9) {
			f[nf++] = CAR(p);
			p = CDR(p);
		}
		if (nf < 8)
			ctil_error(form, "%%fuse: node %d needs at least 8 fields", i);
		g->op[i] = fuse_sym_to_op(f[0], form);
		g->isk[i] = (g->op[i] == FOP_CONST) ? 1 : 0;
		for (k = 0; k < 3; k++) {
			int a = (int)fuse_i64(f[1 + k], "arg", form);
			g->arg[i][k] = a;
			if (a >= 0 && a < i)
				g->uses[a]++;
		}
		g->kv[i] = fuse_i64(f[4], "kv", form);
		g->own[i] = (float)fuse_num(f[5], "own", form);
		g->cls[i] = (int)fuse_i64(f[6], "cls", form);
		g->pinned[i] = (uint8_t)fuse_flag(f[7]);
		g->wrap_w[i] = nf >= 9 ? (int)fuse_i64(f[8], "wrap-w", form) : 0;
	}
}

/* (%fuse-demanded nodes widths) -> vector of uint64 demanded bitmasks */
DEF(p_fuse_demanded)
{
	struct ctil_fgraph g;
	int *w, i;
	L cur, out;

	fuse_parse_graph(A0, &g, form);
	w = fuse_calloc((size_t)(g.n ? g.n : 1), sizeof *w);
	cur = A1;
	for (i = 0; i < g.n; i++) {
		L wi = KIND(A1) == K_VEC ? VEC_P(A1)[i] : CAR(cur);
		if (KIND(A1) != K_VEC) cur = CDR(cur);
		w[i] = (int)fuse_i64(wi, "width", form);
	}
	ctil_fg_demanded(&g, w);
	out = mk_vec((size_t)g.n, NIL);
	for (i = 0; i < g.n; i++)
		VEC_P(out)[i] = mk_int(iv_from_u64(g.dem[i]));
	free(w);
	ctil_fg_free(&g);
	return out;
}

/* (%fuse-ranges nodes tlo thi) -> (ranged-vec lo-vec hi-vec) */
DEF(p_fuse_ranges)
{
	struct ctil_fgraph g;
	int64_t *tlo, *thi;
	int i;
	L clo, chi, vr, vlo, vhi;

	fuse_parse_graph(A0, &g, form);
	tlo = fuse_calloc((size_t)(g.n ? g.n : 1), sizeof *tlo);
	thi = fuse_calloc((size_t)(g.n ? g.n : 1), sizeof *thi);
	clo = A1;
	chi = A2;
	for (i = 0; i < g.n; i++) {
		L lo_x = KIND(A1) == K_VEC ? VEC_P(A1)[i] : CAR(clo);
		L hi_x = KIND(A2) == K_VEC ? VEC_P(A2)[i] : CAR(chi);
		if (KIND(A1) != K_VEC) clo = CDR(clo);
		if (KIND(A2) != K_VEC) chi = CDR(chi);
		tlo[i] = fuse_i64(lo_x, "tlo", form);
		thi[i] = fuse_i64(hi_x, "thi", form);
	}
	ctil_fg_ranges(&g, tlo, thi);
	vr = mk_vec((size_t)g.n, NIL);
	vlo = mk_vec((size_t)g.n, NIL);
	vhi = mk_vec((size_t)g.n, NIL);
	for (i = 0; i < g.n; i++) {
		VEC_P(vr)[i] = BOOL(g.ranged[i]);
		VEC_P(vlo)[i] = mk_int64(g.lo[i]);
		VEC_P(vhi)[i] = mk_int64(g.hi[i]);
	}
	free(tlo);
	free(thi);
	ctil_fg_free(&g);
	return list3(vr, vlo, vhi);
}

static uint64_t *fuse_parse_u64_seq(L seq, int n, const char *what, L form)
{
	uint64_t *arr;
	L cur = seq;
	int i;

	if (seq == NIL)
		return NULL;
	arr = fuse_calloc((size_t)(n ? n : 1), sizeof *arr);
	for (i = 0; i < n; i++) {
		L xi = KIND(seq) == K_VEC ? VEC_P(seq)[i] : CAR(cur);
		if (KIND(seq) != K_VEC)
			cur = CDR(cur);
		arr[i] = (uint64_t)fuse_i64(xi, what, form);
	}
	return arr;
}

/* (%fuse-known-bits nodes widths [in-k0 in-k1]) -> (k0-vec k1-vec) */
DEF(p_fuse_known_bits)
{
	struct ctil_fgraph g;
	int *w, i;
	uint64_t *ik0 = NULL, *ik1 = NULL;
	L cur, vk0, vk1;

	fuse_parse_graph(A0, &g, form);
	w = fuse_calloc((size_t)(g.n ? g.n : 1), sizeof *w);
	cur = A1;
	for (i = 0; i < g.n; i++) {
		L wi = KIND(A1) == K_VEC ? VEC_P(A1)[i] : CAR(cur);
		if (KIND(A1) != K_VEC)
			cur = CDR(cur);
		w[i] = (int)fuse_i64(wi, "width", form);
	}
	if (CONSP(cdr(cdr(args))))
		ik0 = fuse_parse_u64_seq(A2, g.n, "in-k0", form);
	if (CONSP(cdr(cdr(cdr(args)))))
		ik1 = fuse_parse_u64_seq(A3, g.n, "in-k1", form);

	ctil_fg_known_bits(&g, w, ik0, ik1);
	vk0 = mk_vec((size_t)g.n, NIL);
	vk1 = mk_vec((size_t)g.n, NIL);
	for (i = 0; i < g.n; i++) {
		VEC_P(vk0)[i] = mk_int(iv_from_u64(g.known0[i]));
		VEC_P(vk1)[i] = mk_int(iv_from_u64(g.known1[i]));
	}
	free(w);
	free(ik0);
	free(ik1);
	ctil_fg_free(&g);
	return list2(vk0, vk1);
}

/* (%fuse-block-contracts nodes widths tlo thi in-k0 in-k1 root-dem)
 * -> (ranged-vec lo-vec hi-vec k0-vec k1-vec dem-vec) */
DEF(p_fuse_block_contracts)
{
	struct ctil_fgraph g;
	int *w, i;
	int64_t *tlo = NULL, *thi = NULL;
	uint64_t *ik0 = NULL, *ik1 = NULL, *rdem = NULL;
	L cur, vr, vlo, vhi, vk0, vk1, vdem, res;

	fuse_parse_graph(A0, &g, form);
	w = fuse_calloc((size_t)(g.n ? g.n : 1), sizeof *w);
	cur = A1;
	for (i = 0; i < g.n; i++) {
		L wi = KIND(A1) == K_VEC ? VEC_P(A1)[i] : CAR(cur);
		if (KIND(A1) != K_VEC)
			cur = CDR(cur);
		w[i] = (int)fuse_i64(wi, "width", form);
	}
	if (A2 != NIL && A3 != NIL) {
		L clo = A2, chi = A3;
		tlo = fuse_calloc((size_t)(g.n ? g.n : 1), sizeof *tlo);
		thi = fuse_calloc((size_t)(g.n ? g.n : 1), sizeof *thi);
		for (i = 0; i < g.n; i++) {
			L lx = KIND(A2) == K_VEC ? VEC_P(A2)[i] : CAR(clo);
			L hx = KIND(A3) == K_VEC ? VEC_P(A3)[i] : CAR(chi);
			if (KIND(A2) != K_VEC) clo = CDR(clo);
			if (KIND(A3) != K_VEC) chi = CDR(chi);
			tlo[i] = fuse_i64(lx, "tlo", form);
			thi[i] = fuse_i64(hx, "thi", form);
		}
	}
	ik0 = fuse_parse_u64_seq(A4, g.n, "in-k0", form);
	ik1 = fuse_parse_u64_seq(A5, g.n, "in-k1", form);
	rdem = fuse_parse_u64_seq(A6, g.n, "root-dem", form);

	ctil_fg_block_contracts(&g, w, tlo, thi, ik0, ik1, rdem);

	vr = mk_vec((size_t)g.n, NIL);
	vlo = mk_vec((size_t)g.n, NIL);
	vhi = mk_vec((size_t)g.n, NIL);
	vk0 = mk_vec((size_t)g.n, NIL);
	vk1 = mk_vec((size_t)g.n, NIL);
	vdem = mk_vec((size_t)g.n, NIL);
	for (i = 0; i < g.n; i++) {
		VEC_P(vr)[i] = BOOL(g.ranged && g.ranged[i]);
		VEC_P(vlo)[i] = mk_int64(g.lo ? g.lo[i] : 0);
		VEC_P(vhi)[i] = mk_int64(g.hi ? g.hi[i] : 0);
		VEC_P(vk0)[i] = mk_int(iv_from_u64(g.known0[i]));
		VEC_P(vk1)[i] = mk_int(iv_from_u64(g.known1[i]));
		VEC_P(vdem)[i] = mk_int(iv_from_u64(g.dem[i]));
	}
	res = cons(vdem, NIL);
	res = cons(vk1, res);
	res = cons(vk0, res);
	res = cons(vhi, res);
	res = cons(vlo, res);
	res = cons(vr, res);

	free(w);
	free(tlo);
	free(thi);
	free(ik0);
	free(ik1);
	free(rdem);
	ctil_fg_free(&g);
	return res;
}

struct fpbuf {
	struct ctil_fpat_node *p;
	int n, cap;
};

static int fpbuf_push(struct fpbuf *b, uint8_t op, int a0, int a1, int a2, int64_t ki)
{
	if (b->n == b->cap) {
		b->cap = b->cap ? b->cap * 2 : 16;
		b->p = realloc(b->p, (size_t)b->cap * sizeof *b->p);
		if (!b->p)
			ctil_error(ABSENT, "fuse: out of memory");
	}
	memset(&b->p[b->n], 0, sizeof b->p[b->n]);
	b->p[b->n].op = op;
	b->p[b->n].a[0] = a0;
	b->p[b->n].a[1] = a1;
	b->p[b->n].a[2] = a2;
	b->p[b->n].ki = ki;
	return b->n++;
}

static int fuse_parse_pat(struct fpbuf *b, L x, L form)
{
	L hd;
	uint8_t op;
	int ar;

	if (INTP(x))
		return fpbuf_push(b, FOP_CONST, -1, -1, -1, (int64_t)iv_lo(INT_IV(x)));
	if (!CONSP(x))
		ctil_error(form, "%%fuse: bad pattern %s", print_to_string(x, 1));
	hd = CAR(x);
	if (hd == intern(":PVAR"))
		return fpbuf_push(b, FOP_VAR, (int)fuse_i64(car(CDR(x)), "pvar", form), -1, -1, 0);
	op = fuse_sym_to_op(hd, form);
	ar = fop_arity(op);
	if (ar == 1)
		return fpbuf_push(b, op, fuse_parse_pat(b, car(CDR(x)), form), -1, -1, 0);
	if (ar == 2) {
		int a0 = fuse_parse_pat(b, car(CDR(x)), form);
		int a1 = fuse_parse_pat(b, car(cdr(CDR(x))), form);
		return fpbuf_push(b, op, a0, a1, -1, 0);
	}
	{
		int a0 = fuse_parse_pat(b, car(CDR(x)), form);
		int a1 = fuse_parse_pat(b, car(cdr(CDR(x))), form);
		int a2 = fuse_parse_pat(b, car(cdr(cdr(CDR(x)))), form);
		return fpbuf_push(b, op, a0, a1, a2, 0);
	}
}

/* (%fuse-cover nodes fusions [regs]) -> (total eff-vec fz-vec by-vec (live1 live2) spills):
 * REGS (spill n1 n2) adds SPILL to the total for each value past N1 general
 * or N2 float registers (ctil_fg_cover_regs).
 * Each fusion is: (pat-or-nil lut-k price np pkinds pbits psgns users makers) */
DEF(p_fuse_cover)
{
	struct ctil_fgraph g;
	struct ctil_fusion fl[CTIL_FUSE_MAXFUSE];
	struct fpbuf pbuf = {0};
	int nfl = 0, i, nreg[3] = {0, 0, 0}, live[3], spills = 0;
	L cur, veff, vfz, vby, res;
	float tot, spill = 0.0f;

	fuse_parse_graph(A0, &g, form);
	for (cur = A1; CONSP(cur) && nfl < CTIL_FUSE_MAXFUSE; cur = CDR(cur)) {
		L fd = CAR(cur);
		L f[9];
		int nf = 0, k;
		L p = fd;
		while (CONSP(p) && nf < 9) {
			f[nf++] = CAR(p);
			p = CDR(p);
		}
		if (nf < 4)
			ctil_error(form, "%%fuse-cover: fusion entry needs >= 4 fields");
		memset(&fl[nfl], 0, sizeof fl[nfl]);
		fl[nfl].id = nfl;
		fl[nfl].lut = (int)fuse_i64(f[1], "lut", form);
		fl[nfl].price = (float)fuse_num(f[2], "price", form);
		fl[nfl].latency = -1.0f;
		fl[nfl].np = (int)fuse_i64(f[3], "np", form);
		if (fl[nfl].np > CTIL_FUSE_MAXP)
			ctil_error(form, "%%fuse-cover: too many params");
		if (!fl[nfl].lut && f[0] != NIL)
			fl[nfl].pat_root = fuse_parse_pat(&pbuf, f[0], form);
		if (nf >= 5) {
			L pk = f[4];
			for (k = 0; k < fl[nfl].np && CONSP(pk); k++, pk = CDR(pk))
				fl[nfl].pkind[k] = (uint8_t)fuse_i64(CAR(pk), "pkind", form);
		}
		if (nf >= 6) {
			L pb = f[5];
			for (k = 0; k < fl[nfl].np && CONSP(pb); k++, pb = CDR(pb))
				fl[nfl].pbits[k] = (uint8_t)fuse_i64(CAR(pb), "pbits", form);
		}
		if (nf >= 7) {
			L ps = f[6];
			for (k = 0; k < fl[nfl].np && CONSP(ps); k++, ps = CDR(ps))
				fl[nfl].psgn[k] = (uint8_t)fuse_flag(CAR(ps));
		}
		if (nf >= 8)
			fl[nfl].users = (uint64_t)fuse_i64(f[7], "users", form);
		if (nf >= 9)
			fl[nfl].makers = (uint64_t)fuse_i64(f[8], "makers", form);
		nfl++;
	}
	for (i = 0; i < nfl; i++)
		fl[i].pat = pbuf.p;

	if (A2 != NIL) {
		L p = A2;
		if (!CONSP(p) || !CONSP(CDR(p)) || !CONSP(CDR(CDR(p))))
			ctil_error(form, "%%fuse-cover: registers must be (spill n1 n2), got %s", print_to_string(A2, 1));
		spill = (float)fuse_num(CAR(p), "spill", form);
		nreg[1] = (int)fuse_i64(CAR(CDR(p)), "general registers", form);
		nreg[2] = (int)fuse_i64(CAR(CDR(CDR(p))), "float registers", form);
		if (spill < 0.0f || nreg[1] < 0 || nreg[2] < 0)
			ctil_error(form, "%%fuse-cover: registers and spill must not be negative");
	}
	tot = ctil_fg_cover_regs(&g, fl, nfl, nreg, spill, live, &spills);
	veff = mk_vec((size_t)g.n, NIL);
	vfz = mk_vec((size_t)g.n, NIL);
	vby = mk_vec((size_t)g.n, NIL);
	for (i = 0; i < g.n; i++) {
		VEC_P(veff)[i] = mk_flt((double)g.eff[i], 1);
		VEC_P(vfz)[i] = mk_int64(g.fz[i]);
		VEC_P(vby)[i] = mk_int64(g.by[i]);
	}
	res = cons(mk_int64(spills), NIL);
	res = cons(cons(mk_int64(live[1]), cons(mk_int64(live[2]), NIL)), res);
	res = cons(vby, res);
	res = cons(vfz, res);
	res = cons(veff, res);
	res = cons(mk_flt((double)tot, 1), res);

	free(pbuf.p);
	ctil_fg_free(&g);
	return res;
}

void fuse_init(void)
{
	defprim("%FUSE-DEMANDED", p_fuse_demanded, 2, 2);
	defprim("%FUSE-RANGES", p_fuse_ranges, 3, 3);
	defprim("%FUSE-COVER", p_fuse_cover, 2, 3);
	defprim("%FUSE-KNOWN-BITS", p_fuse_known_bits, 2, 4);
	defprim("%FUSE-BLOCK-CONTRACTS", p_fuse_block_contracts, 7, 7);
}

#endif /* !CTIL_FUSE_STANDALONE */

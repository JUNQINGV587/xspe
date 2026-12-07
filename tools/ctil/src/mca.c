/* mca.c - microarchitectural block and DAG cost simulator (port of ucas src/x86mca.c).
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Implements ucas 526ad07c src/x86mca.c's cycle-level out-of-order block/loop
 * simulator (mca_run) and steady-state DAG cost estimator (x86_dag_cost),
 * parameterized by the cost model's microarchitecture parameters and per-instruction
 * (latency, reciprocal throughput, fused uops, execution port bitmask, data
 * dependencies) rather than a hardwired ISA table.
 *
 * Compile with -DCTIL_MCA_STANDALONE to link only the pure C engine without ctil's
 * Lisp runtime (used by tests/ctil/mca_diff.c against ucas).
 */
#include "mca.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MCA_LITERS 160u
#define MCA_LFROM  40u

static void *mca_calloc(size_t n, size_t sz)
{
	void *p = calloc(n ? n : 1, sz ? sz : 1);
	if (!p) {
		fprintf(stderr, "ctil: out of memory (mca)\n");
		exit(1);
	}
	return p;
}

static int popc16(uint16_t m)
{
	int n = 0;
	for (; m; m &= (uint16_t)(m - 1))
		n++;
	return n;
}

/* A unit that is busy for the whole reciprocal throughput (divider, gather). */
static int unit_bound(const struct ctil_mca_insn *c)
{
	return c->rtp >= 2.0f &&
	       c->rtp * (float)popc16(c->ports) > 1.5f * (float)c->uops;
}

/* Water-filled port pressure across execution ports, single-port ops first. */
static void mca_pressure(const struct ctil_mca_insn *insns, uint32_t n,
                         double *pr)
{
	uint32_t i;
	int pass, p;

	memset(pr, 0, CTIL_MCA_MAXPORT * sizeof *pr);
	for (pass = 1; pass <= CTIL_MCA_MAXPORT; pass++) {
		for (i = 0; i < n; i++) {
			const struct ctil_mca_insn *c = &insns[i];
			int np = popc16(c->ports);
			double left;
			if (np != pass || c->nop)
				continue;
			if (unit_bound(c)) {
				for (p = 0; p < CTIL_MCA_MAXPORT; p++) {
					if ((c->ports >> p) & 1u) {
						pr[p] += c->rtp;
						break;
					}
				}
				left = (double)((int)c->uops - 1);
			} else {
				left = c->rtp * np > c->uops ? c->rtp * np : c->uops;
			}
			/* water-filling in steps of 1/16 */
			while (left > 1e-9) {
				double step = left < 0.0625 ? left : 0.0625;
				int best = -1;
				for (p = 0; p < CTIL_MCA_MAXPORT; p++) {
					if (((c->ports >> p) & 1u) &&
					    (best < 0 || pr[p] < pr[best]))
						best = p;
				}
				if (best < 0)
					break;
				pr[best] += step;
				left -= step;
			}
		}
	}
}

/* Critical path (block) or loop-carried recurrence per iteration (loop). */
static double mca_latency_bound(const struct ctil_mca_insn *insns, uint32_t n,
                                int loop)
{
	uint32_t it, i, iters = loop ? MCA_LITERS : 1u;
	double *t = mca_calloc((size_t)n * iters, sizeof *t);
	double best = 0.0, r;
	int k;

	for (it = 0; it < iters; it++) {
		for (i = 0; i < n; i++) {
			double s = 0.0;
			for (k = 0; k < CTIL_MCA_MAXDEP; k++) {
				int32_t d = insns[i].dep[k];
				double v;
				if (d < 0)
					continue;
				if (insns[i].carried[k]) {
					if (it == 0)
						continue;
					v = t[(size_t)(it - 1) * n + (uint32_t)d];
				} else {
					v = t[(size_t)it * n + (uint32_t)d];
				}
				if (v > s)
					s = v;
			}
			t[(size_t)it * n + i] = s + insns[i].lat;
		}
	}
	if (!loop) {
		for (i = 0; i < n; i++) {
			if (t[i] > best)
				best = t[i];
		}
		free(t);
		return best;
	}
	{
		double a = 0.0, z = 0.0;
		for (i = 0; i < n; i++) {
			if (t[(size_t)(MCA_LFROM - 1) * n + i] > a)
				a = t[(size_t)(MCA_LFROM - 1) * n + i];
			if (t[(size_t)(iters - 1) * n + i] > z)
				z = t[(size_t)(iters - 1) * n + i];
		}
		r = (z - a) / (double)(iters - MCA_LFROM);
	}
	free(t);
	return r;
}

static int mca_pick_limit(double lat, double port, double fe)
{
	if (lat >= port && lat >= fe)
		return CTIL_MCA_LIM_LAT;
	if (port >= fe)
		return CTIL_MCA_LIM_PORT;
	return CTIL_MCA_LIM_FE;
}

void ctil_mca_run(const struct ctil_mca_uarch *u,
                  const struct ctil_mca_insn *insns, uint32_t n,
                  int loop, struct ctil_mca_res *r)
{
	uint32_t iters = loop ? MCA_LITERS : 1u;
	uint32_t tot = n * iters;
	double *done, pfree[CTIL_MCA_MAXPORT], pload[CTIL_MCA_MAXPORT], cyc = 0.0;
	uint8_t *left, *mainleft;
	uint32_t ret = 0, disp = 0, first = 0, i;
	double t_from = 0.0, t_to = 0.0, fe_uops = 0.0;
	int p, k;

	memset(r, 0, sizeof *r);
	if (n == 0 || !u || u->width <= 0 || u->rob <= 0 || u->sched <= 0)
		return;

	done = mca_calloc(tot, sizeof *done);
	left = mca_calloc(tot, 1);
	mainleft = mca_calloc(tot, 1);
	for (i = 0; i < tot; i++) {
		const struct ctil_mca_insn *c = &insns[i % n];
		done[i] = HUGE_VAL;
		left[i] = c->uops ? c->uops : 1;
		mainleft[i] = (uint8_t)unit_bound(c);
		if (c->nop) {
			left[i] = 0;
			done[i] = 0.0;
		}
	}
	for (i = 0; i < n; i++)
		fe_uops += insns[i].nop ? 0 : insns[i].uops;
	for (p = 0; p < CTIL_MCA_MAXPORT; p++)
		pfree[p] = pload[p] = 0.0;

	while (ret < tot && cyc < (double)tot * 400.0 + 1000.0) {
		int budget = u->width, inwin = 0;
		/* retire in order */
		while (ret < disp && done[ret] <= cyc)
			ret++;
		/* dispatch in order */
		while (disp < tot && disp - ret < (uint32_t)u->rob) {
			const struct ctil_mca_insn *m = &insns[disp % n];
			int uo = m->nop ? 0 : (int)m->uops;
			if (uo > budget && budget < u->width)
				break;
			budget -= uo;
			disp++;
			if (budget <= 0)
				break;
		}
		/* issue, oldest first */
		while (first < disp && left[first] == 0)
			first++;
		for (i = first; i < disp && inwin < u->sched; i++) {
			const struct ctil_mca_insn *m = &insns[i % n];
			uint32_t it = i / n;
			int ready = 1, np;
			if (left[i] == 0)
				continue;
			inwin++;
			for (k = 0; k < CTIL_MCA_MAXDEP && ready; k++) {
				int32_t d = m->dep[k];
				uint32_t gi;
				if (d < 0)
					continue;
				if (m->carried[k]) {
					if (it == 0)
						continue;
					gi = (it - 1) * n + (uint32_t)d;
				} else {
					gi = it * n + (uint32_t)d;
				}
				if (gi >= disp || done[gi] > cyc)
					ready = 0;
			}
			if (!ready)
				continue;
			np = popc16(m->ports);
			while (left[i] > 0) {
				int best = -1;
				double occ;
				for (p = 0; p < CTIL_MCA_MAXPORT; p++) {
					if (((m->ports >> p) & 1u) && pfree[p] <= cyc &&
					    (best < 0 || pload[p] < pload[best]))
						best = p;
				}
				if (best < 0)
					break;
				if (done[i] >= HUGE_VAL / 2.0)
					done[i] = cyc + (m->lat > 0.0f ? m->lat : 1.0f);
				if (mainleft[i]) {
					for (p = 0; p < CTIL_MCA_MAXPORT; p++) {
						if ((m->ports >> p) & 1u)
							break;
					}
					if (p >= CTIL_MCA_MAXPORT || pfree[p] > cyc)
						break;
					best = p;
					occ = m->rtp;
					mainleft[i] = 0;
				} else if (unit_bound(m)) {
					occ = 1.0;
				} else {
					occ = m->rtp * np / (m->uops ? m->uops : 1);
					if (occ < 1.0)
						occ = 1.0;
				}
				pfree[best] = cyc + occ;
				pload[best] += occ;
				left[i]--;
			}
		}
		cyc += 1.0;
	}

	if (loop) {
		for (i = (MCA_LFROM - 1) * n; i < MCA_LFROM * n; i++) {
			if (done[i] > t_from)
				t_from = done[i];
		}
		for (i = (iters - 1) * n; i < tot; i++) {
			if (done[i] > t_to)
				t_to = done[i];
		}
		r->cycles = (t_to - t_from) / (double)(iters - MCA_LFROM);
	} else {
		for (i = 0; i < tot; i++) {
			if (done[i] > r->cycles && done[i] < HUGE_VAL)
				r->cycles = done[i];
		}
	}
	free(done);
	free(left);
	free(mainleft);

	r->uops = fe_uops;
	r->fe_bound = fe_uops / (double)u->width;
	mca_pressure(insns, n, r->pressure);
	r->busiest = 0;
	for (p = 0; p < CTIL_MCA_MAXPORT; p++) {
		if (r->pressure[p] > r->pressure[r->busiest])
			r->busiest = p;
	}
	r->port_bound = r->pressure[r->busiest];
	r->lat_bound = mca_latency_bound(insns, n, loop);
	r->limit = mca_pick_limit(r->lat_bound, r->port_bound, r->fe_bound);
}

double ctil_mca_dag_cost(const struct ctil_mca_uarch *u,
                         const struct ctil_mca_insn *insns, uint32_t n,
                         struct ctil_mca_res *r)
{
	struct ctil_mca_res tmp;
	struct ctil_mca_res *out = r ? r : &tmp;
	uint32_t k;
	int p;
	double c = 0.0, uops = 0.0, lat, ov, win;

	memset(out, 0, sizeof *out);
	if (n == 0 || !u || u->width <= 0 || u->rob <= 0 || u->sched <= 0)
		return 0.0;

	mca_pressure(insns, n, out->pressure);
	out->busiest = 0;
	for (p = 0; p < CTIL_MCA_MAXPORT; p++) {
		if (out->pressure[p] > out->pressure[out->busiest])
			out->busiest = p;
	}
	out->port_bound = out->pressure[out->busiest];
	if (out->port_bound > c)
		c = out->port_bound;

	for (k = 0; k < n; k++) {
		if (!insns[k].nop)
			uops += insns[k].uops;
	}
	out->uops = uops;
	out->fe_bound = uops / (double)u->width;
	if (out->fe_bound > c)
		c = out->fe_bound;

	lat = mca_latency_bound(insns, n, 0);
	out->lat_bound = lat;
	win = u->sched < u->rob ? (double)u->sched : (double)u->rob;
	ov = uops > 0.0 ? win / uops : 1.0;
	if (ov < 1.0)
		ov = 1.0;
	if (lat / ov > c)
		c = lat / ov;

	out->cycles = c;
	out->limit = mca_pick_limit(out->lat_bound, out->port_bound, out->fe_bound);
	return c;
}

/* Sethi-Ullman over one node: the operands' needs CN (and HOLD, 1 when an
 * operand's value takes a register of the class) in the order of
 * CN - HOLD, the larger first (stable) -> the registers of the class the
 * node needs */
static int su_need(int *cn, int *hold, int k, int self)
{
	int a, b, need = 0, held = 0;

	for (a = 1; a < k; a++)
		for (b = a; b > 0 && cn[b] - hold[b] > cn[b - 1] - hold[b - 1]; b--) {
			int t = cn[b];
			cn[b] = cn[b - 1];
			cn[b - 1] = t;
			t = hold[b];
			hold[b] = hold[b - 1];
			hold[b - 1] = t;
		}
	for (a = 0; a < k; a++) {
		if (held + cn[a] > need)
			need = held + cn[a];
		held += hold[a];
	}
	/* no floor of HELD: an operand needs at least what it holds */
	if (self && need < 1)
		need = 1;
	return need;
}

void ctil_mca_live(const struct ctil_mca_insn *insns, uint32_t n,
                   int live[CTIL_MCA_MAXCLASS])
{
	int *need, c;
	uint8_t *seen;
	uint32_t i;

	for (c = 0; c < CTIL_MCA_MAXCLASS; c++)
		live[c] = 0;
	if (n == 0)
		return;
	need = mca_calloc((size_t)n * CTIL_MCA_MAXCLASS, sizeof *need);
	seen = mca_calloc(n, 1);
	for (i = 0; i < n; i++) {
		int32_t ds[CTIL_MCA_MAXDEP];
		int nd = 0, k, j;
		for (k = 0; k < CTIL_MCA_MAXDEP; k++) {
			int32_t d = insns[i].dep[k];
			if (d < 0 || insns[i].carried[k] || (uint32_t)d >= i)
				continue;
			for (j = 0; j < nd && ds[j] != d; j++)
				;
			if (j == nd)
				ds[nd++] = d;
		}
		for (c = 1; c < CTIL_MCA_MAXCLASS; c++) {
			int cn[CTIL_MCA_MAXDEP], hold[CTIL_MCA_MAXDEP];
			for (j = 0; j < nd; j++) {
				hold[j] = insns[ds[j]].cls == c;
				/* a value read before is in its register: it needs only that */
				cn[j] = seen[ds[j]] ? hold[j] : need[(size_t)ds[j] * CTIL_MCA_MAXCLASS + (size_t)c];
			}
			need[(size_t)i * CTIL_MCA_MAXCLASS + (size_t)c] = su_need(cn, hold, nd, insns[i].cls == c);
			if (need[(size_t)i * CTIL_MCA_MAXCLASS + (size_t)c] > live[c])
				live[c] = need[(size_t)i * CTIL_MCA_MAXCLASS + (size_t)c];
		}
		for (j = 0; j < nd; j++)
			seen[ds[j]] = 1;
	}
	free(seen);
	free(need);
}

double ctil_mca_dag_cost_regs(const struct ctil_mca_uarch *u,
                              const struct ctil_mca_insn *insns, uint32_t n,
                              const struct ctil_mca_regs *regs,
                              struct ctil_mca_res *r)
{
	struct ctil_mca_res tmp;
	struct ctil_mca_res *out = r ? r : &tmp;
	double c = ctil_mca_dag_cost(u, insns, n, out), uops, win, ov, lat;
	int k, spills = 0;

	ctil_mca_live(insns, n, out->live);
	out->spills = 0;
	if (!regs || c <= 0.0)
		return c;
	for (k = 1; k < CTIL_MCA_MAXCLASS; k++)
		if (regs->nreg[k] > 0 && out->live[k] > regs->nreg[k])
			spills += out->live[k] - regs->nreg[k];
	if (spills == 0)
		return c;
	/* each spill: a store and a reload, more uops for the front end and a
	 * smaller window over the critical path, and SPILL cycles */
	uops = out->uops + 2.0 * spills;
	out->uops = uops;
	out->fe_bound = uops / (double)u->width;
	win = u->sched < u->rob ? (double)u->sched : (double)u->rob;
	ov = win / uops;
	if (ov < 1.0)
		ov = 1.0;
	lat = out->lat_bound / ov;
	c = out->port_bound;
	if (out->fe_bound > c)
		c = out->fe_bound;
	if (lat > c)
		c = lat;
	c += (double)spills * (regs->spill > 0.0f ? regs->spill : 0.0f);
	out->spills = spills;
	out->cycles = c;
	out->limit = mca_pick_limit(out->lat_bound, out->port_bound, out->fe_bound);
	return c;
}

#ifndef CTIL_MCA_STANDALONE

#include "lisp.h"

#define A0 car(args)
#define A1 car(cdr(args))
#define A2 car(cdr(cdr(args)))
#define A3 car(cdr(cdr(cdr(args))))
#define A4 car(cdr(cdr(cdr(cdr(args)))))
#define A5 car(cdr(cdr(cdr(cdr(cdr(args))))))
#define DEF(name) static L name(L args, L form)

static int64_t mca_i64_arg(L x, const char *what, L form)
{
	if (!INTP(x) || !iv_fits_i64(INT_IV(x)))
		ctil_error(form, "%%mca: %s must be an integer, got %s", what, print_to_string(x, 1));
	return iv_to_i64(INT_IV(x));
}

static double mca_num_arg(L x, const char *what, L form)
{
	if (INTP(x))
		return iv_to_double(INT_IV(x));
	if (KIND(x) == K_FLT)
		return FLT_V(x);
	ctil_error(form, "%%mca: %s must be a number, got %s", what, print_to_string(x, 1));
}

static size_t mca_seq_len(L s, const char *what, L form)
{
	if (KIND(s) == K_VEC)
		return VEC_N(s);
	if (LISTP(s)) {
		int n = list_length(s);
		if (n < 0)
			ctil_error(form, "%%mca: %s is not a proper list", what);
		return (size_t)n;
	}
	ctil_error(form, "%%mca: %s must be a list or vector, got %s", what, print_to_string(s, 1));
}

/* Unpack a list or vector of length 7, 10 or 11 into fields[0..10]. */
static size_t mca_unpack_fields(L entry, L *fields, size_t maxf, L form)
{
	size_t n = 0;
	if (KIND(entry) == K_VEC) {
		n = VEC_N(entry);
		if (n > maxf)
			ctil_error(form, "%%mca: instruction entry has %zu elements", n);
		memcpy(fields, VEC_P(entry), n * sizeof(L));
		return n;
	}
	if (LISTP(entry)) {
		L p = entry;
		while (CONSP(p)) {
			if (n >= maxf)
				ctil_error(form, "%%mca: instruction entry has too many elements");
			fields[n++] = CAR(p);
			p = CDR(p);
		}
		if (p != NIL)
			ctil_error(form, "%%mca: instruction entry is not a proper list");
		return n;
	}
	ctil_error(form, "%%mca: instruction entry must be a list or vector, got %s",
	           print_to_string(entry, 1));
}

static void mca_parse_uarch(L w, L rob, L sched, L nport,
                            struct ctil_mca_uarch *u, L form)
{
	int64_t vw = mca_i64_arg(w, "dispatch width", form);
	int64_t vr = mca_i64_arg(rob, "ROB size", form);
	int64_t vs = mca_i64_arg(sched, "scheduler size", form);
	int64_t vp = mca_i64_arg(nport, "port count", form);

	if (vw < 1 || vw > 1024)
		ctil_error(form, "%%mca: dispatch width out of range");
	if (vr < 1 || vr > 65536)
		ctil_error(form, "%%mca: ROB size out of range");
	if (vs < 1 || vs > 65536)
		ctil_error(form, "%%mca: scheduler size out of range");
	if (vp < 1 || vp > CTIL_MCA_MAXPORT)
		ctil_error(form, "%%mca: port count must be 1..%d", CTIL_MCA_MAXPORT);

	u->width = (int)vw;
	u->rob = (int)vr;
	u->sched = (int)vs;
	u->nport = (int)vp;
}

static int mca_flag_arg(L x)
{
	if (!truthy(x))
		return 0;
	if (INTP(x) && iv_sign(INT_IV(x)) == 0)
		return 0;
	return 1;
}

static struct ctil_mca_insn *mca_parse_insns(L seq, uint32_t *nout, int loop, L form)
{
	size_t n = mca_seq_len(seq, "insns", form);
	struct ctil_mca_insn *arr;
	L cur = seq;
	size_t i;

	*nout = (uint32_t)n;
	if (n == 0)
		return NULL;
	arr = mca_calloc(n, sizeof *arr);

	for (i = 0; i < n; i++) {
		L entry = KIND(seq) == K_VEC ? VEC_P(seq)[i] : CAR(cur);
		L f[12];
		size_t nf;
		int64_t uops, ports;
		int k;

		if (KIND(seq) != K_VEC)
			cur = CDR(cur);
		nf = mca_unpack_fields(entry, f, 12, form);
		if (nf != 7 && nf != 10 && nf != 11 && nf != 12) {
			free(arr);
			ctil_error(form, "%%mca: instruction %zu must have 7, 10, 11 or 12 fields, got %zu", i, nf);
		}
		arr[i].lat = (float)mca_num_arg(f[0], "lat", form);
		arr[i].rtp = (float)mca_num_arg(f[1], "rtp", form);
		uops = mca_i64_arg(f[2], "uops", form);
		ports = mca_i64_arg(f[3], "ports", form);
		if (uops < 0 || uops > 255) {
			free(arr);
			ctil_error(form, "%%mca: instruction %zu uops out of range", i);
		}
		if (ports < 0 || ports >= (1LL << CTIL_MCA_MAXPORT)) {
			free(arr);
			ctil_error(form, "%%mca: instruction %zu port mask out of range", i);
		}
		arr[i].uops = (uint8_t)uops;
		arr[i].ports = (uint16_t)ports;
		arr[i].nop = (nf >= 11 && mca_flag_arg(f[10])) ? 1 : 0;
		if (nf == 12) {
			int64_t cls = mca_i64_arg(f[11], "class", form);
			if (cls < 0 || cls >= CTIL_MCA_MAXCLASS) {
				free(arr);
				ctil_error(form, "%%mca: instruction %zu class must be 0..%d", i, CTIL_MCA_MAXCLASS - 1);
			}
			arr[i].cls = (uint8_t)cls;
		}
		if (!arr[i].nop && arr[i].ports == 0) {
			free(arr);
			ctil_error(form, "%%mca: instruction %zu has empty port mask", i);
		}
		for (k = 0; k < CTIL_MCA_MAXDEP; k++) {
			int64_t d = mca_i64_arg(f[4 + k], "dep", form);
			int car_flag = (nf >= 10 && mca_flag_arg(f[7 + k])) ? 1 : 0;
			if (d < -1 || d >= (int64_t)n) {
				free(arr);
				ctil_error(form, "%%mca: instruction %zu dep %d out of range", i, k);
			}
			if (d >= 0 && !car_flag && d >= (int64_t)i) {
				free(arr);
				ctil_error(form, "%%mca: instruction %zu non-carried dep %d must precede it", i, k);
			}
			if (d >= 0 && car_flag && !loop) {
				free(arr);
				ctil_error(form, "%%mca: instruction %zu carried dep in non-loop block", i);
			}
			arr[i].dep[k] = (int32_t)d;
			arr[i].carried[k] = (uint8_t)car_flag;
		}
	}
	return arr;
}

static L mca_limit_kw(int lim)
{
	switch (lim) {
	case CTIL_MCA_LIM_LAT:  return intern(":LATENCY");
	case CTIL_MCA_LIM_PORT: return intern(":PORT");
	default:                return intern(":FRONTEND");
	}
}

/* (%mca-run width rob sched nport insns loop)
 * -> (cycles lat-bound port-bound fe-bound uops busiest limit pressure-vec) */
DEF(p_mca_run)
{
	struct ctil_mca_uarch u;
	struct ctil_mca_insn *arr;
	struct ctil_mca_res r;
	uint32_t n = 0;
	int loop = mca_flag_arg(A5);
	L pvec, res;
	int p;

	mca_parse_uarch(A0, A1, A2, A3, &u, form);
	arr = mca_parse_insns(A4, &n, loop, form);
	ctil_mca_run(&u, arr, n, loop, &r);
	free(arr);

	pvec = mk_vec((size_t)u.nport, NIL);
	for (p = 0; p < u.nport; p++)
		VEC_P(pvec)[p] = mk_flt(r.pressure[p], 1);

	res = cons(pvec, NIL);
	res = cons(mca_limit_kw(r.limit), res);
	res = cons(mk_int64(r.busiest), res);
	res = cons(mk_flt(r.uops, 1), res);
	res = cons(mk_flt(r.fe_bound, 1), res);
	res = cons(mk_flt(r.port_bound, 1), res);
	res = cons(mk_flt(r.lat_bound, 1), res);
	res = cons(mk_flt(r.cycles, 1), res);
	return res;
}

/* REGS: (spill n1 n2 n3), the cycles of a spill and the registers of
 * classes 1 to 3 (0: no limit) */
static void mca_parse_regs(L x, struct ctil_mca_regs *g, L form)
{
	L p = x;
	int c;

	memset(g, 0, sizeof *g);
	if (!CONSP(p))
		ctil_error(form, "%%mca: registers must be (spill n1 n2 n3), got %s", print_to_string(x, 1));
	g->spill = (float)mca_num_arg(CAR(p), "spill", form);
	p = CDR(p);
	for (c = 1; c < CTIL_MCA_MAXCLASS; c++) {
		int64_t k;
		if (!CONSP(p))
			ctil_error(form, "%%mca: registers must be (spill n1 n2 n3), got %s", print_to_string(x, 1));
		k = mca_i64_arg(CAR(p), "register count", form);
		if (k < 0 || k > 4096)
			ctil_error(form, "%%mca: register count out of range");
		g->nreg[c] = (int)k;
		p = CDR(p);
	}
	if (g->spill < 0.0f)
		ctil_error(form, "%%mca: spill cycles must not be negative");
}

/* (%mca-dag-cost width rob sched nport insns [regs])
 * -> (dag-cost lat-bound port-bound fe-bound uops busiest live spills): LIVE
 * the most values of classes 1 to 3 live at once, SPILLS the values past
 * REGS (0 with no REGS: the cost is then the plain DAG cost) */
DEF(p_mca_dag_cost)
{
	struct ctil_mca_uarch u;
	struct ctil_mca_insn *arr;
	struct ctil_mca_res r;
	struct ctil_mca_regs g;
	uint32_t n = 0;
	L res, live = NIL;
	int c;

	mca_parse_uarch(A0, A1, A2, A3, &u, form);
	arr = mca_parse_insns(A4, &n, 0, form);
	if (A5 != NIL)
		mca_parse_regs(A5, &g, form);
	ctil_mca_dag_cost_regs(&u, arr, n, A5 != NIL ? &g : NULL, &r);
	free(arr);

	for (c = CTIL_MCA_MAXCLASS - 1; c >= 1; c--)
		live = cons(mk_int64(r.live[c]), live);
	res = cons(mk_int64(r.spills), NIL);
	res = cons(live, res);
	res = cons(mk_int64(r.busiest), res);
	res = cons(mk_flt(r.uops, 1), res);
	res = cons(mk_flt(r.fe_bound, 1), res);
	res = cons(mk_flt(r.port_bound, 1), res);
	res = cons(mk_flt(r.lat_bound, 1), res);
	res = cons(mk_flt(r.cycles, 1), res);
	return res;
}

void mca_init(void)
{
	defprim("%MCA-RUN", p_mca_run, 6, 6);
	defprim("%MCA-DAG-COST", p_mca_dag_cost, 5, 6);
}

#endif /* CTIL_MCA_STANDALONE */

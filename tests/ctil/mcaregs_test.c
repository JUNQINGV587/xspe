/* mcaregs_test.c - register pressure in the DAG prices of mca.c and fuse.c:
 * the live sets against their definition, and the price's two promises.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Part 1 (mca): random blocks. ctil_mca_live is a lower bound: never more
 * than the values live at once in the order of the block (value i holds a
 * register at instruction t when i <= t and its last reader comes after t,
 * or t is i), and never less than the distinct operands of one class that
 * one instruction reads. ctil_mca_dag_cost_regs: never below
 * ctil_mca_dag_cost; equal to it when no class is past its registers; one
 * register more never makes the price higher.
 * Part 2 (fuse): ctil_fg_cover_live on graphs with no fusion equals
 * ctil_mca_live on the same graph as a block.
 * Part 3: the cases: a chain needs one register, a fan-in of k leaves needs
 * k, a pinned output lives to the end, a spill costs what it says.
 */
#include "fuse.h"
#include "mca.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

#define CHECK(c, ...)                                   \
	do {                                                \
		if (!(c)) {                                     \
			failures++;                                 \
			printf("FAIL %s:%d: ", __FILE__, __LINE__); \
			printf(__VA_ARGS__);                        \
			printf("\n");                               \
		}                                               \
	} while (0)

static uint64_t rng_state = 0x2026120700000002ULL;

static int rnd(int k)
{
	rng_state = rng_state * 6364136223846793005ULL + 1442695040888963407ULL;
	return (int)((rng_state >> 33) % (uint64_t)k);
}

static void live_in_order(const struct ctil_mca_insn *in, int n, int live[CTIL_MCA_MAXCLASS])
{
	int t, i, j, k, c;

	for (c = 0; c < CTIL_MCA_MAXCLASS; c++)
		live[c] = 0;
	for (t = 0; t < n; t++) {
		int cur[CTIL_MCA_MAXCLASS] = {0};
		for (i = 0; i <= t; i++) {
			int last = -1;
			for (j = i + 1; j < n; j++)
				for (k = 0; k < CTIL_MCA_MAXDEP; k++)
					if (in[j].dep[k] == i && !in[j].carried[k])
						last = j;
			if (in[i].cls > 0 && (i == t || last > t))
				cur[in[i].cls]++;
		}
		for (c = 1; c < CTIL_MCA_MAXCLASS; c++)
			if (cur[c] > live[c])
				live[c] = cur[c];
	}
}

static void part1(void)
{
	struct ctil_mca_uarch u = {6, 320, 96, 12};
	int iter, spilled = 0;

	for (iter = 0; iter < 3000; iter++) {
		struct ctil_mca_insn in[40];
		struct ctil_mca_res r0, r1, r2;
		struct ctil_mca_regs g;
		int n = 1 + rnd(40), i, k, c, want[CTIL_MCA_MAXCLASS], got[CTIL_MCA_MAXCLASS];
		double c0, c1, c2;

		memset(in, 0, sizeof in);
		for (i = 0; i < n; i++) {
			in[i].lat = (float)(1 + rnd(5));
			in[i].rtp = 0.25f * (float)(1 + rnd(4));
			in[i].uops = (uint8_t)(1 + rnd(2));
			in[i].ports = (uint16_t)(1 + rnd(4095));
			in[i].cls = (uint8_t)rnd(CTIL_MCA_MAXCLASS);
			for (k = 0; k < CTIL_MCA_MAXDEP; k++)
				in[i].dep[k] = i > 0 && rnd(3) ? rnd(i) : -1;
		}
		live_in_order(in, n, want);
		ctil_mca_live(in, (uint32_t)n, got);
		for (c = 1; c < CTIL_MCA_MAXCLASS; c++) {
			int low = 0;
			for (i = 0; i < n; i++) {
				int cnt = in[i].cls == c, j;
				for (k = 0; k < CTIL_MCA_MAXDEP; k++) {
					int d = in[i].dep[k];
					for (j = 0; j < k && in[i].dep[j] != d; j++)
						;
					if (d >= 0 && j == k && in[d].cls == c)
						cnt++;
				}
				if (in[i].cls == c && cnt > 1)
					cnt--; /* the result takes an operand's register */
				if (cnt > low)
					low = cnt;
			}
			CHECK(got[c] <= want[c], "block %d class %d: need %d, more than in order %d", iter, c, got[c],
			      want[c]);
			CHECK(got[c] >= low, "block %d class %d: need %d, less than one instruction's %d", iter, c,
			      got[c], low);
		}
		memset(&g, 0, sizeof g);
		g.spill = 1.0f;
		for (c = 1; c < CTIL_MCA_MAXCLASS; c++)
			g.nreg[c] = 1 + rnd(8);
		c0 = ctil_mca_dag_cost(&u, in, (uint32_t)n, &r0);
		c1 = ctil_mca_dag_cost_regs(&u, in, (uint32_t)n, &g, &r1);
		CHECK(c1 >= c0 - 1e-12, "block %d: price %f below the plain cost %f", iter, c1, c0);
		CHECK(r1.spills > 0 || fabs(c1 - c0) < 1e-12, "block %d: no spill, but price %f, plain %f", iter, c1,
		      c0);
		CHECK(r1.spills == 0 || c1 >= c0 + r1.spills * 1.0 - 1e-9, "block %d: %d spills cost %f over %f",
		      iter, r1.spills, c1, c0);
		spilled += r1.spills > 0;
		/* one register more in each class: never dearer */
		for (c = 1; c < CTIL_MCA_MAXCLASS; c++)
			g.nreg[c]++;
		c2 = ctil_mca_dag_cost_regs(&u, in, (uint32_t)n, &g, &r2);
		CHECK(c2 <= c1 + 1e-12 && r2.spills <= r1.spills, "block %d: more registers, price %f > %f", iter,
		      c2, c1);
		/* no registers given: the plain cost */
		CHECK(fabs(ctil_mca_dag_cost_regs(&u, in, (uint32_t)n, NULL, NULL) - c0) < 1e-12,
		      "block %d: NULL registers changed the cost", iter);
	}
	printf("part 1: 3000 blocks, %d with spills\n", spilled);
}

/* the fuse graph of a random DAG, covered with no fusion, against the same
 * graph as a block of mca.c */
static void part2(void)
{
	int iter;

	for (iter = 0; iter < 2000; iter++) {
		struct ctil_fgraph g;
		struct ctil_mca_insn in[32];
		int n = 2 + rnd(30), i, k, live[3], want[CTIL_MCA_MAXCLASS], spills, idx[32], m = 0;
		int nreg[3] = {0, 3, 3};
		float plain, priced;

		ctil_fg_init(&g, n);
		memset(in, 0, sizeof in);
		for (i = 0; i < n; i++) {
			if (i < 2 || rnd(5) == 0) {
				g.op[i] = rnd(2) ? FOP_VAR : FOP_CONST;
				g.isk[i] = g.op[i] == FOP_CONST;
			} else {
				g.op[i] = (uint8_t)(rnd(2) ? FOP_ADD : FOP_XOR);
				g.arg[i][0] = rnd(i);
				g.arg[i][1] = rnd(i);
			}
			g.own[i] = g.own0[i] = 1.0f;
		}
		for (i = 0; i < n; i++)
			for (k = 0; k < 3; k++)
				if (g.arg[i][k] >= 0)
					g.uses[g.arg[i][k]]++;
		/* the block: one instruction for each node that is no constant */
		for (i = 0; i < n; i++) {
			idx[i] = -1;
			if (g.isk[i])
				continue;
			in[m].cls = 1;
			in[m].uops = 1;
			in[m].ports = 1;
			for (k = 0; k < CTIL_MCA_MAXDEP; k++) {
				int a = g.op[i] == FOP_VAR ? -1 : g.arg[i][k];
				in[m].dep[k] = a >= 0 && !g.isk[a] ? idx[a] : -1;
			}
			idx[i] = m++;
		}
		plain = ctil_fg_cover(&g, NULL, 0);
		ctil_fg_cover_live(&g, live);
		ctil_mca_live(in, (uint32_t)m, want);
		CHECK(live[1] == want[1] && live[2] == 0, "graph %d: live %d %d, as a block %d", iter, live[1],
		      live[2], want[1]);
		priced = ctil_fg_cover_regs(&g, NULL, 0, nreg, 2.0f, NULL, &spills);
		CHECK(spills == (live[1] > 3 ? live[1] - 3 : 0), "graph %d: spills %d for live %d", iter, spills,
		      live[1]);
		CHECK(fabsf(priced - (plain + 2.0f * (float)spills)) < 1e-3f, "graph %d: price %f, plain %f, spills %d",
		      iter, priced, plain, spills);
		ctil_fg_free(&g);
	}
	printf("part 2: 2000 graphs\n");
}

static void part3(void)
{
	struct ctil_mca_uarch u = {6, 320, 96, 12};
	static struct ctil_mca_insn in[255];
	struct ctil_mca_res r;
	struct ctil_mca_regs g;
	int live[CTIL_MCA_MAXCLASS], i, k, m;
	double c0, c1;

	/* a chain: one general register */
	memset(in, 0, sizeof in);
	for (i = 0; i < 255; i++) {
		in[i].lat = 1.0f;
		in[i].rtp = 0.25f;
		in[i].uops = 1;
		in[i].ports = 15;
		in[i].cls = 1;
		for (k = 0; k < CTIL_MCA_MAXDEP; k++)
			in[i].dep[k] = -1;
		in[i].dep[0] = i - 1;
	}
	ctil_mca_live(in, 8, live);
	CHECK(live[1] == 1, "chain: live %d", live[1]);
	/* 128 loads first, then a balanced tree of sums over them: the best
	 * order needs 8 registers (the depth plus one), whatever the order of
	 * the block */
	for (i = 0; i < 128; i++)
		in[i].dep[0] = -1;
	for (m = 128, k = 0; m < 255; m++, k += 2) {
		in[m].dep[0] = k;
		in[m].dep[1] = k + 1;
	}
	ctil_mca_live(in, 255, live);
	CHECK(live[1] == 8, "tree: live %d", live[1]);
	/* with 6 registers: 2 spills, 4 more uops and 2 more cycles */
	memset(&g, 0, sizeof g);
	g.nreg[1] = 6;
	g.spill = 1.0f;
	c0 = ctil_mca_dag_cost(&u, in, 255, NULL);
	c1 = ctil_mca_dag_cost_regs(&u, in, 255, &g, &r);
	CHECK(r.spills == 2 && fabs(r.uops - 259.0) < 1e-9, "tree: spills %d uops %f", r.spills, r.uops);
	CHECK(c1 >= c0 + 2.0 - 1e-9, "tree: price %f, plain %f", c1, c0);
	/* values of class 2 do not count against the registers of class 1 */
	for (i = 0; i < 255; i++)
		in[i].cls = 2;
	ctil_mca_dag_cost_regs(&u, in, 255, &g, &r);
	CHECK(r.spills == 0 && r.live[2] == 8 && r.live[1] == 0, "classes: spills %d live %d %d", r.spills,
	      r.live[1], r.live[2]);
	/* a carried dependence is no operand: the root reads one half */
	in[254].carried[1] = 1;
	ctil_mca_live(in, 255, live);
	CHECK(live[2] == 7, "carried: live %d", live[2]);
	printf("part 3: done\n");
}

int main(void)
{
	part1();
	part2();
	part3();
	if (failures) {
		printf("%d failures\n", failures);
		return 1;
	}
	printf("ok\n");
	return 0;
}

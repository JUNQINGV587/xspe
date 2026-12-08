/* SPDX-License-Identifier: GPL-3.0-or-later */
/* the sizes of ctil's C for a kit, made by the preprocessor: 200,000
 * objects at file scope, each named once in a function (a name and its
 * definition are found in one step, however many come before them), and a
 * function of 4,000 objects with short lives across 8,000 calls (the choice
 * of registers stays near linear). xcc -k on it, under a time limit
 * (tests/xcc/kitc.cmake): before these were linear it took 80 s where it
 * now takes 2. */
#define G1(p) int p;
#define G10(p) G1(p##0) G1(p##1) G1(p##2) G1(p##3) G1(p##4) G1(p##5) G1(p##6) G1(p##7) G1(p##8) G1(p##9)
#define G100(p) G10(p##0) G10(p##1) G10(p##2) G10(p##3) G10(p##4) G10(p##5) G10(p##6) G10(p##7) G10(p##8) G10(p##9)
#define G1K(p) G100(p##0) G100(p##1) G100(p##2) G100(p##3) G100(p##4) G100(p##5) G100(p##6) G100(p##7) G100(p##8) G100(p##9)
#define G10K(p) G1K(p##0) G1K(p##1) G1K(p##2) G1K(p##3) G1K(p##4) G1K(p##5) G1K(p##6) G1K(p##7) G1K(p##8) G1K(p##9)
#define G100K(p) G10K(p##0) G10K(p##1) G10K(p##2) G10K(p##3) G10K(p##4) G10K(p##5) G10K(p##6) G10K(p##7) G10K(p##8) G10K(p##9)
G100K(g)
G100K(h)

#define U1(p) s += p;
#define U10(p) U1(p##0) U1(p##1) U1(p##2) U1(p##3) U1(p##4) U1(p##5) U1(p##6) U1(p##7) U1(p##8) U1(p##9)
#define U100(p) U10(p##0) U10(p##1) U10(p##2) U10(p##3) U10(p##4) U10(p##5) U10(p##6) U10(p##7) U10(p##8) U10(p##9)
#define U1K(p) U100(p##0) U100(p##1) U100(p##2) U100(p##3) U100(p##4) U100(p##5) U100(p##6) U100(p##7) U100(p##8) U100(p##9)
#define U10K(p) U1K(p##0) U1K(p##1) U1K(p##2) U1K(p##3) U1K(p##4) U1K(p##5) U1K(p##6) U1K(p##7) U1K(p##8) U1K(p##9)
#define U100K(p) U10K(p##0) U10K(p##1) U10K(p##2) U10K(p##3) U10K(p##4) U10K(p##5) U10K(p##6) U10K(p##7) U10K(p##8) U10K(p##9)

int
sum(void)
{
	int s = 0;

	U100K(g)
	U100K(h)
	return s;
}

int f(int);

#define L1(p) { int p = f(1); s += f(p); }
#define L10(p) L1(p##0) L1(p##1) L1(p##2) L1(p##3) L1(p##4) L1(p##5) L1(p##6) L1(p##7) L1(p##8) L1(p##9)
#define L100(p) L10(p##0) L10(p##1) L10(p##2) L10(p##3) L10(p##4) L10(p##5) L10(p##6) L10(p##7) L10(p##8) L10(p##9)
#define L1K(p) L100(p##0) L100(p##1) L100(p##2) L100(p##3) L100(p##4) L100(p##5) L100(p##6) L100(p##7) L100(p##8) L100(p##9)

int
lives(void)
{
	int s = 0;

	L1K(a) L1K(b) L1K(c) L1K(d)
	return s;
}

int
f(int x)
{
	return x + 1;
}

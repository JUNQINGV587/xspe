/* engine.h - an engine: a part of ctil written in the static subset and lowered into ctil itself.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * ctil --emit OUT.c --engine NAME lowers the entries of engine NAME (core's DEFINE-ENGINE-ENTRY) and writes
 * after them a table for ctil's evaluator (engine.c): each entry's Lisp symbol, its arguments' and result's
 * integer types, and a call through one signature. The generated file includes this header, and nothing
 * here knows ctil's objects (lisp.h).
 */
#ifndef CTIL_ENGINE_H
#define CTIL_ENGINE_H

#include <stdint.h>

#define CTIL_ENGINE_ARGS 8 /* the most arguments an engine's entry takes */

/* an integer type: N for (unsigned-byte N), -N for (signed-byte N), N from 1 to 64 */
struct ctil_engine_entry {
	const char *package, *name; /* the Lisp function's symbol */
	int nargs;
	signed char args[CTIL_ENGINE_ARGS];
	signed char ret;
	uint64_t (*call)(const uint64_t *args); /* each argument and the result as their 64-bit two's complement */
};

struct ctil_engine {
	const char *name;   /* as (%engine 'name) names it, in upper case */
	const char *file;   /* the file of its entries, without its directory */
	const char *sha256; /* that file's bytes, in hex */
	int n;
	const struct ctil_engine_entry *entries;
};

/* a signed argument from its 64-bit two's complement, without C's implementation-defined conversion */
static inline int64_t ctil_engine_signed(uint64_t x)
{
	return x <= (uint64_t)INT64_MAX ? (int64_t)x : -(int64_t)(~x) - 1;
}

/* the engines this ctil was built with, ended by a null (stage 1: none; docs/ctil.md, "Engines") */
extern const struct ctil_engine *const ctil_engines[];

/* an engine's lowered code traps (ctilrt.h's <prefix>_trap): the evaluation that called it stops with an
 * error */
#if defined(__GNUC__)
__attribute__((noreturn))
#endif
void ctil_engine_trap(const char *engine, const char *what, const char *where);

#endif

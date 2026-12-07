/* SPDX-License-Identifier: GPL-3.0-or-later
   asmhl.c: the Compiler Explorer's colours for assembly. One set of rules for every ISA the kits read or write,
   by the shapes of the words, not by any ISA's tables:

     a comment          from ; # // or ! to the end of the line (# only where a word starts, so it is not
                        an immediate's, as in A64's #4)
     a label            a word with a colon after it, first on its line
     an address         a hex number first on its line, with a colon after it (the disassembly's)
     the mnemonic       the first other word of the line
     a directive        a word starting with . where the mnemonic would be
     a register         r0-r31, f, v, x, w, q, d, s, h, b, cr, a, t, ... with a number; rax and the other x86
                        names, xmm/ymm/zmm, sp, lr, ctr, pc and the like
     a number           decimal, 0x hex, $hex or a number after #, with a sign
     a string           in double quotes
     the rest           punctuation, symbols */
#include "port.h"
#include "asmhl.h"

#include <ctype.h>
#include <string.h>
#include <strings.h>

enum {
	HL_COMMENT = 0x5a7a5a,
	HL_LABEL = 0x8a1a1a,
	HL_ADDR = 0x6a6a6a,
	HL_MNEM = 0x10307a,
	HL_DIR = 0x1a6a6a,
	HL_REG = 0x6a2a8a,
	HL_NUM = 0xa05000,
	HL_STR = 0x2a7a2a,
	HL_BYTES = 0x8a8a8a,
	HL_PLAIN = 0x000000
};

static int wordch(int c) { return isalnum(c) || c == '_' || c == '.' || c == '$'; }

static int is_reg(const char *w, int n)
{
	static const char *const named[] = {
		"rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp", "rip", "eax", "ebx", "ecx", "edx", "esi", "edi",
		"ebp", "esp", "eip", "ax", "bx", "cx", "dx", "si", "di", "bp", "al", "bl", "cl", "dl", "ah", "bh", "ch",
		"dh", "sil", "dil", "bpl", "spl", "sp", "lr", "ctr", "pc", "xer", "fpscr", "cr", "msr", "zr", "xzr",
		"wzr", "nzcv", "fp", "gp", "ra", "zero", "hi", "lo", "sr", "usp", "ccr", "fs", "gs", "es", "ds", "ss",
		"cs", "a", "x", "y", "p", NULL};
	char low[16];
	if (n <= 0 || n >= (int)sizeof low)
		return 0;
	for (int i = 0; i < n; i++)
		low[i] = (char)tolower((unsigned char)w[i]);
	low[n] = 0;
	const char *s = low[0] == '%' ? low + 1 : low;
	for (int i = 0; named[i]; i++)
		if (!strcmp(s, named[i]))
			return 1;
	/* a prefix of letters, then digits, then at most a size letter: r12, r12d, xmm3, cr7, f31, v8, x29, w0, d0 */
	static const char *const pre[] = {"r", "f", "v", "x", "w", "q", "d", "s", "h", "b", "cr", "a", "t", "k",
					   "xmm", "ymm", "zmm", "mm", "st", "fr", "vr", "dr", "z", "p", "$", NULL};
	for (int i = 0; pre[i]; i++) {
		size_t k = strlen(pre[i]);
		if (strncmp(s, pre[i], k) || !isdigit((unsigned char)s[k]))
			continue;
		const char *e = s + k;
		while (isdigit((unsigned char)*e))
			e++;
		if (!*e || (!e[1] && strchr("dwbl", *e)))
			return 1;
	}
	return 0;
}

static int is_num(const char *w, int n)
{
	int i = 0;
	if (i < n && (w[i] == '#'))
		i++;
	if (i < n && (w[i] == '-' || w[i] == '+'))
		i++;
	if (i >= n)
		return 0;
	if (w[i] == '$' && i + 1 < n) {
		for (int k = i + 1; k < n; k++)
			if (!isxdigit((unsigned char)w[k]))
				return 0;
		return 1;
	}
	if (w[i] == '0' && i + 1 < n && (w[i + 1] == 'x' || w[i + 1] == 'X')) {
		if (i + 2 >= n)
			return 0;
		for (int k = i + 2; k < n; k++)
			if (!isxdigit((unsigned char)w[k]))
				return 0;
		return 1;
	}
	for (int k = i; k < n; k++)
		if (!isdigit((unsigned char)w[k]) && !(k == n - 1 && strchr("hH", w[k])))
			return 0;
	return 1;
}

void asm_colour(const char *line, int n, uint32_t *col, unsigned char *bold)
{
	for (int i = 0; i < n; i++)
		col[i] = HL_PLAIN, bold[i] = 0;
	int i = 0, seen_mnem = 0, first = 1;
	while (i < n) {
		char c = line[i];
		if (c == ';' || c == '!' || (c == '/' && i + 1 < n && line[i + 1] == '/') ||
		    (c == '#' && (i == 0 || isspace((unsigned char)line[i - 1])) &&
		     !(i + 1 < n && (isdigit((unsigned char)line[i + 1]) || line[i + 1] == '-')))) {
			for (; i < n; i++)
				col[i] = HL_COMMENT;
			break;
		}
		if (c == '"') {
			int s = i++;
			while (i < n && line[i] != '"')
				i += line[i] == '\\' ? 2 : 1;
			if (i < n)
				i++;
			for (int k = s; k < i && k < n; k++)
				col[k] = HL_STR;
			first = 0;
			continue;
		}
		if (wordch((unsigned char)c) || c == '%' || c == '#' || ((c == '-' || c == '+') && i + 1 < n &&
									    isdigit((unsigned char)line[i + 1]))) {
			int s = i++;
			while (i < n && wordch((unsigned char)line[i]))
				i++;
			int len = i - s;
			uint32_t k = HL_PLAIN;
			int b = 0;
			int colon = i < n && line[i] == ':';
			int hex = len > 0;
			for (int q = s; q < i; q++)
				hex &= isxdigit((unsigned char)line[q]) != 0;
			if (first && colon && hex && len >= 4) {
				k = HL_ADDR;
				/* the bytes after a disassembly's address: pairs of hex digits */
				int j = i + 1;
				while (j < n) {
					while (j < n && line[j] == ' ')
						j++;
					if (j + 1 < n && isxdigit((unsigned char)line[j]) && isxdigit((unsigned char)line[j + 1]) &&
					    (j + 2 >= n || line[j + 2] == ' ')) {
						col[j] = col[j + 1] = HL_BYTES;
						j += 2;
					} else
						break;
				}
				for (int q = s; q < i; q++)
					col[q] = k;
				col[i] = HL_ADDR;
				i = j > i + 1 ? j : i + 1;
				first = 0;
				continue;
			}
			if (first && colon && !seen_mnem) {
				k = HL_LABEL, b = 1;
			} else if (is_num(line + s, len)) {
				k = HL_NUM;
			} else if (is_reg(line + s, len)) {
				k = HL_REG;
			} else if (!seen_mnem) {
				k = line[s] == '.' ? HL_DIR : HL_MNEM;
				b = 1;
				seen_mnem = 1;
			}
			for (int q = s; q < i; q++)
				col[q] = k, bold[q] = (unsigned char)b;
			if (k == HL_LABEL && colon)
				col[i] = HL_LABEL, bold[i] = 1, i++;
			first = 0;
			continue;
		}
		i++;
	}
}

static int lisp_sym(char ch)
{
	return ch && !isspace((unsigned char)ch) && !strchr("()'`,\";", ch);
}

void lisp_colour(const char *line, int n, uint32_t *col, unsigned char *bold)
{
	int i = 0, def = 0; /* def: after a def-form's head, its name next */
	for (int k = 0; k < n; k++)
		col[k] = HL_PLAIN, bold[k] = 0;
	while (i < n) {
		char ch = line[i];
		if (ch == ';') {
			for (; i < n; i++)
				col[i] = HL_COMMENT;
			return;
		}
		if (ch == '"') {
			int j = i + 1;
			while (j < n && line[j] != '"')
				j += line[j] == '\\' ? 2 : 1;
			for (; i <= j && i < n; i++)
				col[i] = HL_STR;
			continue;
		}
		if (ch == '(' || ch == ')') {
			col[i++] = HL_ADDR;
			continue;
		}
		if (!lisp_sym(ch)) {
			i++;
			continue;
		}
		int j = i;
		while (j < n && lisp_sym(line[j]))
			j++;
		uint32_t c = HL_PLAIN;
		int b = 0;
		if (ch == ':')
			c = HL_REG;
		else if (isdigit((unsigned char)ch) || (ch == '#' && j > i + 1 && strchr("xXbBoO", line[i + 1])) ||
			 ((ch == '-' || ch == '+') && j > i + 1 && isdigit((unsigned char)line[i + 1])))
			c = HL_NUM;
		else if (def)
			c = HL_LABEL, b = 1, def = 0;
		else if (i > 0 && line[i - 1] == '(' && j - i > 3 && !strncasecmp(line + i, "def", 3))
			c = HL_MNEM, b = 1, def = 1;
		for (; i < j; i++)
			col[i] = c, bold[i] = (unsigned char)b;
	}
}

/* prin1 / princ in the style of a standard CL printer (*print-case* :upcase).
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include "lisp.h"

#include <ctype.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
	char *p;
	size_t n, cap;
} sbuf;

static void sb_putn(sbuf *b, const char *s, size_t n)
{
	if (b->n + n + 1 > b->cap) {
		b->cap = (b->n + n + 1) * 2;
		b->p = realloc(b->p, b->cap);
	}
	memcpy(b->p + b->n, s, n);
	b->n += n;
	b->p[b->n] = 0;
}

static void sb_puts(sbuf *b, const char *s) { sb_putn(b, s, strlen(s)); }
static void sb_putc(sbuf *b, char c) { sb_putn(b, &c, 1); }

static int sym_needs_bars(const char *s)
{
	const char *p = s;
	if (!*s)
		return 1;
	if (*p == ':')
		p++;
	for (; *p; p++) {
		unsigned char c = (unsigned char)*p;
		if (islower(c) || isspace(c) || strchr("()'\"`,;|\\#", c))
			return 1;
	}
	/* would read back as a number? */
	{
		const char *q = s;
		int digits = 0, other = 0;
		if (*q == '+' || *q == '-')
			q++;
		for (; *q; q++) {
			if (isdigit((unsigned char)*q))
				digits++;
			else if (*q != '.')
				other++;
		}
		if (digits && !other)
			return 1;
		if (!strcmp(s, "."))
			return 1;
	}
	return 0;
}

static void fmt_float(sbuf *b, double v, int dbl)
{
	char tmp[64], dig[32], out[96];
	int prec, ex, nd = 0, i, o = 0;
	const char *p;
	if (isnan(v) || isinf(v)) {
		sb_puts(b, isnan(v) ? "#<NaN>" : v > 0 ? "#<+Inf>" : "#<-Inf>");
		return;
	}
	for (prec = 1; prec <= 17; prec++) {
		snprintf(tmp, sizeof tmp, "%.*e", prec - 1, v);
		if (dbl ? strtod(tmp, NULL) == v : strtof(tmp, NULL) == (float)v)
			break;
	}
	p = tmp;
	if (*p == '-') {
		out[o++] = '-';
		p++;
	}
	for (; *p && *p != 'e'; p++)
		if (isdigit((unsigned char)*p))
			dig[nd++] = *p;
	ex = atoi(p + 1);
	while (nd > 1 && dig[nd - 1] == '0')
		nd--;
	dig[nd] = 0;
	if (v == 0)
		ex = 0;
	if (ex >= -3 && ex < 7) {
		if (ex < 0) {
			out[o++] = '0';
			out[o++] = '.';
			for (i = -1; i > ex; i--)
				out[o++] = '0';
			for (i = 0; i < nd; i++)
				out[o++] = dig[i];
		} else {
			for (i = 0; i <= ex; i++)
				out[o++] = i < nd ? dig[i] : '0';
			out[o++] = '.';
			if (nd > ex + 1)
				for (i = ex + 1; i < nd; i++)
					out[o++] = dig[i];
			else
				out[o++] = '0';
		}
		out[o] = 0;
		sb_puts(b, out);
		if (dbl)
			sb_puts(b, "d0");
		return;
	}
	out[o++] = dig[0];
	out[o++] = '.';
	if (nd > 1)
		for (i = 1; i < nd; i++)
			out[o++] = dig[i];
	else
		out[o++] = '0';
	o += sprintf(out + o, "%c%d", dbl ? 'd' : 'e', ex);
	sb_puts(b, out);
}

static void pr(sbuf *b, L x, int esc)
{
	char tmp[600];
	switch (x->kind) {
	case K_SYM:
		if (!esc) {
			const char *n = x->u.s.name;
			sb_puts(b, n[0] == ':' && n[1] ? n + 1 : n);
			break;
		}
		if (!x->u.s.home)
			sb_puts(b, "#:");
		else if (x->u.s.name[0] != ':') {
			/* a package prefix unless the symbol is accessible here */
			int st;
			pkg *cp = cur_pkg();
			const char *nm = x->u.s.name;
			if (pkg_find_symbol(cp, nm, strlen(nm), &st) != x) {
				sb_puts(b, x->u.s.home->name);
				sb_puts(b, (x->u.s.flags & SF_EXTERNAL) ? ":" : "::");
			}
		}
		if (sym_needs_bars(x->u.s.name)) {
			const char *p = x->u.s.name;
			if (*p == ':') {
				sb_putc(b, ':');
				p++;
			}
			sb_putc(b, '|');
			for (; *p; p++) {
				if (*p == '|' || *p == '\\')
					sb_putc(b, '\\');
				sb_putc(b, *p);
			}
			sb_putc(b, '|');
		} else
			sb_puts(b, x->u.s.name);
		break;
	case K_INT:
		sb_puts(b, iv_to_str(x->u.i, 10, tmp));
		break;
	case K_FLT:
		fmt_float(b, x->u.f.v, x->u.f.dbl);
		break;
	case K_STR:
		if (esc) {
			size_t i;
			sb_putc(b, '"');
			for (i = 0; i < x->u.str.n; i++) {
				char c = x->u.str.p[i];
				if (c == '"' || c == '\\')
					sb_putc(b, '\\');
				sb_putc(b, c);
			}
			sb_putc(b, '"');
		} else
			sb_putn(b, x->u.str.p, x->u.str.n);
		break;
	case K_CHR:
		if (esc) {
			int c = x->u.ch;
			sb_puts(b, "#\\");
			if (c == ' ')
				sb_puts(b, "Space");
			else if (c == '\n')
				sb_puts(b, "Newline");
			else if (c == '\t')
				sb_puts(b, "Tab");
			else if (c == '\r')
				sb_puts(b, "Return");
			else if (c == 0)
				sb_puts(b, "Nul");
			else
				sb_putc(b, (char)c);
		} else
			sb_putc(b, (char)x->u.ch);
		break;
	case K_CONS: {
		L h = CAR(x);
		if (CONSP(CDR(x)) && CDR(CDR(x)) == NIL &&
		    (h == S_QUOTE || h == S_FUNCTION || h == S_QUASI || h == S_UNQUOTE ||
		     h == S_UNQUOTE_SPLICING)) {
			sb_puts(b, h == S_QUOTE      ? "'"
				   : h == S_FUNCTION ? "#'"
				   : h == S_QUASI    ? "`"
				   : h == S_UNQUOTE  ? ","
						     : ",@");
			pr(b, CAR(CDR(x)), esc);
			break;
		}
		sb_putc(b, '(');
		for (;;) {
			pr(b, CAR(x), esc);
			x = CDR(x);
			if (x == NIL)
				break;
			if (!CONSP(x)) {
				sb_puts(b, " . ");
				pr(b, x, esc);
				break;
			}
			sb_putc(b, ' ');
		}
		sb_putc(b, ')');
		break;
	}
	case K_VEC: {
		size_t i;
		sb_puts(b, "#(");
		for (i = 0; i < x->u.vec.n; i++) {
			if (i)
				sb_putc(b, ' ');
			pr(b, x->u.vec.p[i], esc);
		}
		sb_putc(b, ')');
		break;
	}
	case K_PKG:
		sb_puts(b, "#<PACKAGE ");
		sb_puts(b, x->u.pk.p->name);
		sb_puts(b, ">");
		break;
	case K_PRIM:
		snprintf(tmp, sizeof tmp, "#<FUNCTION %s>", x->u.prim.name);
		sb_puts(b, tmp);
		break;
	case K_FN:
		sb_puts(b, "#<FUNCTION ");
		pr(b, x->u.fn.name ? x->u.fn.name : intern("LAMBDA"), esc);
		sb_putc(b, '>');
		break;
	case K_STRUCT: {
		size_t i;
		L names = x->u.st.type->u.s.plist;
		(void)names;
		sb_puts(b, "#S(");
		pr(b, x->u.st.type, esc);
		for (i = 0; i < x->u.st.n; i++) {
			sb_putc(b, ' ');
			pr(b, x->u.st.slots[i], esc);
		}
		sb_putc(b, ')');
		break;
	}
	}
}

/* the result is valid until the second next call (two rotating buffers) */
char *print_to_string(L x, int escape)
{
	static sbuf bufs[2];
	static int which;
	sbuf *b = &bufs[which ^= 1];
	b->n = 0;
	sb_puts(b, "");
	pr(b, x, escape);
	return b->p;
}

void prin1(FILE *f, L x) { fputs(print_to_string(x, 1), f); }
void princ(FILE *f, L x) { fputs(print_to_string(x, 0), f); }

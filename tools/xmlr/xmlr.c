/* SPDX-License-Identifier: GPL-3.0-or-later */
/* xmlr: the small XML reader the generators share (xmlr.h). */
#include "xmlr.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *p, *pend, *what;
static int line = 1;

static void xml_die(const char *why)
{
	fprintf(stderr, "%s line %d: %s\n", what, line, why);
	exit(1);
}

static void *xrealloc(void *q, size_t n)
{
	q = realloc(q, n ? n : 1);
	if (!q)
		xml_die("out of memory");
	return q;
}

static char *xstrndup(const char *s, size_t n)
{
	char *q = xrealloc(NULL, n + 1);
	memcpy(q, s, n);
	q[n] = 0;
	return q;
}

static void adv(size_t n)
{
	while (n-- && p < pend)
		if (*p++ == '\n')
			line++;
}

static int at(const char *s)
{
	size_t n = strlen(s);
	return (size_t)(pend - p) >= n && !memcmp(p, s, n);
}

static void skip_past(const char *s)
{
	while (p < pend && !at(s))
		adv(1);
	if (p >= pend)
		xml_die("unterminated construct");
	adv(strlen(s));
}

static char *decode(const char *s, size_t n)
{
	static const char *const ent[][2] = {
		{"&lt;", "<"}, {"&gt;", ">"}, {"&amp;", "&"}, {"&quot;", "\""}, {"&apos;", "'"}};
	char *o = xrealloc(NULL, n + 1), *q = o;
	size_t i = 0;
	while (i < n) {
		if (s[i] == '&') {
			size_t k;
			for (k = 0; k < 5; k++) {
				size_t m = strlen(ent[k][0]);
				if (n - i >= m && !memcmp(s + i, ent[k][0], m)) {
					*q++ = ent[k][1][0];
					i += m;
					break;
				}
			}
			if (k == 5)
				xml_die("unknown entity");
		} else
			*q++ = s[i++];
	}
	*q = 0;
	return o;
}

static X *new_node(void)
{
	X *x = xrealloc(NULL, sizeof *x);
	memset(x, 0, sizeof *x);
	x->line = line;
	return x;
}

static void add_kid(X *x, X *k)
{
	x->kid = xrealloc(x->kid, (x->nkid + 1) * sizeof *x->kid);
	x->kid[x->nkid++] = k;
}

static void skip_ws(void)
{
	while (p < pend && isspace((unsigned char)*p))
		adv(1);
}

static char *name_tok(void)
{
	const char *s = p;
	while (p < pend && (isalnum((unsigned char)*p) || strchr("_-:.", *p)))
		adv(1);
	if (p == s)
		xml_die("name expected");
	return xstrndup(s, (size_t)(p - s));
}

/* at the '<' of a start tag: the element and everything inside it */
static X *parse_elem(void)
{
	X *x = new_node();
	adv(1);
	x->tag = name_tok();
	for (;;) {
		char *n, q;
		const char *s;
		skip_ws();
		if (at("/>")) {
			adv(2);
			return x;
		}
		if (at(">")) {
			adv(1);
			break;
		}
		n = name_tok();
		skip_ws();
		if (!at("="))
			xml_die("= expected");
		adv(1);
		skip_ws();
		q = *p;
		if (q != '"' && q != '\'')
			xml_die("quote expected");
		adv(1);
		s = p;
		while (p < pend && *p != q)
			adv(1);
		x->attr = xrealloc(x->attr, (x->nattr + 2) * sizeof *x->attr);
		x->attr[x->nattr++] = n;
		x->attr[x->nattr++] = decode(s, (size_t)(p - s));
		adv(1);
	}
	for (;;) {
		if (p >= pend)
			xml_die("unterminated element");
		if (at("<!--")) {
			skip_past("-->");
		} else if (at("</")) {
			adv(2);
			free(name_tok());
			skip_ws();
			adv(1);
			return x;
		} else if (at("<")) {
			add_kid(x, parse_elem());
		} else {
			const char *s = p;
			X *t = new_node();
			while (p < pend && *p != '<')
				adv(1);
			t->text = decode(s, (size_t)(p - s));
			add_kid(x, t);
		}
	}
}

X *parse_xml(const char *buf, size_t n, const char *name)
{
	p = buf;
	pend = buf + n;
	what = name;
	line = 1;
	for (;;) {
		skip_ws();
		if (at("<?"))
			skip_past("?>");
		else if (at("<!--"))
			skip_past("-->");
		else if (at("<!"))
			skip_past(">");
		else if (at("<"))
			return parse_elem();
		else
			xml_die("element expected");
	}
}

const char *attr(const X *x, const char *name)
{
	size_t i;
	for (i = 0; i + 1 < x->nattr; i += 2)
		if (!strcmp(x->attr[i], name))
			return x->attr[i + 1];
	return NULL;
}

int is(const X *x, const char *tag)
{
	return x->tag && !strcmp(x->tag, tag);
}

X *child(const X *x, const char *tag)
{
	size_t i;
	for (i = 0; i < x->nkid; i++)
		if (is(x->kid[i], tag))
			return x->kid[i];
	return NULL;
}

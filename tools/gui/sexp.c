/* SPDX-License-Identifier: GPL-3.0-or-later
   sexp.c: the Lisp reader of sexp.h, and the index of the tree's definitions. */
#include "port.h"
#include "sexp.h"
#include "cmk.h"

#include <ctype.h>
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>

/* ---- the nodes, from blocks freed together ---- */

typedef struct Block {
	struct Block *next;
	size_t used, size;
	char mem[];
} Block;

struct SxFile {
	char *text;
	size_t len;
	Sx **forms;
	int n, cap;
	Block *blocks;
	int *lines; /* the first byte of each line */
	int nlines;
};

static void *alloc(SxFile *f, size_t n)
{
	n = (n + 15) & ~(size_t)15;
	if (!f->blocks || f->blocks->used + n > f->blocks->size) {
		size_t size = n > 65536 ? n : 65536;
		Block *b = xmalloc(sizeof *b + size);
		b->next = f->blocks;
		b->used = 0;
		b->size = size;
		f->blocks = b;
	}
	void *p = f->blocks->mem + f->blocks->used;
	f->blocks->used += n;
	return p;
}

static char *keep(SxFile *f, const char *s, size_t n)
{
	char *d = alloc(f, n + 1);
	memcpy(d, s, n);
	d[n] = 0;
	return d;
}

/* ---- reading ---- */

typedef struct {
	SxFile *f;
	const char *s;
	size_t i, n;
	int line;
	int depth;
} Rd;

static void skip(Rd *r)
{
	for (;;) {
		while (r->i < r->n && isspace((unsigned char)r->s[r->i])) {
			if (r->s[r->i] == '\n')
				r->line++;
			r->i++;
		}
		if (r->i < r->n && r->s[r->i] == ';') {
			while (r->i < r->n && r->s[r->i] != '\n')
				r->i++;
			continue;
		}
		if (r->i + 1 < r->n && r->s[r->i] == '#' && r->s[r->i + 1] == '|') {
			/* a block comment, nested */
			int lvl = 0;
			while (r->i < r->n) {
				if (r->i + 1 < r->n && r->s[r->i] == '#' && r->s[r->i + 1] == '|')
					lvl++, r->i += 2;
				else if (r->i + 1 < r->n && r->s[r->i] == '|' && r->s[r->i + 1] == '#') {
					r->i += 2;
					if (--lvl == 0)
						break;
				} else {
					if (r->s[r->i] == '\n')
						r->line++;
					r->i++;
				}
			}
			continue;
		}
		return;
	}
}

static int delim(char c) { return isspace((unsigned char)c) || c == '(' || c == ')' || c == '"' || c == ';' || c == '\'' || c == '`' || c == ','; }

static Sx *node(Rd *r, int kind, size_t off)
{
	Sx *x = alloc(r->f, sizeof *x);
	memset(x, 0, sizeof *x);
	x->kind = kind;
	x->off = (int)off;
	x->line = r->line;
	return x;
}

static int is_number(const char *t, size_t n)
{
	size_t i = 0;
	if (n >= 2 && t[0] == '#' && strchr("xXbBoO", t[1])) {
		i = 2;
		if (i < n && (t[i] == '+' || t[i] == '-'))
			i++;
		if (i == n)
			return 0;
		for (; i < n; i++)
			if (!isxdigit((unsigned char)t[i]))
				return 0;
		return 1;
	}
	if (i < n && (t[i] == '+' || t[i] == '-'))
		i++;
	size_t d0 = i;
	while (i < n && isdigit((unsigned char)t[i]))
		i++;
	int digits = i > d0;
	if (i < n && t[i] == '/') { /* a ratio */
		size_t k = ++i;
		while (i < n && isdigit((unsigned char)t[i]))
			i++;
		return digits && i > k && i == n;
	}
	if (i < n && t[i] == '.') {
		i++;
		size_t k = i;
		while (i < n && isdigit((unsigned char)t[i]))
			i++;
		digits |= i > k;
	}
	if (!digits)
		return 0;
	if (i < n && strchr("eEdDfFsSlL", t[i])) {
		i++;
		if (i < n && (t[i] == '+' || t[i] == '-'))
			i++;
		size_t k = i;
		while (i < n && isdigit((unsigned char)t[i]))
			i++;
		if (i == k)
			return 0;
	}
	return i == n;
}

static Sx *read_form(Rd *r);

static Sx *read_list(Rd *r, int kind, size_t off)
{
	Sx *x = node(r, kind, off);
	Sx **tmp = NULL;
	int n = 0, cap = 0;
	for (;;) {
		skip(r);
		if (r->i >= r->n)
			break;
		if (r->s[r->i] == ')') {
			r->i++;
			break;
		}
		size_t before = r->i;
		Sx *k = read_form(r);
		if (!k) {
			if (r->i == before)
				r->i++; /* a stray character: past it */
			continue;
		}
		if (n == cap) {
			cap = cap ? 2 * cap : 8;
			tmp = xrealloc(tmp, (size_t)cap * sizeof *tmp);
		}
		tmp[n++] = k;
	}
	x->n = n;
	x->kids = alloc(r->f, (size_t)(n ? n : 1) * sizeof *x->kids);
	if (n)
		memcpy(x->kids, tmp, (size_t)n * sizeof *tmp);
	free(tmp);
	x->end = (int)r->i;
	return x;
}

static Sx *prefix(Rd *r, const char *what, size_t off, int nforms)
{
	Sx *x = node(r, SX_PREFIX, off);
	x->text = keep(r->f, what, strlen(what));
	x->kids = alloc(r->f, 2 * sizeof *x->kids);
	for (int k = 0; k < nforms; k++) {
		skip(r);
		Sx *y = r->i < r->n && r->s[r->i] != ')' ? read_form(r) : NULL;
		if (!y)
			break;
		x->kids[x->n++] = y;
	}
	x->end = (int)r->i;
	return x;
}

/* the next form, or NULL at the end, or at a ')' */
static Sx *read_form(Rd *r)
{
	skip(r);
	if (r->i >= r->n || r->s[r->i] == ')')
		return NULL;
	if (++r->depth > 4000) { /* deeper than any file: the rest as one atom */
		r->depth--;
		Sx *x = node(r, SX_SYM, r->i);
		x->text = keep(r->f, "...", 3);
		r->i = r->n;
		x->end = (int)r->i;
		return x;
	}
	size_t off = r->i;
	const char *s = r->s;
	char c = s[r->i];
	Sx *x;
	if (c == '(') {
		r->i++;
		x = read_list(r, SX_LIST, off);
	} else if (c == '\'' || c == '`') {
		r->i++;
		x = prefix(r, c == '\'' ? "'" : "`", off, 1);
	} else if (c == ',') {
		r->i++;
		int at = r->i < r->n && (s[r->i] == '@' || s[r->i] == '.');
		r->i += at;
		x = prefix(r, at ? ",@" : ",", off, 1);
	} else if (c == '"') {
		r->i++;
		size_t b = r->i;
		while (r->i < r->n && s[r->i] != '"') {
			if (s[r->i] == '\\' && r->i + 1 < r->n)
				r->i++;
			if (s[r->i] == '\n')
				r->line++;
			r->i++;
		}
		x = node(r, SX_STR, off);
		x->line = r->line; /* fixed below */
		x->text = keep(r->f, s + b, r->i - b);
		if (r->i < r->n)
			r->i++;
		x->end = (int)r->i;
		/* the string's first line: lines counted inside it */
		int nl = 0;
		for (size_t k = b; k < (size_t)x->end; k++)
			nl += s[k] == '\n';
		x->line -= nl;
	} else if (c == '#' && r->i + 1 < r->n && s[r->i + 1] == '(') {
		r->i += 2;
		x = read_list(r, SX_VEC, off);
	} else if (c == '#' && r->i + 1 < r->n && s[r->i + 1] == '\'') {
		r->i += 2;
		x = prefix(r, "#'", off, 1);
	} else if (c == '#' && r->i + 1 < r->n && (s[r->i + 1] == '+' || s[r->i + 1] == '-')) {
		char p[3] = {'#', s[r->i + 1], 0};
		r->i += 2;
		x = prefix(r, p, off, 2);
	} else if (c == '#' && r->i + 1 < r->n && s[r->i + 1] == '.') {
		r->i += 2;
		x = prefix(r, "#.", off, 1);
	} else if (c == '#' && r->i + 1 < r->n && s[r->i + 1] == '\\') {
		/* a character: #\x, or its name up to a delimiter */
		r->i += 3;
		while (r->i < r->n && !delim(s[r->i]))
			r->i++;
		if (r->i > r->n)
			r->i = r->n;
		x = node(r, SX_CHAR, off);
		x->text = keep(r->f, s + off, r->i - off);
		x->end = (int)r->i;
	} else {
		/* a token: |...| and \x inside it */
		while (r->i < r->n && !delim(s[r->i])) {
			if (s[r->i] == '|') {
				r->i++;
				while (r->i < r->n && s[r->i] != '|')
					r->i++;
				if (r->i < r->n)
					r->i++;
				continue;
			}
			if (s[r->i] == '\\' && r->i + 1 < r->n)
				r->i++;
			r->i++;
		}
		size_t n = r->i - off;
		if (!n) {
			r->depth--;
			return NULL;
		}
		int kind = is_number(s + off, n) ? SX_NUM : s[off] == ':' ? SX_KEY : SX_SYM;
		x = node(r, kind, off);
		x->text = keep(r->f, s + off, n);
		x->end = (int)r->i;
	}
	r->depth--;
	return x;
}

SxFile *sx_read(const char *text, size_t len)
{
	SxFile *f = xmalloc(sizeof *f);
	memset(f, 0, sizeof *f);
	f->text = xmalloc(len + 1);
	memcpy(f->text, text, len);
	f->text[len] = 0;
	f->len = len;
	Rd r = {f, f->text, 0, len, 1, 0};
	for (;;) {
		skip(&r);
		if (r.i >= r.n)
			break;
		if (f->text[r.i] == ')') {
			r.i++;
			continue;
		}
		size_t before = r.i;
		Sx *x = read_form(&r);
		if (!x) {
			if (r.i == before)
				r.i++;
			continue;
		}
		if (f->n == f->cap) {
			f->cap = f->cap ? 2 * f->cap : 64;
			f->forms = xrealloc(f->forms, (size_t)f->cap * sizeof *f->forms);
		}
		f->forms[f->n++] = x;
	}
	return f;
}

SxFile *sx_read_file(const char *path)
{
	FILE *fp = fopen(path, "rb");
	if (!fp)
		return NULL;
	char *buf = NULL;
	size_t n = 0, cap = 0, k;
	char tmp[65536];
	while ((k = fread(tmp, 1, sizeof tmp, fp)) > 0) {
		if (n + k > cap) {
			cap = (n + k) * 2;
			buf = xrealloc(buf, cap);
		}
		memcpy(buf + n, tmp, k);
		n += k;
	}
	fclose(fp);
	SxFile *f = sx_read(buf ? buf : "", n);
	free(buf);
	return f;
}

void sx_free(SxFile *f)
{
	if (!f)
		return;
	for (Block *b = f->blocks, *nx; b; b = nx) {
		nx = b->next;
		free(b);
	}
	free(f->forms);
	free(f->text);
	free(f);
}

int sx_count(const SxFile *f) { return f ? f->n : 0; }
Sx *sx_form(const SxFile *f, int i) { return f && i >= 0 && i < f->n ? f->forms[i] : NULL; }
const char *sx_text(const SxFile *f) { return f ? f->text : ""; }

int sx_form_at_line(const SxFile *f, int line)
{
	if (!f)
		return -1;
	for (int i = 0; i < f->n; i++) {
		int last = f->forms[i]->line;
		for (int k = f->forms[i]->off; k < f->forms[i]->end && k < (int)f->len; k++)
			last += f->text[k] == '\n';
		if (line >= f->forms[i]->line && line <= last)
			return i;
	}
	return -1;
}

void sx_name(const Sx *x, char *buf, size_t size)
{
	buf[0] = 0;
	if (!x || !x->text)
		return;
	const char *t = x->text, *c = strrchr(t, ':');
	if (c && x->kind == SX_SYM)
		t = c + 1;
	size_t i = 0;
	for (; t[i] && i + 1 < size; i++)
		buf[i] = (char)tolower((unsigned char)t[i]);
	buf[i] = 0;
}

const char *sx_head(const Sx *x, char *buf, size_t size)
{
	if (!x || x->kind != SX_LIST || !x->n || x->kids[0]->kind != SX_SYM)
		return NULL;
	sx_name(x->kids[0], buf, size);
	return buf;
}

int sx_is(const Sx *x, const char *name)
{
	char b[128];
	if (!x || x->kind != SX_SYM)
		return 0;
	sx_name(x, b, sizeof b);
	return !strcasecmp(b, name);
}

/* ---- the definitions of the tree ---- */

typedef struct {
	char *name; /* lower case, no package */
	int file;   /* in files */
	int line;
	int macro;  /* defined by defmacro (or define-modify-macro, define-symbol-macro...) */
} Def;

static struct {
	char src[4096];
	Def *v;
	int n, cap;
	char **files;
	int nfiles, fcap;
	int done;
} defs;

static void def_add(const char *name, size_t n, int file, int line, int macro)
{
	if (defs.n == defs.cap) {
		defs.cap = defs.cap ? 2 * defs.cap : 4096;
		defs.v = xrealloc(defs.v, (size_t)defs.cap * sizeof *defs.v);
	}
	char *s = xmalloc(n + 1);
	for (size_t i = 0; i < n; i++)
		s[i] = (char)tolower((unsigned char)name[i]);
	s[n] = 0;
	defs.v[defs.n++] = (Def){s, file, line, macro};
}

static void def_scan_file(const char *path, const char *rel)
{
	FILE *f = fopen(path, "r");
	if (!f)
		return;
	if (defs.nfiles == defs.fcap) {
		defs.fcap = defs.fcap ? 2 * defs.fcap : 1024;
		defs.files = xrealloc(defs.files, (size_t)defs.fcap * sizeof *defs.files);
	}
	int fi = defs.nfiles++;
	defs.files[fi] = xstrdup(rel);
	char line[4096];
	int ln = 0;
	while (fgets(line, sizeof line, f)) {
		ln++;
		const char *s = line;
		while (*s == ' ' || *s == '\t')
			s++;
		if (s[0] != '(' || strncasecmp(s + 1, "def", 3))
			continue;
		const char *dh = s + 1;
		s += 4;
		while (*s && !isspace((unsigned char)*s) && *s != '(' && *s != ')')
			s++;
		int macro = (s - dh == 8 && !strncasecmp(dh, "defmacro", 8)) ||
			    (s - dh > 12 && !strncasecmp(s - 5, "macro", 5) && !strncasecmp(dh, "define-", 7));
		while (*s == ' ' || *s == '\t')
			s++;
		if (*s == '(') /* (defun (setf foo) ...), (defstruct (foo ...)) */
			s++;
		const char *b = s;
		while (*s && !isspace((unsigned char)*s) && *s != '(' && *s != ')')
			s++;
		if (s == b || *b == '"' || *b == ';')
			continue;
		const char *c = NULL;
		for (const char *q = b; q < s; q++)
			if (*q == ':')
				c = q;
		if (c)
			b = c + 1;
		if (s > b)
			def_add(b, (size_t)(s - b), fi, ln, macro);
	}
	fclose(f);
}

static void def_scan_dir(const char *dir, const char *rel)
{
	DIR *d = opendir(dir);
	if (!d)
		return;
	struct dirent *e;
	while ((e = readdir(d))) {
		if (e->d_name[0] == '.')
			continue;
		char p[4096], r[4096];
		snprintf(p, sizeof p, "%s/%s", dir, e->d_name);
		snprintf(r, sizeof r, "%s%s%s", rel, *rel ? "/" : "", e->d_name);
		size_t l = strlen(e->d_name);
		struct stat st;
		if (l > 5 && !strcmp(e->d_name + l - 5, ".lisp"))
			def_scan_file(p, r);
		else if (!stat(p, &st) && S_ISDIR(st.st_mode))
			def_scan_dir(p, r);
	}
	closedir(d);
}

static void def_index(const char *src)
{
	if (!defs.done || strcmp(defs.src, src)) {
		for (int i = 0; i < defs.n; i++)
			free(defs.v[i].name);
		for (int i = 0; i < defs.nfiles; i++)
			free(defs.files[i]);
		defs.n = defs.nfiles = 0;
		snprintf(defs.src, sizeof defs.src, "%s", src);
		char dir[4200];
		snprintf(dir, sizeof dir, "%s/src", src);
		def_scan_dir(dir, "");
		defs.done = 1;
	}
}

int sx_is_macro(const char *src, const char *name)
{
	def_index(src);
	char want[256];
	const char *c = strrchr(name, ':');
	snprintf(want, sizeof want, "%s", c ? c + 1 : name);
	for (char *q = want; *q; q++)
		*q = (char)tolower((unsigned char)*q);
	for (int i = 0; i < defs.n; i++)
		if (defs.v[i].macro && !strcmp(defs.v[i].name, want))
			return 1;
	return 0;
}

int sx_find_def(const char *src, const char *name, const char *near, char *file, size_t fsize, int *line)
{
	def_index(src);
	char want[256];
	const char *c = strrchr(name, ':');
	snprintf(want, sizeof want, "%s", c ? c + 1 : name);
	for (char *q = want; *q; q++)
		*q = (char)tolower((unsigned char)*q);
	int best = -1, score = -1;
	size_t nd = 0;
	if (near) {
		const char *sl = strrchr(near, '/');
		nd = sl ? (size_t)(sl - near) : 0;
	}
	for (int i = 0; i < defs.n; i++) {
		if (strcmp(defs.v[i].name, want))
			continue;
		const char *f = defs.files[defs.v[i].file];
		int s = near && !strcmp(f, near) ? 2 : near && nd && !strncmp(f, near, nd) && f[nd] == '/' ? 1 : 0;
		if (s > score)
			best = i, score = s;
	}
	if (best < 0)
		return 0;
	snprintf(file, fsize, "%s", defs.files[defs.v[best].file]);
	*line = defs.v[best].line;
	return 1;
}

/* SPDX-License-Identifier: GPL-3.0-or-later */
/* adrenogen: the Adreno description's tables (src/isa/adreno/gen) from Mesa's freedreno XML.

     adrenogen --mesa DIR --version VERSION --sha512 HEX -o OUTDIR

   DIR is a Mesa source tree, the release tarball cpmfile.json pins (entry "mesa", VERSION and its SHA-512 are
   named in the output's headers). Reads

     src/freedreno/registers/adreno/a6xx.xml and everything it imports: the register database (rules-ng-ng:
       the GPU's register domain A6XX, whose registers carry the chips they exist on, A6XX to A8XX; the PM4
       packets' opcodes and payloads, adreno_pm4.xml; the enumerations; the GMU's domains)
     src/freedreno/isa/ir3.xml and everything it imports: the shader ISA ir3 (isaspec: a hierarchy of bitsets,
       each a set of fixed bits, don't-care bits and fields, whose leaves are the instructions)

   and writes

     OUTDIR/regs.lisp  one form per enumeration, bitset, domain, register and array of the database, in the
                       files' order (DEFADRENO-ENUM, -BITSET, -DOMAIN, -REG, -ARRAY: src/isa/adreno/defregs.lisp)
     OUTDIR/ir3.lisp   ir3's enumerations, named expressions, roots and every leaf bitset flattened: its fixed
                       bits and their values, its don't-care bits, its fields (its ancestors' with its own), the
                       generations it exists in, the mnemonics its display templates print, and its override
                       cases (DEFIR3-ENUM, -EXPR, -ROOT, -LEAF:
                       src/isa/adreno/defir3.lisp)

   Data only: names, numbers, bit positions and the source's own type names; of Mesa's display templates
   only the mnemonic each prints. Its encoder maps (C written for its compiler) are not read. The output depends only on the input: a rerun gives
   identical bytes.

   Every element and attribute the two formats have is known here; one the generator does not know stops it
   with the file, the line and the name, so a newer Mesa that adds one is read, never skipped. The checks
   isaspec's own isa.py makes are made again (a bit defined twice, a leaf with a bit no pattern or field
   covers, a pattern of the wrong length, a field of an unknown type or of a bitset type of another size), and
   the register database's: an unknown type, a variant range that names no chip, a bit field outside its
   register. */
#include <inttypes.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "xmlr.h"

/* ---- errors, memory, files --------------------------------------------------------------------------- */

static void die(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	fprintf(stderr, "adrenogen: ");
	vfprintf(stderr, fmt, ap);
	fprintf(stderr, "\n");
	va_end(ap);
	exit(1);
}

static void *xmalloc(size_t n)
{
	void *q = malloc(n ? n : 1);
	if (!q)
		die("out of memory");
	return q;
}

static void *xrealloc(void *q, size_t n)
{
	q = realloc(q, n ? n : 1);
	if (!q)
		die("out of memory");
	return q;
}

static char *xstrdup(const char *s)
{
	size_t n = strlen(s);
	char *q = xmalloc(n + 1);
	memcpy(q, s, n + 1);
	return q;
}

static char *cat3(const char *a, const char *b, const char *c)
{
	size_t na = strlen(a), nb = strlen(b), nc = strlen(c);
	char *q = xmalloc(na + nb + nc + 1);
	memcpy(q, a, na);
	memcpy(q + na, b, nb);
	memcpy(q + na + nb, c, nc + 1);
	return q;
}

static char *read_file(const char *path, size_t *n)
{
	FILE *f = fopen(path, "rb");
	char *buf;
	long len;
	if (!f)
		die("cannot read %s", path);
	if (fseek(f, 0, SEEK_END) || (len = ftell(f)) < 0 || fseek(f, 0, SEEK_SET))
		die("cannot read %s", path);
	buf = xmalloc((size_t)len + 1);
	if (fread(buf, 1, (size_t)len, f) != (size_t)len)
		die("cannot read %s", path);
	buf[len] = 0;
	fclose(f);
	*n = (size_t)len;
	return buf;
}

/* one input file: its path relative to its tree (as the output names it), its document, its text */
typedef struct {
	char *rel;
	X *doc;
	char *text;
} File;

static File *files;
static size_t nfiles;

static const File *load(const char *root, const char *rel)
{
	size_t i, n;
	char *path, *what;
	for (i = 0; i < nfiles; i++)
		if (!strcmp(files[i].rel, rel))
			return &files[i];
	path = cat3(root, "/", rel);
	files = xrealloc(files, (nfiles + 1) * sizeof *files);
	files[nfiles].rel = xstrdup(rel);
	files[nfiles].text = read_file(path, &n);
	what = cat3("adrenogen: ", rel, "");
	files[nfiles].doc = parse_xml(files[nfiles].text, n, what);
	return &files[nfiles++];
}

/* ---- attributes ----------------------------------------------------------------------------------------- */

static const char *cur_file;

/* stop when X has an attribute outside ALLOWED (a NULL-terminated list) */
static void known_attrs(const X *x, const char *const *allowed)
{
	size_t i, k;
	for (i = 0; i + 1 < x->nattr; i += 2) {
		for (k = 0; allowed[k]; k++)
			if (!strcmp(x->attr[i], allowed[k]))
				break;
		if (!allowed[k] && strncmp(x->attr[i], "xmlns", 5) && strncmp(x->attr[i], "xsi:", 4))
			die("%s line %d: <%s> has the attribute %s=\"%s\", which adrenogen does not read", cur_file,
			    x->line, x->tag, x->attr[i], x->attr[i + 1]);
	}
}

static const char *need(const X *x, const char *name)
{
	const char *v = attr(x, name);
	if (!v)
		die("%s line %d: <%s> has no %s", cur_file, x->line, x->tag, name);
	return v;
}

static long long number(const X *x, const char *name, const char *v)
{
	char *end;
	long long n;
	if (!v || !*v)
		die("%s line %d: <%s> %s is empty", cur_file, x->line, x->tag, name);
	n = strtoll(v, &end, 0);
	if (*end)
		die("%s line %d: <%s> %s=\"%s\" is not a number", cur_file, x->line, x->tag, name, v);
	return n;
}

/* a bit range: pos="N", or low="L" high="H" (L <= H) */
static void bitrange(const X *x, int *low, int *high)
{
	const char *pos = attr(x, "pos");
	if (pos) {
		if (attr(x, "low") || attr(x, "high"))
			die("%s line %d: <%s> has pos and low/high", cur_file, x->line, x->tag);
		*low = *high = (int)number(x, "pos", pos);
	} else {
		*low = (int)number(x, "low", need(x, "low"));
		*high = (int)number(x, "high", need(x, "high"));
	}
	if (*low < 0 || *high < *low || *high > 63)
		die("%s line %d: <%s> bits %d..%d are no bit range of 64 bits", cur_file, x->line, x->tag, *low, *high);
}

/* ---- output --------------------------------------------------------------------------------------------- */

static FILE *out;
static const char *outdir, *version, *sha512;

static void open_out(const char *name)
{
	char *path = cat3(outdir, "/", name);
	out = fopen(path, "wb");
	if (!out)
		die("cannot write %s", path);
}

static void close_out(void)
{
	if (fclose(out))
		die("cannot write the output");
}

/* a Lisp string: the text with \ and " escaped, other characters as they are (the inputs are ASCII but for
   the copyright sign, which the header writes as (C)) */
static void str(const char *s)
{
	fputc('"', out);
	for (; *s; s++) {
		if (*s == '"' || *s == '\\')
			fputc('\\', out);
		fputc(*s, out);
	}
	fputc('"', out);
}

/* TEXT with each run of white space one space, and no space at either end */
static char *squeeze(const char *text)
{
	char *o = xmalloc(strlen(text) + 1), *q = o;
	int space = 0;
	for (; *text; text++) {
		if (*text == ' ' || *text == '\t' || *text == '\n' || *text == '\r') {
			space = q != o;
			continue;
		}
		if (space)
			*q++ = ' ';
		space = 0;
		*q++ = *text;
	}
	*q = 0;
	return o;
}

/* the concatenated text nodes directly inside X */
static char *own_text(const X *x)
{
	size_t i, n = 0;
	char *b = xmalloc(1);
	b[0] = 0;
	for (i = 0; i < x->nkid; i++)
		if (!x->kid[i]->tag) {
			size_t m = strlen(x->kid[i]->text);
			b = xrealloc(b, n + m + 1);
			memcpy(b + n, x->kid[i]->text, m + 1);
			n += m;
		}
	return b;
}

/* the source's copyright lines: every line of TEXT with "Copyright", the sign written (C), as a header line */
static void copyright_lines(const char *rel, const char *text)
{
	const char *l = text;
	while (*l) {
		const char *e = strchr(l, '\n');
		size_t n = e ? (size_t)(e - l) : strlen(l);
		const char *c = l;
		while (c < l + n && strncmp(c, "Copyright", 9))
			c++;
		if (c < l + n) {
			fprintf(out, ";;;;   %s: ", rel);
			for (; c < l + n; c++) {
				if ((unsigned char)c[0] == 0xC2 && (unsigned char)c[1] == 0xA9) {
					fputs("(C)", out);
					c++;
				} else if (*c != '\r')
					fputc(*c, out);
			}
			fputc('\n', out);
		}
		l += n + (e != NULL);
	}
}

static void licence_lines(const char *text)
{
	const char *l = text;
	while (*l == '\n' || *l == '\r' || *l == ' ' || *l == '\t')
		l++;
	while (*l) {
		const char *e = strchr(l, '\n');
		size_t n = e ? (size_t)(e - l) : strlen(l);
		while (n && (l[n - 1] == '\r' || l[n - 1] == ' ' || l[n - 1] == '\t'))
			n--;
		if (n)
			fprintf(out, ";;;;   %.*s\n", (int)n, l);
		else if (e)
			fprintf(out, ";;;;\n");
		l += (e ? (size_t)(e - l) + 1 : strlen(l));
		if (!*l)
			break;
	}
}

/* ==== the register database (rules-ng-ng) ================================================================ */

/* the chip variants, from adreno_common.xml's enum "chip": A2XX 2 ... A8XX 8 */
static char *chip_name[16];
static int nchips;

static int chip_of(const X *x, const char *name, size_t n)
{
	int i;
	for (i = 0; i < 16; i++)
		if (chip_name[i] && strlen(chip_name[i]) == n && !strncmp(chip_name[i], name, n))
			return i;
	die("%s line %d: <%s> variants name the chip %.*s, which the enum chip does not have", cur_file, x->line,
	    x->tag, (int)n, name);
	return -1;
}

/* the inherited variants: a chip range (lo, hi; -1 for none), or another varset's names */
typedef struct {
	const char *varset; /* "chip", or the enum the variants are values of */
	int lo, hi;         /* chip range, -1 open; lo == -2: no restriction */
	const char *names;  /* the variants of another varset, as written */
} Var;

static Var var_of(const X *x, Var in)
{
	const char *vs = attr(x, "varset"), *v = attr(x, "variants");
	Var r = in;
	if (vs)
		r.varset = vs;
	if (!v)
		return r;
	if (strcmp(r.varset, "chip")) {
		r.names = v;
		return r;
	}
	{
		const char *dash = strchr(v, '-');
		r.names = NULL;
		if (!dash) {
			r.lo = r.hi = chip_of(x, v, strlen(v));
		} else {
			r.lo = dash == v ? -1 : chip_of(x, v, (size_t)(dash - v));
			r.hi = dash[1] ? chip_of(x, dash + 1, strlen(dash + 1)) : -1;
		}
	}
	return r;
}

static void put_var(Var v)
{
	if (strcmp(v.varset, "chip")) {
		if (v.names) {
			fprintf(out, " :varset ");
			str(v.varset);
			fprintf(out, " :variants ");
			str(v.names);
		}
		return;
	}
	if (v.lo == -2)
		return;
	fprintf(out, " :chip (");
	if (v.lo < 0)
		fputs("nil", out);
	else
		fprintf(out, "%d", v.lo);
	if (v.hi < 0)
		fputs(" nil)", out);
	else
		fprintf(out, " %d)", v.hi);
}

/* every enum and bitset name of the database, for the types fields name */
static char **tnames;
static size_t ntnames;

static int is_type(const char *t)
{
	/* registers/gen_header.py's builtin_types */
	static const char *const builtin[] = {"a3xx_regid", "boolean", "uint",    "hex",      "int", "fixed",
					      "ufixed",     "float",   "address", "waddress", NULL};
	size_t i;
	for (i = 0; builtin[i]; i++)
		if (!strcmp(t, builtin[i]))
			return 1;
	for (i = 0; i < ntnames; i++)
		if (!strcmp(tnames[i], t))
			return 1;
	return 0;
}

static void add_tname(const char *n)
{
	tnames = xrealloc(tnames, (ntnames + 1) * sizeof *tnames);
	tnames[ntnames++] = xstrdup(n);
}

static void collect_types(const X *x)
{
	size_t i;
	if (is(x, "enum") || is(x, "bitset"))
		add_tname(need(x, "name"));
	for (i = 0; i < x->nkid; i++)
		if (x->kid[i]->tag)
			collect_types(x->kid[i]);
}

static void check_type(const X *x, const char *t)
{
	if (t && !is_type(t))
		die("%s line %d: <%s %s> has the type %s, which is no enum, bitset or builtin type", cur_file, x->line,
		    x->tag, attr(x, "name") ? attr(x, "name") : "", t);
}

/* a bitfield, as one element of a field list: ("NAME" low high "type" :radix r :shr s ...) */
static void put_bitfield(const X *b, Var in, int width)
{
	static const char *const ok[] = {"name", "low", "high", "pos", "type", "radix", "shr", "variants",
					 "varset", "addvariant", NULL};
	int low, high;
	Var v;
	size_t i;
	known_attrs(b, ok);
	for (i = 0; i < b->nkid; i++)
		if (b->kid[i]->tag && !is(b->kid[i], "doc"))
			die("%s line %d: <bitfield> holds <%s>, which adrenogen does not read", cur_file,
			    b->kid[i]->line, b->kid[i]->tag);
	bitrange(b, &low, &high);
	if (high >= width)
		die("%s line %d: bitfield %s bits %d..%d are outside its %d-bit register", cur_file, b->line,
		    need(b, "name"), low, high, width);
	check_type(b, attr(b, "type"));
	if (attr(b, "type") && !strcmp(attr(b, "type"), "boolean") && low != high)
		die("%s line %d: bitfield %s is a boolean of bits %d..%d", cur_file, b->line, need(b, "name"), low, high);
	v = var_of(b, in);
	fprintf(out, "\n   (");
	str(need(b, "name"));
	fprintf(out, " %d %d", low, high);
	if (attr(b, "type")) {
		fputc(' ', out);
		str(attr(b, "type"));
	}
	if (attr(b, "radix"))
		fprintf(out, " :radix %lld", number(b, "radix", attr(b, "radix")));
	if (attr(b, "shr"))
		fprintf(out, " :shr %lld", number(b, "shr", attr(b, "shr")));
	if (attr(b, "addvariant"))
		fprintf(out, " :addvariant t");
	if (attr(b, "variants"))
		put_var(v);
	fputc(')', out);
}

static void put_enum(const X *e, Var in)
{
	static const char *const ok[] = {"name", "varset", "bare", NULL};
	static const char *const vok[] = {"name", "value", "variants", "varset", NULL};
	Var ev;
	size_t i;
	known_attrs(e, ok);
	ev = var_of(e, in);
	fprintf(out, "(defadreno-enum ");
	str(need(e, "name"));
	if (attr(e, "varset")) {
		fprintf(out, " :varset ");
		str(attr(e, "varset"));
	}
	if (attr(e, "bare"))
		fprintf(out, " :bare t");
	for (i = 0; i < e->nkid; i++) {
		const X *v = e->kid[i];
		if (!v->tag || is(v, "doc"))
			continue;
		if (!is(v, "value"))
			die("%s line %d: <enum> holds <%s>, which adrenogen does not read", cur_file, v->line, v->tag);
		known_attrs(v, vok);
		fprintf(out, "\n  (");
		str(need(v, "name"));
		/* a value with no value attribute: rnn.c keeps it with no value (valvalid 0), gen_header.py gives it
		   0; nil here, and the description refuses to use it */
		if (attr(v, "value"))
			fprintf(out, " %lld", number(v, "value", attr(v, "value")));
		else
			fprintf(out, " nil");
		if (attr(v, "variants")) {
			Var vv = var_of(v, ev);
			put_var(vv);
		}
		fputc(')', out);
	}
	fprintf(out, ")\n");
}

static void put_bitset(const X *b, Var in)
{
	static const char *const ok[] = {"name", "inline", "varset", NULL};
	Var bv;
	size_t i;
	known_attrs(b, ok);
	bv = var_of(b, in);
	bv.lo = -2;
	/* an enum declared inside the bitset is a type like any other: its form comes first */
	for (i = 0; i < b->nkid; i++)
		if (is(b->kid[i], "enum"))
			put_enum(b->kid[i], bv);
	fprintf(out, "(defadreno-bitset ");
	str(need(b, "name"));
	if (attr(b, "inline"))
		fprintf(out, " :inline %s", strcmp(attr(b, "inline"), "no") ? "t" : "nil");
	for (i = 0; i < b->nkid; i++) {
		const X *f = b->kid[i];
		if (!f->tag || is(f, "doc") || is(f, "enum"))
			continue;
		if (!is(f, "bitfield"))
			die("%s line %d: <bitset> holds <%s>, which adrenogen does not read", cur_file, f->line, f->tag);
		put_bitfield(f, bv, 64);
	}
	fprintf(out, ")\n");
}

/* a register (reg32, reg64) of DOMAIN at OFFSET (relative to the array ARRAY when there is one) */
static void put_reg(const X *r, const char *domain, const char *array, Var in)
{
	static const char *const ok[] = {"name",  "offset", "type",     "usage",  "variants", "varset", "align",
					 "low",   "high",   "pos",      "radix",  "shr",      NULL};
	int width = is(r, "reg64") ? 64 : 32;
	Var v;
	size_t i;
	known_attrs(r, ok);
	check_type(r, attr(r, "type"));
	v = var_of(r, in);
	fprintf(out, "(defadreno-reg ");
	str(domain);
	fputc(' ', out);
	str(need(r, "name"));
	fprintf(out, " #x%llx %d", number(r, "offset", need(r, "offset")), width);
	if (array) {
		fprintf(out, " :array ");
		str(array);
	}
	if (attr(r, "type")) {
		fprintf(out, " :type ");
		str(attr(r, "type"));
	}
	put_var(v);
	if (attr(r, "usage")) {
		fprintf(out, " :usage ");
		str(attr(r, "usage"));
	}
	if (attr(r, "align"))
		fprintf(out, " :align %lld", number(r, "align", attr(r, "align")));
	if (attr(r, "low") || attr(r, "pos")) {
		int low, high;
		bitrange(r, &low, &high);
		if (high >= width)
			die("%s line %d: register %s bits %d..%d are outside its %d bits", cur_file, r->line,
			    need(r, "name"), low, high, width);
		fprintf(out, " :bits (%d %d)", low, high);
	}
	if (attr(r, "radix"))
		fprintf(out, " :radix %lld", number(r, "radix", attr(r, "radix")));
	if (attr(r, "shr"))
		fprintf(out, " :shr %lld", number(r, "shr", attr(r, "shr")));
	{
		int any = 0;
		Var fv = v;
		fv.lo = -2;
		for (i = 0; i < r->nkid; i++) {
			const X *f = r->kid[i];
			if (!f->tag || is(f, "doc"))
				continue;
			if (!is(f, "bitfield"))
				die("%s line %d: <%s> holds <%s>, which adrenogen does not read", cur_file, f->line, r->tag,
				    f->tag);
			if (!any)
				fprintf(out, " :fields (");
			any = 1;
			put_bitfield(f, fv, width);
		}
		if (any)
			fputc(')', out);
	}
	fprintf(out, ")\n");
}

static void put_domain_items(const X *d, const char *domain, Var in);

static void put_array(const X *a, const char *domain, Var in)
{
	static const char *const ok[] = {"name", "offset", "stride", "length", "usage", "variants", NULL};
	Var v;
	size_t i;
	/* a packet's repeated group may have no name (CP_SET_DRAW_STATE's): "" */
	const char *name = attr(a, "name") ? attr(a, "name") : "";
	known_attrs(a, ok);
	v = var_of(a, in);
	fprintf(out, "(defadreno-array ");
	str(domain);
	fputc(' ', out);
	str(name);
	fprintf(out, " #x%llx %lld %lld", number(a, "offset", need(a, "offset")),
		number(a, "stride", need(a, "stride")), number(a, "length", need(a, "length")));
	put_var(v);
	if (attr(a, "usage")) {
		fprintf(out, " :usage ");
		str(attr(a, "usage"));
	}
	fprintf(out, ")\n");
	for (i = 0; i < a->nkid; i++) {
		const X *k = a->kid[i];
		if (!k->tag || is(k, "doc"))
			continue;
		if (is(k, "reg32") || is(k, "reg64"))
			put_reg(k, domain, name, v);
		else
			die("%s line %d: <array> holds <%s>, which adrenogen does not read", cur_file, k->line, k->tag);
	}
}

static void put_domain_items(const X *d, const char *domain, Var in)
{
	size_t i;
	for (i = 0; i < d->nkid; i++) {
		const X *k = d->kid[i];
		if (!k->tag || is(k, "doc") || is(k, "brief"))
			continue;
		if (is(k, "enum"))
			put_enum(k, in);
		else if (is(k, "bitset"))
			put_bitset(k, in);
		else if (is(k, "reg32") || is(k, "reg64"))
			put_reg(k, domain, NULL, in);
		else if (is(k, "array"))
			put_array(k, domain, in);
		else if (is(k, "stripe")) {
			static const char *const ok[] = {"variants", "varset", "prefix", NULL};
			known_attrs(k, ok);
			put_domain_items(k, domain, var_of(k, in));
		} else
			die("%s line %d: <%s> holds <%s>, which adrenogen does not read", cur_file, k->line, d->tag,
			    k->tag);
	}
}

static void put_domain(const X *d, Var in)
{
	static const char *const ok[] = {"name", "width", "varset", "prefix", "variants", NULL};
	Var v;
	known_attrs(d, ok);
	v = var_of(d, in);
	fprintf(out, "(defadreno-domain ");
	str(need(d, "name"));
	fprintf(out, " %lld", number(d, "width", need(d, "width")));
	if (attr(d, "varset")) {
		fprintf(out, " :varset ");
		str(attr(d, "varset"));
	}
	put_var(v);
	fprintf(out, ")\n");
	put_domain_items(d, need(d, "name"), v);
}

/* the database's files in import order, each once: ROOT is the registers directory */
static void load_db(const char *root, const char *rel)
{
	const File *f;
	size_t i, at;
	for (i = 0; i < nfiles; i++)
		if (!strcmp(files[i].rel, rel))
			return;
	f = load(root, rel);
	at = (size_t)(f - files);
	if (!is(files[at].doc, "database"))
		die("%s is no register database (<%s>)", rel, files[at].doc->tag);
	for (i = 0; i < files[at].doc->nkid; i++) {
		const X *k = files[at].doc->kid[i];
		if (is(k, "import")) {
			cur_file = files[at].rel;
			load_db(root, need(k, "file"));
		}
	}
}

static void write_regs(const char *mesa)
{
	char *root = cat3(mesa, "/", "src/freedreno/registers");
	size_t i, j, first = nfiles;
	const X *cr = NULL;
	Var none = {"chip", -2, -2, NULL};
	load_db(root, "adreno/a6xx.xml");
	/* the chips, and every type name */
	for (i = first; i < nfiles; i++) {
		cur_file = files[i].rel;
		collect_types(files[i].doc);
		for (j = 0; j < files[i].doc->nkid; j++) {
			const X *k = files[i].doc->kid[j];
			if (is(k, "copyright"))
				cr = k;
			if (is(k, "enum") && !strcmp(need(k, "name"), "chip")) {
				size_t v;
				for (v = 0; v < k->nkid; v++)
					if (is(k->kid[v], "value")) {
						long long c = number(k->kid[v], "value", need(k->kid[v], "value"));
						if (c < 0 || c > 15)
							die("%s line %d: chip %lld is outside 0..15", cur_file, k->kid[v]->line, c);
						chip_name[c] = xstrdup(need(k->kid[v], "name"));
						nchips++;
					}
			}
		}
	}
	if (!nchips)
		die("no enum chip in the register database");
	if (!cr)
		die("no <copyright> in the register database (freedreno_copyright.xml)");

	open_out("regs.lisp");
	fprintf(out, ";;;; regs.lisp - the Adreno register database: enums, bitsets, domains, registers, arrays "
		     "(generated by tools/adrenogen, do not edit).\n");
	fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
	fprintf(out, ";;;; From Mesa %s's freedreno register database ([MESAFD]), src/freedreno/registers/: "
		     "adreno/a6xx.xml and\n;;;; what it imports, read in this order:\n",
		version);
	for (i = first; i < nfiles; i++)
		fprintf(out, ";;;;   %s\n", files[i].rel);
	fprintf(out, ";;;; The release tarball's SHA-512 is %s.\n", sha512);
	fprintf(out, ";;;; Its copyright (freedreno_copyright.xml): %s, ", need(cr, "year"));
	for (j = 0; j < cr->nkid; j++)
		if (is(cr->kid[j], "author"))
			fprintf(out, "%s; ", need(cr->kid[j], "name"));
	fprintf(out, "whose licence is MIT:\n");
	for (j = 0; j < cr->nkid; j++)
		if (is(cr->kid[j], "license"))
			licence_lines(own_text(cr->kid[j]));
	fprintf(out, ";;;; Names, offsets, bit positions and the database's own type names only; its documentation "
		     "is not read.\n");
	fprintf(out, ";;;; :chip (lo hi) is the chips a form exists on (A2XX 2 ... A8XX 8; nil: no bound), from "
		     "the variants\n;;;; attribute and those of the elements around it; a form without :chip exists "
		     "on every chip.\n");
	fprintf(out, ";;;; Regenerate: cmake -DXSPE_REGEN=ON, target adreno-regen (src/isa/adreno/README.md).\n\n");
	fprintf(out, "(in-package :isa.adreno)\n");
	for (i = first; i < nfiles; i++) {
		const X *doc = files[i].doc;
		static const char *const dbok[] = {"xsi:schemaLocation", NULL};
		cur_file = files[i].rel;
		known_attrs(doc, dbok);
		fprintf(out, "\n;;; %s\n\n", files[i].rel);
		for (j = 0; j < doc->nkid; j++) {
			const X *k = doc->kid[j];
			if (!k->tag || is(k, "doc") || is(k, "import") || is(k, "copyright"))
				continue;
			if (is(k, "enum"))
				put_enum(k, none);
			else if (is(k, "bitset"))
				put_bitset(k, none);
			else if (is(k, "domain"))
				put_domain(k, none);
			else
				die("%s line %d: <database> holds <%s>, which adrenogen does not read", cur_file, k->line,
				    k->tag);
		}
	}
	close_out();
}

/* ==== the shader ISA (isaspec) =========================================================================== */

typedef struct {
	char *name, *type;
	int low, high;
	char **params; /* name, as, name, as ... */
	size_t nparams;
} Field;

typedef struct {
	char *name, *expr, *type; /* EXPR: an expression's name (#...) or its text */
	int width;
} Derived;

typedef struct {
	int low, high;
	uint64_t value;
} Assert;

typedef struct {
	char *display; /* the case's display template, NULL when it has none */
	char *expr;    /* NULL: the default case */
	Field *f;
	size_t nf;
	Derived *d;
	size_t nd;
	Assert *a;
	size_t na;
	Assert *pat; /* an override's patterns (fixed bits of that case only; isaspec's decoder ignores them) */
	size_t npat;
} Case;

typedef struct {
	char *name, *extends, *file;
	int size, line, extended;
	long long gen_min, gen_max; /* -1: no bound */
	uint64_t match, dontcare, mask, field_mask;
	Case *c; /* the overrides, then the default case */
	size_t nc;
} Bitset;

static Bitset *bs;
static size_t nbs;

static uint64_t ones(int low, int high)
{
	int w = high - low + 1;
	return (w == 64 ? ~(uint64_t)0 : (((uint64_t)1 << w) - 1)) << low;
}

/* a <pattern> or <assert>: its bits; x bits go to *DC (the caller refuses them in an assert) */
static void pattern_bits(const X *p, int *low, int *high, uint64_t *match, uint64_t *dc)
{
	char *t = squeeze(own_text(p));
	int n, i;
	bitrange(p, low, high);
	n = (int)strlen(t);
	if (n != *high - *low + 1)
		die("%s line %d: <%s> bits %d..%d are %d bits, its text \"%s\" %d", cur_file, p->line, p->tag, *low,
		    *high, *high - *low + 1, t, n);
	*match = *dc = 0;
	for (i = 0; i < n; i++) {
		uint64_t bit = (uint64_t)1 << (*high - i);
		if (t[i] == '1')
			*match |= bit;
		else if (t[i] == 'x')
			*dc |= bit;
		else if (t[i] != '0')
			die("%s line %d: <%s> \"%s\" has the character '%c'", cur_file, p->line, p->tag, t, t[i]);
	}
}

static char *expr_text(const X *e)
{
	static const char *const ok[] = {"name", NULL};
	known_attrs(e, ok);
	return squeeze(own_text(e));
}

static void read_case(Case *c, const X *x, Bitset *b, int dflt)
{
	size_t i;
	for (i = 0; i < x->nkid; i++) {
		const X *k = x->kid[i];
		if (is(k, "display")) {
			c->display = squeeze(own_text(k));
			continue;
		}
		if (!k->tag || is(k, "doc") || is(k, "encode") || is(k, "gen") ||
		    (dflt && (is(k, "override") || is(k, "pattern"))) || (!dflt && is(k, "expr")))
			continue;
		if (is(k, "field")) {
			static const char *const ok[] = {"name", "low", "high", "pos", "type", "display", NULL};
			static const char *const pok[] = {"name", "as", NULL};
			Field *f;
			size_t j;
			known_attrs(k, ok);
			c->f = xrealloc(c->f, (c->nf + 1) * sizeof *c->f);
			f = &c->f[c->nf++];
			memset(f, 0, sizeof *f);
			f->name = xstrdup(need(k, "name"));
			f->type = xstrdup(need(k, "type"));
			bitrange(k, &f->low, &f->high);
			for (j = 0; j < k->nkid; j++) {
				const X *pa = k->kid[j];
				if (!pa->tag || is(pa, "doc"))
					continue;
				if (!is(pa, "param"))
					die("%s line %d: <field> holds <%s>, which adrenogen does not read", cur_file, pa->line,
					    pa->tag);
				known_attrs(pa, pok);
				f->params = xrealloc(f->params, (f->nparams + 2) * sizeof *f->params);
				f->params[f->nparams++] = xstrdup(need(pa, "name"));
				f->params[f->nparams++] = xstrdup(attr(pa, "as") ? attr(pa, "as") : need(pa, "name"));
			}
		} else if (is(k, "derived")) {
			static const char *const ok[] = {"name", "expr", "type", "display", "width", NULL};
			Derived *d;
			known_attrs(k, ok);
			c->d = xrealloc(c->d, (c->nd + 1) * sizeof *c->d);
			d = &c->d[c->nd++];
			d->name = xstrdup(need(k, "name"));
			d->type = xstrdup(need(k, "type"));
			d->width = attr(k, "width") ? (int)number(k, "width", attr(k, "width")) : 0;
			if (attr(k, "expr"))
				d->expr = xstrdup(attr(k, "expr"));
			else if (child(k, "expr"))
				d->expr = expr_text(child(k, "expr"));
			else
				die("%s line %d: derived %s has no expression", cur_file, k->line, d->name);
		} else if (is(k, "assert") || (!dflt && is(k, "pattern"))) {
			static const char *const ok[] = {"low", "high", "pos", NULL};
			Assert *a;
			uint64_t dc;
			known_attrs(k, ok);
			if (is(k, "assert")) {
				c->a = xrealloc(c->a, (c->na + 1) * sizeof *c->a);
				a = &c->a[c->na++];
			} else {
				c->pat = xrealloc(c->pat, (c->npat + 1) * sizeof *c->pat);
				a = &c->pat[c->npat++];
			}
			pattern_bits(k, &a->low, &a->high, &a->value, &dc);
			if (dc)
				die("%s line %d: <%s> has x bits", cur_file, k->line, k->tag);
			a->value >>= a->low;
		} else
			die("%s line %d: <%s> in <bitset %s> is not read by adrenogen", cur_file, k->line, k->tag, b->name);
	}
}

/* every bit of B's default case: patterns, fields, asserts, each once */
static void bitset_bits(Bitset *b, const X *x)
{
	Case *d = &b->c[b->nc - 1];
	size_t i;
	uint64_t defined = 0;
#define DEFINE(m, what, nm, lo, hi)                                                                         \
	do {                                                                                                    \
		if (defined & (m))                                                                                  \
			die("%s line %d: bitset %s defines bits %d..%d (%s %s) twice", cur_file, x->line, b->name, lo, \
			    hi, what, nm);                                                                              \
		defined |= (m);                                                                                     \
	} while (0)
	for (i = 0; i < x->nkid; i++) {
		const X *k = x->kid[i];
		if (is(k, "pattern")) {
			static const char *const ok[] = {"low", "high", "pos", NULL};
			int low, high;
			uint64_t match, dc;
			known_attrs(k, ok);
			pattern_bits(k, &low, &high, &match, &dc);
			DEFINE(ones(low, high), "pattern", "", low, high);
			b->match |= match;
			b->dontcare |= dc;
			b->mask |= ones(low, high);
		}
	}
	for (i = 0; i < d->nf; i++) {
		DEFINE(ones(d->f[i].low, d->f[i].high), "field", d->f[i].name, d->f[i].low, d->f[i].high);
		b->field_mask |= ones(d->f[i].low, d->f[i].high);
	}
	for (i = 0; i < d->na; i++) {
		DEFINE(ones(d->a[i].low, d->a[i].high), "assert", "", d->a[i].low, d->a[i].high);
		b->field_mask |= ones(d->a[i].low, d->a[i].high);
	}
#undef DEFINE
}

static void read_bitset(const X *x)
{
	static const char *const ok[] = {"name", "size", "extends", NULL};
	Bitset *b;
	size_t i;
	known_attrs(x, ok);
	bs = xrealloc(bs, (nbs + 1) * sizeof *bs);
	b = &bs[nbs++];
	memset(b, 0, sizeof *b);
	b->name = xstrdup(need(x, "name"));
	b->file = xstrdup(cur_file);
	b->line = x->line;
	b->gen_min = b->gen_max = -1;
	if (attr(x, "size")) {
		if (attr(x, "extends"))
			die("%s line %d: bitset %s has a size and extends", cur_file, x->line, b->name);
		b->size = (int)number(x, "size", attr(x, "size"));
		if (b->size < 1 || b->size > 64)
			die("%s line %d: bitset %s is %d bits; adrenogen reads up to 64", cur_file, x->line, b->name, b->size);
	} else
		b->extends = xstrdup(need(x, "extends"));
	for (i = 0; i < x->nkid; i++) {
		const X *k = x->kid[i];
		if (is(k, "gen")) {
			static const char *const gok[] = {"min", "max", NULL};
			known_attrs(k, gok);
			if (attr(k, "min"))
				b->gen_min = number(k, "min", attr(k, "min"));
			if (attr(k, "max"))
				b->gen_max = number(k, "max", attr(k, "max"));
		} else if (is(k, "encode")) {
			static const char *const eok[] = {"type", "case-prefix", NULL};
			static const char *const mok[] = {"name", "force", NULL};
			size_t j;
			known_attrs(k, eok);
			for (j = 0; j < k->nkid; j++)
				if (k->kid[j]->tag) {
					if (!is(k->kid[j], "map"))
						die("%s line %d: <encode> holds <%s>", cur_file, k->kid[j]->line, k->kid[j]->tag);
					known_attrs(k->kid[j], mok);
				}
		} else if (is(k, "override")) {
			static const char *const ook[] = {"expr", NULL};
			Case *c;
			known_attrs(k, ook);
			b->c = xrealloc(b->c, (b->nc + 1) * sizeof *b->c);
			c = &b->c[b->nc++];
			memset(c, 0, sizeof *c);
			if (attr(k, "expr"))
				c->expr = xstrdup(attr(k, "expr"));
			else if (child(k, "expr"))
				c->expr = expr_text(child(k, "expr"));
			else
				die("%s line %d: an override of %s has no expression", cur_file, k->line, b->name);
			read_case(c, k, b, 0);
		}
	}
	b->c = xrealloc(b->c, (b->nc + 1) * sizeof *b->c);
	memset(&b->c[b->nc], 0, sizeof *b->c);
	b->nc++;
	read_case(&b->c[b->nc - 1], x, b, 1);
	bitset_bits(b, x);
}

typedef struct {
	char *name, *text;
} Expr;
static Expr *exprs;
static size_t nexprs;

typedef struct {
	char *name;
	char **vals; /* val, display, name (NULL: none) ... */
	size_t nvals;
} Enum;
static Enum *enums;
static size_t nenums;

static void load_isa(const char *root, const char *rel)
{
	const File *f;
	size_t i, at;
	for (i = 0; i < nfiles; i++)
		if (!strcmp(files[i].rel, rel))
			return;
	f = load(root, rel);
	at = (size_t)(f - files);
	cur_file = files[at].rel;
	if (!is(files[at].doc, "isa"))
		die("%s is no isaspec file (<%s>)", rel, files[at].doc->tag);
	for (i = 0; i < files[at].doc->nkid; i++) {
		const X *k = files[at].doc->kid[i];
		cur_file = files[at].rel;
		if (!k->tag || is(k, "doc"))
			continue;
		if (is(k, "import")) {
			static const char *const ok[] = {"file", NULL};
			known_attrs(k, ok);
			load_isa(root, need(k, "file"));
		} else if (is(k, "bitset"))
			read_bitset(k);
		else if (is(k, "expr")) {
			exprs = xrealloc(exprs, (nexprs + 1) * sizeof *exprs);
			exprs[nexprs].name = xstrdup(need(k, "name"));
			exprs[nexprs++].text = expr_text(k);
		} else if (is(k, "enum")) {
			static const char *const ok[] = {"name", NULL};
			static const char *const vok[] = {"val", "display", "name", NULL};
			Enum *e;
			size_t j;
			known_attrs(k, ok);
			enums = xrealloc(enums, (nenums + 1) * sizeof *enums);
			e = &enums[nenums++];
			memset(e, 0, sizeof *e);
			e->name = xstrdup(need(k, "name"));
			for (j = 0; j < k->nkid; j++) {
				const X *v = k->kid[j];
				if (!v->tag || is(v, "doc"))
					continue;
				if (!is(v, "value"))
					die("%s line %d: <enum> holds <%s>", cur_file, v->line, v->tag);
				known_attrs(v, vok);
				(void)number(v, "val", need(v, "val"));
				e->vals = xrealloc(e->vals, (e->nvals + 3) * sizeof *e->vals);
				e->vals[e->nvals++] = xstrdup(need(v, "val"));
				e->vals[e->nvals++] = xstrdup(need(v, "display"));
				e->vals[e->nvals++] = attr(v, "name") ? xstrdup(attr(v, "name")) : NULL;
			}
		} else
			die("%s line %d: <isa> holds <%s>, which adrenogen does not read", cur_file, k->line, k->tag);
	}
}

/* the one bitset named NAME (an extends or a field's type must name one) */
static Bitset *bitset_named(const char *name, const Bitset *from)
{
	Bitset *r = NULL;
	size_t i;
	for (i = 0; i < nbs; i++)
		if (!strcmp(bs[i].name, name)) {
			if (r)
				die("%s line %d: bitset %s names %s, which is defined twice (lines %d and %d)", from->file,
				    from->line, from->name, name, r->line, bs[i].line);
			r = &bs[i];
		}
	return r;
}

static int enum_named(const char *name)
{
	size_t i;
	for (i = 0; i < nenums; i++)
		if (!strcmp(enums[i].name, name))
			return 1;
	return 0;
}

static Bitset *parent(const Bitset *b)
{
	Bitset *p;
	if (!b->extends)
		return NULL;
	p = bitset_named(b->extends, b);
	if (!p)
		die("%s line %d: bitset %s extends %s, which no bitset is", b->file, b->line, b->name, b->extends);
	return p;
}

static const Bitset *root_of(const Bitset *b)
{
	while (b->extends)
		b = parent(b);
	return b;
}

static long long gen_min(const Bitset *b)
{
	long long m = b->gen_min < 0 ? 0 : b->gen_min;
	if (b->extends) {
		long long pm = gen_min(parent(b));
		if (b->gen_min >= 0 && b->gen_min < pm)
			die("%s line %d: bitset %s's min gen %lld is below its parent's %lld", b->file, b->line, b->name,
			    b->gen_min, pm);
		return m > pm ? m : pm;
	}
	return m;
}

static long long gen_max(const Bitset *b)
{
	long long m = b->gen_max < 0 ? -1 : b->gen_max;
	if (b->extends) {
		long long pm = gen_max(parent(b));
		if (m < 0)
			return pm;
		if (pm >= 0 && m > pm)
			die("%s line %d: bitset %s's max gen %lld is above its parent's %lld", b->file, b->line, b->name, m,
			    pm);
		return m;
	}
	return m;
}

static const char *const builtin_isa_types[] = {"branch", "absbranch", "int",      "uint",   "hex",
						"offset", "uoffset",   "float",    "bool",   "bool_inv",
						"enum",   "custom",    NULL};

static void check_field(const Bitset *b, const Field *f)
{
	size_t i;
	const Bitset *t;
	int size = root_of(b)->size;
	if (f->high >= size)
		die("%s line %d: %s.%s bits %d..%d are outside its %d bits", b->file, b->line, b->name, f->name, f->low,
		    f->high, size);
	for (i = 0; builtin_isa_types[i]; i++)
		if (!strcmp(f->type, builtin_isa_types[i])) {
			if (!strcmp(f->type, "float") && f->high - f->low + 1 != 16 && f->high - f->low + 1 != 32)
				die("%s line %d: %s.%s is a float of %d bits", b->file, b->line, b->name, f->name,
				    f->high - f->low + 1);
			return;
		}
	if (enum_named(f->type))
		return;
	t = bitset_named(f->type, b);
	if (!t)
		die("%s line %d: %s.%s has the type %s, which is no builtin type, enum or bitset", b->file, b->line,
		    b->name, f->name, f->type);
	if (root_of(t)->size != f->high - f->low + 1)
		die("%s line %d: %s.%s is %d bits, its type %s %d", b->file, b->line, b->name, f->name,
		    f->high - f->low + 1, f->type, root_of(t)->size);
}

static void put_fields(const Field *f, size_t nf)
{
	size_t i, j;
	fprintf(out, " (");
	for (i = 0; i < nf; i++) {
		fprintf(out, "%s(", i ? "\n    " : "");
		str(f[i].name);
		fprintf(out, " %d %d ", f[i].low, f[i].high);
		str(f[i].type);
		if (f[i].nparams) {
			fprintf(out, " :params (");
			for (j = 0; j < f[i].nparams; j += 2) {
				fprintf(out, "%s(", j ? " " : "");
				str(f[i].params[j]);
				fputc(' ', out);
				str(f[i].params[j + 1]);
				fputc(')', out);
			}
			fputc(')', out);
		}
		fputc(')', out);
	}
	fputc(')', out);
}

static void put_derived(const Derived *d, size_t nd)
{
	size_t i;
	fprintf(out, " (");
	for (i = 0; i < nd; i++) {
		fprintf(out, "%s(", i ? " " : "");
		str(d[i].name);
		fputc(' ', out);
		str(d[i].expr);
		fputc(' ', out);
		str(d[i].type);
		if (d[i].width)
			fprintf(out, " :width %d", d[i].width);
		fputc(')', out);
	}
	fputc(')', out);
}

static void put_asserts(const Assert *a, size_t na)
{
	size_t i;
	fprintf(out, " (");
	for (i = 0; i < na; i++)
		fprintf(out, "%s(%d %d #x%" PRIx64 ")", i ? " " : "", a[i].low, a[i].high, a[i].value);
	fputc(')', out);
}

/* the mnemonic a display template prints: the template's text after its leading {FIELD} groups (the
   flags: {SY}{SS}{JP}{REPEAT}{UL}), up to a {, a space or its end, without a trailing '.'; {NAME} is the
   leaf's name. NULL when the template starts with no text */
static char *stem_of(const char *display, const char *name)
{
	const char *p = display, *e;
	char *r;
	while (*p == '{') {
		const char *close = strchr(p, '}');
		if (!close)
			return NULL;
		if (close - p == 5 && !strncmp(p, "{NAME}", 6))
			return xstrdup(name);
		p = close + 1;
	}
	e = p;
	while (*e && *e != '{' && *e != ' ')
		e++;
	while (e > p && e[-1] == '.')
		e--;
	if (e == p)
		return NULL;
	r = xmalloc((size_t)(e - p) + 1);
	memcpy(r, p, (size_t)(e - p));
	r[e - p] = 0;
	return r;
}

static void put_stem(char ***stems, size_t *n, char *s)
{
	size_t i;
	if (!s)
		return;
	for (i = 0; i < *n; i++)
		if (!strcmp((*stems)[i], s))
			return;
	*stems = xrealloc(*stems, (*n + 1) * sizeof **stems);
	(*stems)[(*n)++] = s;
}

/* sort fields by their low bit, highest first (as an encoding is read) */
static int field_cmp(const void *a, const void *b)
{
	return ((const Field *)b)->low - ((const Field *)a)->low;
}

static void write_leaf(Bitset *leaf)
{
	const Bitset *b;
	uint64_t defined = 0, match = 0, dc = 0, mask = 0, all;
	Field *f = NULL;
	Derived *d = NULL;
	Assert *a = NULL;
	size_t nf = 0, nd = 0, na = 0, i, j;
	int size = root_of(leaf)->size;
	long long gmin = gen_min(leaf), gmax = gen_max(leaf);
	all = size == 64 ? ~(uint64_t)0 : (((uint64_t)1 << size) - 1);
	for (b = leaf; b; b = parent(b)) {
		const Case *c = &b->c[b->nc - 1];
		uint64_t bits = b->mask | b->field_mask;
		if (defined & bits)
			die("%s line %d: bitset %s and its ancestor %s both define bits %#" PRIx64, leaf->file, leaf->line,
			    leaf->name, b->name, defined & bits);
		defined |= bits;
		match |= b->match;
		dc |= b->dontcare;
		mask |= b->mask;
		for (i = 0; i < c->nf; i++) {
			for (j = 0; j < nf; j++)
				if (!strcmp(f[j].name, c->f[i].name))
					die("%s line %d: leaf %s has two fields %s", leaf->file, leaf->line, leaf->name,
					    c->f[i].name);
			check_field(b, &c->f[i]);
			f = xrealloc(f, (nf + 1) * sizeof *f);
			f[nf++] = c->f[i];
		}
		for (i = 0; i < c->nd; i++) {
			d = xrealloc(d, (nd + 1) * sizeof *d);
			d[nd++] = c->d[i];
		}
		for (i = 0; i < c->na; i++) {
			a = xrealloc(a, (na + 1) * sizeof *a);
			a[na++] = c->a[i];
		}
		for (i = 0; i + 1 < b->nc; i++)
			for (j = 0; j < b->c[i].nf; j++)
				check_field(b, &b->c[i].f[j]);
	}
	if (defined != all)
		die("%s line %d: leaf bitset %s leaves bits %#" PRIx64 " undefined", leaf->file, leaf->line, leaf->name,
		    all & ~defined);
	qsort(f, nf, sizeof *f, field_cmp);
	fprintf(out, "(defir3-leaf ");
	str(leaf->name);
	fputc(' ', out);
	str(root_of(leaf)->name);
	fprintf(out, " :fixed #x%" PRIx64 " :match #x%" PRIx64, mask & ~dc, match);
	if (dc)
		fprintf(out, " :dontcare #x%" PRIx64, dc);
	if (gmin > 0 || gmax >= 0) {
		fprintf(out, " :gen (%lld ", gmin);
		if (gmax >= 0)
			fprintf(out, "%lld)", gmax);
		else
			fputs("nil)", out);
	}
	{
		/* the mnemonics its display templates print: the nearest default display, and every override's */
		char **stems = NULL;
		size_t nstems = 0;
		int dflt = 0;
		for (b = leaf; b; b = parent(b)) {
			if (!dflt && b->c[b->nc - 1].display) {
				put_stem(&stems, &nstems, stem_of(b->c[b->nc - 1].display, leaf->name));
				dflt = 1;
			}
			for (i = 0; i + 1 < b->nc; i++)
				if (b->c[i].display)
					put_stem(&stems, &nstems, stem_of(b->c[i].display, leaf->name));
		}
		if (nstems) {
			fprintf(out, " :mnemonics (");
			for (i = 0; i < nstems; i++) {
				fputs(i ? " " : "", out);
				str(stems[i]);
			}
			fputc(')', out);
		}
	}
	fprintf(out, "\n  :chain (");
	for (b = leaf; b; b = parent(b)) {
		fputs(b == leaf ? "" : " ", out);
		str(b->name);
	}
	fputc(')', out);
	fprintf(out, "\n  :fields");
	put_fields(f, nf);
	if (nd) {
		fprintf(out, "\n  :derived");
		put_derived(d, nd);
	}
	if (na) {
		fprintf(out, "\n  :asserts");
		put_asserts(a, na);
	}
	{
		int any = 0;
		for (b = leaf; b; b = parent(b))
			for (i = 0; i + 1 < b->nc; i++) {
				const Case *c = &b->c[i];
				fprintf(out, "%s\n   (:in ", any ? "" : "\n  :cases (");
				any = 1;
				str(b->name);
				fprintf(out, " :expr ");
				str(c->expr);
				if (c->nf) {
					Field *cf = xmalloc(c->nf * sizeof *cf);
					memcpy(cf, c->f, c->nf * sizeof *cf);
					qsort(cf, c->nf, sizeof *cf, field_cmp);
					fprintf(out, "\n    :fields");
					put_fields(cf, c->nf);
					free(cf);
				}
				if (c->nd) {
					fprintf(out, "\n    :derived");
					put_derived(c->d, c->nd);
				}
				if (c->na) {
					fprintf(out, "\n    :asserts");
					put_asserts(c->a, c->na);
				}
				if (c->npat) {
					fprintf(out, "\n    :patterns");
					put_asserts(c->pat, c->npat);
				}
				fputc(')', out);
			}
		if (any)
			fputc(')', out);
	}
	fprintf(out, ")\n");
	free(f);
	free(d);
	free(a);
}

static void write_ir3(const char *mesa)
{
	char *root = cat3(mesa, "/", "src/freedreno/isa");
	size_t i, j, first = nfiles, nleaves = 0, nroots = 0;
	load_isa(root, "ir3.xml");
	for (i = 0; i < nbs; i++)
		if (bs[i].extends)
			parent(&bs[i])->extended = 1;
	open_out("ir3.lisp");
	fprintf(out, ";;;; ir3.lisp - the Adreno shader ISA ir3: enums, expressions, roots, every leaf bitset "
		     "flattened (generated by tools/adrenogen, do not edit).\n");
	fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
	fprintf(out, ";;;; From Mesa %s's ir3 description ([MESAFD]), src/freedreno/isa/: ir3.xml and what it "
		     "imports, read in this order:\n",
		version);
	for (i = first; i < nfiles; i++)
		fprintf(out, ";;;;   %s\n", files[i].rel);
	fprintf(out, ";;;; The release tarball's SHA-512 is %s.\n", sha512);
	fprintf(out, ";;;; Their copyright lines:\n");
	for (i = first; i < nfiles; i++)
		copyright_lines(files[i].rel, files[i].text);
	fprintf(out, ";;;; whose licence is MIT (the text each file carries):\n");
	{
		/* ir3.xml's licence comment, between its copyright line and the comment's end */
		const char *t = files[first].text, *s = strstr(t, "Permission is hereby granted"), *e;
		if (!s)
			die("ir3.xml carries no MIT licence text");
		e = strstr(s, "-->");
		if (!e)
			die("ir3.xml's licence comment does not end");
		{
			char *lic = xmalloc((size_t)(e - s) + 1);
			memcpy(lic, s, (size_t)(e - s));
			lic[e - s] = 0;
			licence_lines(lic);
			free(lic);
		}
	}
	fprintf(out, ";;;; Data only: bit positions, the fixed bits and their values, field names and types, the "
		     "generations\n;;;; (isaspec's gpu id: 100 times the chip's generation, 600 for every a6xx), the "
		     "expressions' text,\n;;;; the mnemonics the display templates print (:mnemonics; the rest of "
		     "the templates and the encoder\n;;;; maps are not read). :fixed are the bits a word must have as "
		     ":match has them; :dontcare the\n;;;; pattern's x bits; :chain the leaf and its ancestors.\n");
	fprintf(out, ";;;; Regenerate: cmake -DXSPE_REGEN=ON, target adreno-regen (src/isa/adreno/README.md).\n\n");
	fprintf(out, "(in-package :isa.adreno)\n\n;;; enumerations\n\n");
	for (i = 0; i < nenums; i++) {
		fprintf(out, "(defir3-enum ");
		str(enums[i].name);
		for (j = 0; j < enums[i].nvals; j += 3) {
			char *end;
			fprintf(out, "\n  (%lld ", strtoll(enums[i].vals[j], &end, 0));
			str(enums[i].vals[j + 1]);
			if (enums[i].vals[j + 2]) {
				fputc(' ', out);
				str(enums[i].vals[j + 2]);
			}
			fputc(')', out);
		}
		fprintf(out, ")\n");
	}
	fprintf(out, "\n;;; named expressions\n\n");
	for (i = 0; i < nexprs; i++) {
		fprintf(out, "(defir3-expr ");
		str(exprs[i].name);
		fputc(' ', out);
		str(exprs[i].text);
		fprintf(out, ")\n");
	}
	fprintf(out, "\n;;; roots: (defir3-root name bits)\n\n");
	for (i = 0; i < nbs; i++)
		if (!bs[i].extends) {
			fprintf(out, "(defir3-root ");
			str(bs[i].name);
			fprintf(out, " %d)\n", bs[i].size);
			nroots++;
		}
	fprintf(out, "\n;;; leaves, in the files' order\n\n");
	for (i = 0; i < nbs; i++)
		if (!bs[i].extended) {
			write_leaf(&bs[i]);
			nleaves++;
		}
	fprintf(out, "\n;;; %zu roots, %zu leaves\n", nroots, nleaves);
	close_out();
}

int main(int argc, char **argv)
{
	const char *mesa = NULL;
	int a;
	for (a = 1; a < argc; a++) {
		if (!strcmp(argv[a], "--mesa") && a + 1 < argc)
			mesa = argv[++a];
		else if (!strcmp(argv[a], "--version") && a + 1 < argc)
			version = argv[++a];
		else if (!strcmp(argv[a], "--sha512") && a + 1 < argc)
			sha512 = argv[++a];
		else if (!strcmp(argv[a], "-o") && a + 1 < argc)
			outdir = argv[++a];
		else
			die("unknown argument %s (usage: adrenogen --mesa DIR --version VERSION --sha512 HEX -o OUTDIR)",
			    argv[a]);
	}
	if (!mesa || !version || !sha512 || !outdir)
		die("usage: adrenogen --mesa DIR --version VERSION --sha512 HEX -o OUTDIR");
	write_regs(mesa);
	write_ir3(mesa);
	return 0;
}

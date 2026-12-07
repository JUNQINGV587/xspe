/* SPDX-License-Identifier: GPL-3.0-or-later */
/* i915gen: the Intel GPU description's tables (src/isa/i915/gen) from Mesa's genxml and its EU encodings.

     i915gen --mesa DIR --version VERSION --sha512 HEX -o OUTDIR

   DIR is a Mesa source tree, the release tarball cpmfile.json pins (entry "mesa"; VERSION and its SHA-512 are
   named in the output's headers). Reads

     src/intel/genxml/gen90.xml, gen110.xml, gen120.xml, gen125.xml and what each imports (gen80.xml down to
       gen40.xml): the command streamer's commands (<instruction>), the structs they and the GPU's memory
       hold (<struct>), the enumerations (<enum>) and the MMIO registers (<register>) of each generation
     src/intel/compiler/gen/pre_xe.json, xe.json: the EU instruction encodings (Pre_Xe, Xe, Xe2, Xe3P,
       Xe3P_64bit): each field's bit ranges, the sub-fields relative to a field, the compact (64-bit) fields
     src/intel/compiler/gen/gen_opcodes.py: the EU opcodes, each with its format, its sources and its
       opcode number in each encoding

   and writes

     OUTDIR/structs.lisp  every enumeration and struct (DEFI915-ENUM, DEFI915-STRUCT)
     OUTDIR/cmds.lisp     every command (DEFI915-CMD)
     OUTDIR/mmio.lisp     every register (DEFI915-REG)
     OUTDIR/eu.lisp       the encodings and the opcodes (DEFI915-ENCODING, DEFI915-OP)

   each form with the generations it is in (:gens, Mesa's verx10: 90 110 120 125). A generation's set is its
   file's own items and, by name, what it imports and does not exclude or redefine (intel_genxml.py's
   merge_imported); one form serves every generation where the item reads the same.

   Data only: names, numbers, bit positions, the type names. Every element and attribute the formats have is
   known here; one the generator does not know stops it with the file, the line and the name. It checks that
   every field's bits lie in its element (a struct's or a command's length, a register's, a group's size),
   that every field type is a builtin, a fixed-point type, an enum or a struct of the same generation, and
   that the EU ranges pair up. The output depends only on the input: a rerun gives identical bytes. */
#include <ctype.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "xmlr.h"

/* ---- errors, memory, files --------------------------------------------------------------------------- */

static void die(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	fprintf(stderr, "i915gen: ");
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
	long len = 0;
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

/* a growing string */
typedef struct {
	char *p;
	size_t n, cap;
} Buf;

static void bput(Buf *b, const char *fmt, ...)
{
	va_list ap;
	int k;
	for (;;) {
		va_start(ap, fmt);
		k = vsnprintf(b->p ? b->p + b->n : NULL, b->p ? b->cap - b->n : 0, fmt, ap);
		va_end(ap);
		if (k < 0)
			die("cannot format output");
		if (b->p && b->n + (size_t)k < b->cap)
			break;
		b->cap = (b->cap + (size_t)k + 1) * 2;
		b->p = xrealloc(b->p, b->cap);
	}
	b->n += (size_t)k;
}

/* a Lisp string of S (\ and " escaped) */
static void bstr(Buf *b, const char *s)
{
	bput(b, "\"");
	for (; *s; s++) {
		if (*s == '"' || *s == '\\')
			bput(b, "\\");
		bput(b, "%c", *s);
	}
	bput(b, "\"");
}

static const char *mesa_dir, *outdir, *version, *sha512;

/* ---- genxml: reading ------------------------------------------------------------------------------------ */

static const char *cur_file;

static void known_attrs(const X *x, const char *const *allowed)
{
	size_t i, k;
	for (i = 0; i + 1 < x->nattr; i += 2) {
		for (k = 0; allowed[k]; k++)
			if (!strcmp(x->attr[i], allowed[k]))
				break;
		if (!allowed[k])
			die("%s line %d: <%s> has the attribute %s=\"%s\", which i915gen does not read", cur_file, x->line,
			    x->tag, x->attr[i], x->attr[i + 1]);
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

static int boolean(const X *x, const char *name)
{
	const char *v = attr(x, name);
	if (!v || !strcmp(v, "false"))
		return 0;
	if (!strcmp(v, "true"))
		return 1;
	die("%s line %d: <%s> %s=\"%s\" is neither true nor false", cur_file, x->line, x->tag, name, v);
	return 0;
}

/* gen_pack_header.py's Value: dont_use is a number, set when not 0 */
static int dont_use(const X *v)
{
	return attr(v, "dont_use") && number(v, "dont_use", attr(v, "dont_use")) != 0;
}

/* the element children of X, each one of the TAGS (a NULL-terminated list); text must be blank */
static void known_kids(const X *x, const char *const *tags)
{
	size_t i, k;
	const char *s;
	for (i = 0; i < x->nkid; i++) {
		const X *c = x->kid[i];
		if (!c->tag) {
			for (s = c->text; *s; s++)
				if (!isspace((unsigned char)*s))
					die("%s line %d: <%s> holds text, which i915gen does not read", cur_file, c->line, x->tag);
			continue;
		}
		for (k = 0; tags[k]; k++)
			if (!strcmp(c->tag, tags[k]))
				break;
		if (!tags[k])
			die("%s line %d: <%s> holds a <%s>, which i915gen does not read", cur_file, c->line, x->tag, c->tag);
	}
}

/* one item of a generation: an enum, struct, instruction or register, and the file it is from */
typedef struct {
	const char *tag, *name, *file;
	const X *x;
} Item;

typedef struct {
	Item *v;
	size_t n;
} Items;

static void items_add(Items *s, Item it)
{
	s->v = xrealloc(s->v, (s->n + 1) * sizeof *s->v);
	s->v[s->n++] = it;
}

static const Item *items_find(const Items *s, const char *tag, const char *name)
{
	size_t i;
	for (i = 0; i < s->n; i++)
		if (!strcmp(s->v[i].tag, tag) && !strcmp(s->v[i].name, name))
			return &s->v[i];
	return NULL;
}

/* the files read, in the order first read, for the headers */
static char *read_files[64];
static size_t nread_files;

typedef struct {
	char *rel;
	X *doc;
} Doc;
static Doc docs[64];
static size_t ndocs;

static const X *load_doc(const char *rel)
{
	size_t i, n;
	char *text;
	for (i = 0; i < ndocs; i++)
		if (!strcmp(docs[i].rel, rel))
			return docs[i].doc;
	if (ndocs == sizeof docs / sizeof docs[0])
		die("too many genxml files");
	text = read_file(cat3(mesa_dir, "/", rel), &n);
	docs[ndocs].rel = xstrdup(rel);
	docs[ndocs].doc = parse_xml(text, n, cat3("i915gen: ", rel, ""));
	read_files[nread_files++] = docs[ndocs].rel;
	return docs[ndocs++].doc;
}

static const char *const field_attrs[] = {"name", "dword", "bits", "start", "end", "type", "default", "prefix",
					  "nonzero", NULL};
static const char *const group_attrs[] = {"count", "dword", "offset_bits", "start", "size", NULL};
static const char *const value_attrs[] = {"name", "value", "dont_use", NULL};

/* check every element and attribute below a struct, instruction or register (fields, groups, values) */
static void check_body(const X *x)
{
	static const char *const body_kids[] = {"field", "group", NULL};
	static const char *const field_kids[] = {"value", NULL};
	static const char *const none[] = {NULL};
	size_t i, k;
	known_kids(x, body_kids);
	for (i = 0; i < x->nkid; i++) {
		const X *c = x->kid[i];
		if (!c->tag)
			continue;
		if (!strcmp(c->tag, "group")) {
			known_attrs(c, group_attrs);
			check_body(c);
		} else {
			known_attrs(c, field_attrs);
			known_kids(c, field_kids);
			for (k = 0; k < c->nkid; k++)
				if (c->kid[k]->tag) {
					known_attrs(c->kid[k], value_attrs);
					known_kids(c->kid[k], none);
				}
		}
	}
}

/* the items of genxml file REL (relative to src/intel/genxml) with its imports merged, as intel_genxml.py's
   merge_imported takes them: an imported item is kept unless the file defines one of the same tag and name
   or the import excludes its name */
static void load_genxml(const char *rel, Items *out, char **gen_name)
{
	static const char *const root_attrs[] = {"name", "gen", NULL};
	static const char *const root_kids[] = {"import", "enum", "struct", "instruction", "register", NULL};
	static const char *const import_attrs[] = {"name", NULL};
	static const char *const import_kids[] = {"exclude", NULL};
	static const char *const enum_attrs[] = {"name", "prefix", NULL};
	static const char *const enum_kids[] = {"value", NULL};
	static const char *const struct_attrs[] = {"name", "length", NULL};
	static const char *const instr_attrs[] = {"name", "bias", "length", "engine", NULL};
	static const char *const reg_attrs[] = {"name", "length", "num", NULL};
	static const char *const none[] = {NULL};
	char *path = cat3("src/intel/genxml/", rel, "");
	const X *doc = load_doc(path);
	Items own = {0};
	size_t i, j, k;
	cur_file = path;
	if (!is(doc, "genxml"))
		die("%s: the document element is <%s>, not <genxml>", path, doc->tag);
	known_attrs(doc, root_attrs);
	known_kids(doc, root_kids);
	if (gen_name)
		*gen_name = xstrdup(need(doc, "name"));
	for (i = 0; i < doc->nkid; i++) {
		const X *c = doc->kid[i];
		Item it;
		if (!c->tag || !strcmp(c->tag, "import"))
			continue;
		cur_file = path;
		if (!strcmp(c->tag, "enum")) {
			known_attrs(c, enum_attrs);
			known_kids(c, enum_kids);
			for (k = 0; k < c->nkid; k++)
				if (c->kid[k]->tag) {
					known_attrs(c->kid[k], value_attrs);
					known_kids(c->kid[k], none);
				}
		} else {
			known_attrs(c, !strcmp(c->tag, "struct") ? struct_attrs
				       : !strcmp(c->tag, "instruction") ? instr_attrs
									: reg_attrs);
			check_body(c);
		}
		it.tag = c->tag;
		it.name = need(c, "name");
		it.file = path;
		it.x = c;
		if (items_find(&own, it.tag, it.name))
			die("%s line %d: a second <%s> %s", path, c->line, it.tag, it.name);
		items_add(&own, it);
	}
	for (i = 0; i < own.n; i++)
		items_add(out, own.v[i]);
	for (i = 0; i < doc->nkid; i++) {
		const X *c = doc->kid[i];
		const char *excl[256];
		size_t nexcl = 0;
		Items imp = {0};
		if (!c->tag || strcmp(c->tag, "import"))
			continue;
		cur_file = path;
		known_attrs(c, import_attrs);
		known_kids(c, import_kids);
		for (k = 0; k < c->nkid; k++)
			if (c->kid[k]->tag) {
				known_attrs(c->kid[k], import_attrs);
				known_kids(c->kid[k], none);
				if (nexcl == sizeof excl / sizeof excl[0])
					die("%s line %d: too many excludes", path, c->line);
				excl[nexcl++] = need(c->kid[k], "name");
			}
		if (strchr(need(c, "name"), '/'))
			die("%s line %d: an import from another folder (%s)", path, c->line, need(c, "name"));
		load_genxml(need(c, "name"), &imp, NULL);
		for (j = 0; j < imp.n; j++) {
			int skip = items_find(&own, imp.v[j].tag, imp.v[j].name) != NULL;
			for (k = 0; k < nexcl && !skip; k++)
				skip = !strcmp(excl[k], imp.v[j].name);
			if (!skip)
				items_add(out, imp.v[j]);
		}
	}
}

/* ---- genxml: one item as Lisp ---------------------------------------------------------------------------- */

static const Items *cur_items; /* the generation's items, for the field types */
static int cur_gen;

/* the fields outside their element, each once: "file line: text" */
static char *outside[4096];
static const char *outside_tag[4096];
static size_t noutside;
static const char *cur_tag;

static void note_outside(const X *c, const char *owner, long long lo, long long hi, long long limit)
{
	Buf b = {0};
	size_t i;
	if (is(c, "group"))
		bput(&b, "%s line %d: %s's group at bits %lld..%lld, past its %lld bits", cur_file + 17, c->line, owner, lo,
		     hi, limit);
	else
		bput(&b, "%s line %d: %s's field \"%s\" at bits %lld..%lld, past its %lld bits", cur_file + 17, c->line,
		     owner, need(c, "name"), lo, hi, limit);
	for (i = 0; i < noutside; i++)
		if (!strcmp(outside[i], b.p))
			return;
	if (noutside == sizeof outside / sizeof outside[0])
		die("too many fields outside their element");
	outside_tag[noutside] = cur_tag;
	outside[noutside++] = b.p;
}

static int fixed_type(const char *t)
{
	/* uM.N or sM.N: a fixed-point number (gen_pack_header.py's ufixed and sfixed) */
	if ((t[0] != 'u' && t[0] != 's') || !isdigit((unsigned char)t[1]))
		return 0;
	t++;
	while (isdigit((unsigned char)*t))
		t++;
	if (*t++ != '.' || !isdigit((unsigned char)*t))
		return 0;
	while (isdigit((unsigned char)*t))
		t++;
	return *t == 0;
}

static void check_type(const X *f, const char *t)
{
	static const char *const builtin[] = {"address", "offset", "int", "uint", "bool", "float", "mbo", "mbz", NULL};
	size_t k;
	for (k = 0; builtin[k]; k++)
		if (!strcmp(t, builtin[k]))
			return;
	if (fixed_type(t) || items_find(cur_items, "enum", t) || items_find(cur_items, "struct", t))
		return;
	die("%s line %d: the field %s has the type %s, no builtin, enum or struct of gen %d", cur_file, f->line,
	    need(f, "name"), t, cur_gen);
}

/* the fields and groups of X, each bit position relative to X's start; LIMIT bits (0: not checked) */
static void write_body(Buf *b, const X *x, long long limit, const char *owner, int indent)
{
	size_t i, k;
	for (i = 0; i < x->nkid; i++) {
		const X *c = x->kid[i];
		long long lo, hi;
		if (!c->tag)
			continue;
		if (!strcmp(c->tag, "group")) {
			long long start, count, size;
			if (attr(c, "start"))
				start = number(c, "start", attr(c, "start"));
			else
				start = 32 * number(c, "dword", need(c, "dword")) +
					(attr(c, "offset_bits") ? number(c, "offset_bits", attr(c, "offset_bits")) : 0);
			count = number(c, "count", need(c, "count"));
			size = number(c, "size", need(c, "size"));
			if (start < 0 || count < 0 || size <= 0)
				die("%s line %d: a group of %s at bit %lld, %lld of %lld bits", cur_file, c->line, owner, start,
				    count, size);
			bput(b, "\n%*s(:group %lld %lld %lld", indent, "", start, count, size);
			if (limit && count && start + count * size > limit) {
				bput(b, " :outside t");
				note_outside(c, owner, start, start + count * size - 1, limit);
			}
			write_body(b, c, size, owner, indent + 2);
			bput(b, ")");
			continue;
		}
		if (attr(c, "start")) {
			lo = number(c, "start", attr(c, "start"));
			hi = number(c, "end", need(c, "end"));
		} else {
			const char *bits = need(c, "bits");
			char *end;
			long long dw = number(c, "dword", need(c, "dword"));
			hi = strtoll(bits, &end, 10);
			if (*end != ':')
				die("%s line %d: bits=\"%s\" is not HIGH:LOW", cur_file, c->line, bits);
			lo = strtoll(end + 1, &end, 10);
			if (*end)
				die("%s line %d: bits=\"%s\" is not HIGH:LOW", cur_file, c->line, bits);
			lo += 32 * dw;
			hi += 32 * dw;
		}
		if (lo < 0 || hi < lo)
			die("%s line %d: the field %s of %s at bits %lld..%lld", cur_file, c->line, need(c, "name"), owner,
			    lo, hi);
		bput(b, "\n%*s(", indent, "");
		bstr(b, need(c, "name"));
		bput(b, " %lld %lld ", lo, hi);
		check_type(c, need(c, "type"));
		bstr(b, need(c, "type"));
		if (attr(c, "default"))
			bput(b, " :default %lld", number(c, "default", attr(c, "default")));
		if (attr(c, "prefix")) {
			bput(b, " :prefix ");
			bstr(b, attr(c, "prefix"));
		}
		if (boolean(c, "nonzero"))
			bput(b, " :nonzero t");
		if (limit && hi >= limit) {
			/* kept, marked and listed: gen_pack_header.py packs only the element's length, so Mesa never
			   writes such a field */
			bput(b, " :outside t");
			note_outside(c, owner, lo, hi, limit);
		}
		{
			int any = 0;
			for (k = 0; k < c->nkid; k++) {
				const X *v = c->kid[k];
				if (!v->tag)
					continue;
				bput(b, any ? " (" : " :values ((");
				bstr(b, need(v, "name"));
				bput(b, " %lld%s)", number(v, "value", need(v, "value")), dont_use(v) ? " :dont-use t" : "");
				any = 1;
			}
			if (any)
				bput(b, ")");
		}
		bput(b, ")");
	}
}

/* ITEM as a form, without its generations (put at the mark \001) */
static char *write_item(const Item *it)
{
	Buf b = {0};
	const X *x = it->x;
	size_t k;
	cur_file = it->file;
	cur_tag = it->tag;
	if (!strcmp(it->tag, "enum")) {
		bput(&b, "(defi915-enum ");
		bstr(&b, it->name);
		bput(&b, " :gens \001");
		if (attr(x, "prefix")) {
			bput(&b, " :prefix ");
			bstr(&b, attr(x, "prefix"));
		}
		for (k = 0; k < x->nkid; k++) {
			const X *v = x->kid[k];
			if (!v->tag)
				continue;
			bput(&b, "\n  (");
			bstr(&b, need(v, "name"));
			bput(&b, " %lld%s)", number(v, "value", need(v, "value")), dont_use(v) ? " :dont-use t" : "");
		}
		bput(&b, ")\n");
	} else if (!strcmp(it->tag, "struct")) {
		long long len = attr(x, "length") ? number(x, "length", attr(x, "length")) : 0;
		bput(&b, "(defi915-struct ");
		bstr(&b, it->name);
		if (len)
			bput(&b, " :length %lld", len);
		bput(&b, " :gens \001");
		write_body(&b, x, 32 * len, it->name, 2);
		bput(&b, ")\n");
	} else if (!strcmp(it->tag, "instruction")) {
		long long len = attr(x, "length") ? number(x, "length", attr(x, "length")) : 0;
		bput(&b, "(defi915-cmd ");
		bstr(&b, it->name);
		if (len)
			bput(&b, " :length %lld", len);
		if (attr(x, "bias"))
			bput(&b, " :bias %lld", number(x, "bias", attr(x, "bias")));
		if (attr(x, "engine")) {
			bput(&b, " :engine ");
			bstr(&b, attr(x, "engine"));
		}
		bput(&b, " :gens \001");
		write_body(&b, x, 32 * len, it->name, 2);
		bput(&b, ")\n");
	} else {
		long long len = number(x, "length", need(x, "length"));
		bput(&b, "(defi915-reg ");
		bstr(&b, it->name);
		bput(&b, " #x%llX :length %lld :gens \001", number(x, "num", need(x, "num")), len);
		write_body(&b, x, 32 * len, it->name, 2);
		bput(&b, ")\n");
	}
	return b.p;
}

/* ---- genxml: the generations ------------------------------------------------------------------------------ */

static const struct {
	const char *file;
	int verx10;
} gens[] = {{"gen90.xml", 90}, {"gen110.xml", 110}, {"gen120.xml", 120}, {"gen125.xml", 125}};
#define NGENS (sizeof gens / sizeof gens[0])

static char *gen_names[NGENS];

/* one distinct form: its tag, name, text and the generations it is in */
typedef struct {
	const char *tag, *name;
	char *text;
	int in[NGENS];
	int first;
} Form;

static Form *forms;
static size_t nforms;

static int form_cmp(const void *a, const void *b)
{
	const Form *x = a, *y = b;
	int c = strcmp(x->name, y->name);
	return c ? c : x->first - y->first;
}

static void read_genxml(void)
{
	size_t g, i, f;
	for (g = 0; g < NGENS; g++) {
		Items items = {0};
		load_genxml(gens[g].file, &items, &gen_names[g]);
		cur_items = &items;
		cur_gen = gens[g].verx10;
		for (i = 0; i < items.n; i++) {
			char *text = write_item(&items.v[i]);
			for (f = 0; f < nforms; f++)
				if (!strcmp(forms[f].tag, items.v[i].tag) && !strcmp(forms[f].name, items.v[i].name) &&
				    !strcmp(forms[f].text, text))
					break;
			if (f == nforms) {
				forms = xrealloc(forms, (nforms + 1) * sizeof *forms);
				memset(&forms[nforms], 0, sizeof forms[nforms]);
				forms[nforms].tag = items.v[i].tag;
				forms[nforms].name = items.v[i].name;
				forms[nforms].text = text;
				forms[nforms].first = (int)g;
				nforms++;
			} else {
				free(text);
			}
			forms[f].in[g] = 1;
		}
	}
	qsort(forms, nforms, sizeof *forms, form_cmp);
}

/* ---- output ------------------------------------------------------------------------------------------------ */

static FILE *out;

static void open_out(const char *name, const char *line1)
{
	char *path = cat3(outdir, "/", name);
	out = fopen(path, "wb");
	if (!out)
		die("cannot write %s", path);
	fprintf(out, ";;;; %s - %s (generated by tools/i915gen, do not edit).\n", name, line1);
	fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
}

static void close_out(void)
{
	if (fclose(out))
		die("cannot write the output");
}

static void genxml_header(const char *what)
{
	size_t i, g;
	fprintf(out, ";;;; From Mesa %s's genxml ([MESAINTEL], MIT): %s of\n;;;;", version, what);
	for (g = 0; g < NGENS; g++)
		fprintf(out, " %s (%s, gen %d)%s", gens[g].file, gen_names[g], gens[g].verx10, g + 1 < NGENS ? "," : "");
	fprintf(out, ",\n;;;; each with what it imports. The files read, under src/intel/genxml/:\n");
	for (i = 0; i < nread_files; i++)
		if (!strncmp(read_files[i], "src/intel/genxml/", 17))
			fprintf(out, ";;;;   %s\n", read_files[i] + 17);
	fprintf(out, ";;;; The release tarball's SHA-512 is %s.\n", sha512);
	fprintf(out, ";;;; :gens are the generations (Mesa's verx10) where the form reads as written.\n\n");
	fprintf(out, "(in-package :isa.i915)\n");
}

static void write_forms(const char *tag)
{
	size_t f, g, n = 0;
	for (f = 0; f < nforms; f++) {
		const char *p;
		if (strcmp(forms[f].tag, tag))
			continue;
		fprintf(out, "\n");
		for (p = forms[f].text; *p; p++) {
			if (*p == '\001') {
				int any = 0;
				fprintf(out, "(");
				for (g = 0; g < NGENS; g++)
					if (forms[f].in[g]) {
						fprintf(out, "%s%d", any ? " " : "", gens[g].verx10);
						any = 1;
					}
				fprintf(out, ")");
			} else {
				fputc(*p, out);
			}
		}
		n++;
	}
	fprintf(out, "\n;;; %zu forms of <%s>", n, tag);
	for (g = 0; g < NGENS; g++) {
		size_t c = 0;
		for (f = 0; f < nforms; f++)
			c += !strcmp(forms[f].tag, tag) && forms[f].in[g];
		fprintf(out, "%s gen %d: %zu", g ? "," : ";", gens[g].verx10, c);
	}
	fprintf(out, "\n");
	for (f = n = 0; f < noutside; f++)
		if (!strcmp(outside_tag[f], tag))
			fprintf(out, "%s%s\n", n++ ? ";;;   " : ";;; fields and groups past their element's length, kept and marked :outside\n"
						       ";;; (gen_pack_header.py packs the length only: a driver writes them itself):\n;;;   ",
				outside[f]);
}

static void write_genxml(void)
{
	open_out("structs.lisp", "the Intel GPUs' enumerations and structs, from Mesa's genxml");
	genxml_header("every <enum> and <struct>");
	write_forms("enum");
	write_forms("struct");
	close_out();
	open_out("cmds.lisp", "the Intel GPUs' command streamer commands, from Mesa's genxml");
	genxml_header("every <instruction>");
	write_forms("instruction");
	close_out();
	open_out("mmio.lisp", "the Intel GPUs' MMIO registers, from Mesa's genxml");
	genxml_header("every <register>");
	write_forms("register");
	close_out();
}

/* ---- JSON (the EU encodings) --------------------------------------------------------------------------------- */

typedef struct J J;
struct J {
	enum { J_NULL, J_NUM, J_STR, J_ARR, J_OBJ } kind;
	long long num;
	char *str;
	char **key; /* an object's keys, in order */
	J **val;    /* an array's or an object's values */
	size_t n;
	int line;
};

static const char *jp, *jfile;
static int jline;

static void jdie(const char *why)
{
	die("%s line %d: %s", jfile, jline, why);
}

static void jspace(void)
{
	while (*jp && isspace((unsigned char)*jp)) {
		if (*jp == '\n')
			jline++;
		jp++;
	}
}

static char *jstring(void)
{
	Buf b = {0};
	if (*jp != '"')
		jdie("a string expected");
	jp++;
	bput(&b, "");
	while (*jp != '"') {
		if (!*jp || *jp == '\n')
			jdie("an unterminated string");
		if (*jp == '\\')
			jdie("an escape in a string, which i915gen does not read");
		bput(&b, "%c", *jp++);
	}
	jp++;
	return b.p;
}

static J *jvalue(void)
{
	J *j = xmalloc(sizeof *j);
	memset(j, 0, sizeof *j);
	jspace();
	j->line = jline;
	if (*jp == '{' || *jp == '[') {
		int obj = *jp == '{';
		char close = obj ? '}' : ']';
		j->kind = obj ? J_OBJ : J_ARR;
		jp++;
		jspace();
		if (*jp == close) {
			jp++;
			return j;
		}
		for (;;) {
			j->val = xrealloc(j->val, (j->n + 1) * sizeof *j->val);
			if (obj) {
				size_t k;
				j->key = xrealloc(j->key, (j->n + 1) * sizeof *j->key);
				jspace();
				j->key[j->n] = jstring();
				for (k = 0; k < j->n; k++)
					if (!strcmp(j->key[k], j->key[j->n]))
						jdie("a key given twice");
				jspace();
				if (*jp++ != ':')
					jdie("':' expected");
			}
			j->val[j->n++] = jvalue();
			jspace();
			if (*jp == ',') {
				jp++;
				continue;
			}
			if (*jp++ != close)
				jdie("',' or the closing bracket expected");
			return j;
		}
	}
	if (*jp == '"') {
		j->kind = J_STR;
		j->str = jstring();
		return j;
	}
	if (!strncmp(jp, "null", 4)) {
		j->kind = J_NULL;
		jp += 4;
		return j;
	}
	if (*jp == '-' || isdigit((unsigned char)*jp)) {
		char *end;
		j->kind = J_NUM;
		j->num = strtoll(jp, &end, 10);
		if (*end == '.' || *end == 'e' || *end == 'E')
			jdie("a number that is not an integer");
		jp = end;
		return j;
	}
	jdie("a value expected");
	return NULL;
}

static J *read_json(const char *rel)
{
	size_t n;
	char *path = cat3(mesa_dir, "/", rel);
	J *j;
	jp = read_file(path, &n);
	jfile = rel;
	jline = 1;
	read_files[nread_files++] = xstrdup(rel);
	j = jvalue();
	jspace();
	if (*jp)
		jdie("text after the document");
	if (j->kind != J_OBJ)
		jdie("the document is not an object");
	return j;
}

/* ---- the EU encodings ------------------------------------------------------------------------------------------ */

#define NKINDS 3
static const char *const kinds[NKINDS] = {"fields", "sub-fields", "compact-fields"};

/* a field: its name and its ranges (hi lo hi lo ..., the first the most significant bits), or NULL when null */
typedef struct {
	char *name;
	long long *r;
	size_t nr; /* pairs */
	int null;
} EField;

typedef struct {
	char *name, *import, *file;
	J *raw;
	EField *f[NKINDS];
	size_t nf[NKINDS];
	int done, busy;
} Enc;

static Enc encs[16];
static size_t nencs;

static Enc *enc_find(const char *name)
{
	size_t i;
	for (i = 0; i < nencs; i++)
		if (!strcmp(encs[i].name, name))
			return &encs[i];
	return NULL;
}

/* gen_inst_info.py's __init_with_inheritance and __process_ranges: the imported encoding's fields that this one
   does not name are added after its own; '#' keys are comments; a null drops the field; adjacent ranges that
   continue each other are one */
static void enc_resolve(Enc *e)
{
	size_t k, i, m;
	Enc *base = NULL;
	if (e->done)
		return;
	if (e->busy)
		die("%s: the encoding %s imports itself", e->file, e->name);
	e->busy = 1;
	if (e->import) {
		base = enc_find(e->import);
		if (!base)
			die("%s: the encoding %s imports %s, which no file has", e->file, e->name, e->import);
		enc_resolve(base);
	}
	for (k = 0; k < NKINDS; k++) {
		J *d = NULL;
		EField *v = NULL;
		size_t n = 0;
		for (i = 0; i < e->raw->n; i++)
			if (!strcmp(e->raw->key[i], kinds[k]))
				d = e->raw->val[i];
		if (d && d->kind != J_OBJ)
			die("%s line %d: %s of %s is not an object", e->file, d->line, kinds[k], e->name);
		for (i = 0; d && i < d->n; i++) {
			J *r = d->val[i];
			EField f = {0};
			if (d->key[i][0] == '#')
				continue;
			f.name = d->key[i];
			if (r->kind == J_NULL) {
				f.null = 1;
			} else {
				size_t p;
				if (r->kind != J_ARR || r->n == 0 || r->n % 2)
					die("%s line %d: %s.%s is no list of bit pairs", e->file, r->line, e->name, f.name);
				f.r = xmalloc(r->n * sizeof *f.r);
				for (p = 0; p < r->n; p++) {
					if (r->val[p]->kind != J_NUM)
						die("%s line %d: %s.%s holds a value that is not a number", e->file, r->line, e->name,
						    f.name);
					f.r[p] = r->val[p]->num;
				}
				for (p = 0; p < r->n; p += 2)
					if (f.r[p] < f.r[p + 1] || f.r[p + 1] < 0 || f.r[p] > 127)
						die("%s line %d: %s.%s: %lld..%lld is no range of 128 bits", e->file, r->line,
						    e->name, f.name, f.r[p + 1], f.r[p]);
				f.nr = r->n / 2;
			}
			v = xrealloc(v, (n + 1) * sizeof *v);
			v[n++] = f;
		}
		for (i = 0; base && i < base->nf[k]; i++) {
			for (m = 0; m < n; m++)
				if (!strcmp(v[m].name, base->f[k][i].name))
					break;
			if (m == n) {
				v = xrealloc(v, (n + 1) * sizeof *v);
				v[n++] = base->f[k][i];
			}
		}
		/* drop the nulls, collapse the ranges */
		for (i = m = 0; i < n; i++) {
			size_t p, q;
			if (v[i].null)
				continue;
			for (p = 1, q = 0; p < v[i].nr; p++) {
				if (v[i].r[2 * q + 1] - 1 == v[i].r[2 * p]) {
					v[i].r[2 * q + 1] = v[i].r[2 * p + 1];
				} else {
					q++;
					v[i].r[2 * q] = v[i].r[2 * p];
					v[i].r[2 * q + 1] = v[i].r[2 * p + 1];
				}
			}
			if (v[i].nr)
				v[i].nr = q + 1;
			v[m++] = v[i];
		}
		e->f[k] = v;
		e->nf[k] = m;
	}
	e->busy = 0;
	e->done = 1;
}

static void read_encodings(const char *rel)
{
	J *doc = read_json(rel);
	size_t i, k;
	for (i = 0; i < doc->n; i++) {
		J *e = doc->val[i];
		Enc *x;
		if (e->kind != J_OBJ)
			die("%s line %d: the encoding %s is not an object", rel, e->line, doc->key[i]);
		if (enc_find(doc->key[i]))
			die("%s line %d: a second encoding %s", rel, e->line, doc->key[i]);
		if (nencs == sizeof encs / sizeof encs[0])
			die("too many encodings");
		x = &encs[nencs++];
		memset(x, 0, sizeof *x);
		x->name = doc->key[i];
		x->file = xstrdup(rel);
		x->raw = e;
		for (k = 0; k < e->n; k++) {
			if (!strcmp(e->key[k], "import")) {
				if (e->val[k]->kind != J_STR)
					die("%s line %d: %s's import is not a string", rel, e->val[k]->line, x->name);
				x->import = e->val[k]->str;
			} else if (strcmp(e->key[k], "fields") && strcmp(e->key[k], "sub-fields") &&
				   strcmp(e->key[k], "compact-fields")) {
				die("%s line %d: the encoding %s has %s, which i915gen does not read", rel, e->val[k]->line,
				    x->name, e->key[k]);
			}
		}
	}
}

/* ---- the EU opcodes (gen_opcodes.py) ------------------------------------------------------------------------------ */

#define NOPENC 8
typedef struct {
	char *name, *format;
	int srcs;
	unsigned props;
	char *hwkey[NOPENC];
	long long hw[NOPENC]; /* -1: none */
	size_t nhw;
} Op;

static Op *ops;
static size_t nops;

/* gen_opcodes.py's Props, in its order */
static const char *const prop_names[] = {"HAS_JIP", "HAS_UIP", "BRANCH_CTRL", "NO_DST"};
#define P_HAS_JIP 1u
#define P_HAS_UIP 2u
#define P_BRANCH_CTRL 4u
#define P_NO_DST 8u

/* normalize_hw_opcode's keys, each defaulting to the one before it */
static const char *const hw_keys[] = {"pre_xe", "xe", "xe2", "xe3p", "xe3p_64bit"};
#define NHWKEYS 5

static const char *pp, *pfile;
static int pline;

static void pdie(const char *why)
{
	die("%s line %d: %s", pfile, pline, why);
}

static void pspace(void)
{
	while (*pp == ' ' || *pp == '\n' || *pp == '\t') {
		if (*pp == '\n')
			pline++;
		pp++;
	}
}

static int pword(const char *w)
{
	size_t n = strlen(w);
	pspace();
	if (strncmp(pp, w, n) || isalnum((unsigned char)pp[n]) || pp[n] == '_')
		return 0;
	pp += n;
	return 1;
}

static void pexpect(char c)
{
	pspace();
	if (*pp != c) {
		char why[64];
		snprintf(why, sizeof why, "'%c' expected", c);
		pdie(why);
	}
	pp++;
}

static char *pstr(void)
{
	Buf b = {0};
	char q;
	pspace();
	if (*pp != '\'' && *pp != '"')
		pdie("a string expected");
	q = *pp++;
	bput(&b, "");
	while (*pp != q) {
		if (!*pp || *pp == '\n' || *pp == '\\')
			pdie("a string i915gen does not read");
		bput(&b, "%c", *pp++);
	}
	pp++;
	return b.p;
}

static long long pint(void)
{
	char *end;
	long long n;
	pspace();
	if (!isdigit((unsigned char)*pp))
		pdie("a number expected");
	n = strtoll(pp, &end, 10);
	pp = end;
	return n;
}

/* Props.A | Props.B ... */
static unsigned pprops(void)
{
	unsigned v = 0;
	for (;;) {
		size_t k;
		if (!pword("Props"))
			pdie("Props.<name> expected");
		pexpect('.');
		for (k = 0; k < sizeof prop_names / sizeof prop_names[0]; k++)
			if (pword(prop_names[k]))
				break;
		if (k == sizeof prop_names / sizeof prop_names[0]) {
			if (pword("NONE"))
				k = 99;
			else
				pdie("a Props value i915gen does not know");
		}
		if (k != 99)
			v |= 1u << k;
		pspace();
		if (*pp != '|')
			return v;
		pp++;
	}
}

/* an opcode number or a dict of them: into HW (by hw_keys), -1 for None, normalized */
static void phw(long long *hw)
{
	int given[NHWKEYS] = {0};
	long long v[NHWKEYS];
	size_t k;
	pspace();
	if (*pp != '{') {
		long long n = pint();
		for (k = 0; k < NHWKEYS; k++)
			hw[k] = n;
		return;
	}
	pp++;
	for (;;) {
		char *key;
		pspace();
		if (*pp == '}') {
			pp++;
			break;
		}
		key = pstr();
		for (k = 0; k < NHWKEYS; k++)
			if (!strcmp(key, hw_keys[k]))
				break;
		if (k == NHWKEYS)
			pdie("an opcode key i915gen does not know");
		pexpect(':');
		if (pword("None"))
			v[k] = -1;
		else
			v[k] = pint();
		given[k] = 1;
		pspace();
		if (*pp == ',')
			pp++;
	}
	for (k = 0; k < NHWKEYS; k++)
		hw[k] = given[k] ? v[k] : k ? hw[k - 1] : -1;
}

/* the exact helper definitions the calls below are read with; another text stops the generator */
static const char *const helpers[] = {
	"def basic1(name: str, hw_opcode: HwOpcodeInput,\n           props: Props = Props.NONE) -> None:\n"
	"    op(name, 'GEN_FORMAT_BASIC_ONE_SRC', hw_opcode, props, num_srcs=1)\n",
	"def basic2(name: str, hw_opcode: HwOpcodeInput,\n           props: Props = Props.NONE) -> None:\n"
	"    op(name, 'GEN_FORMAT_BASIC_TWO_SRC', hw_opcode, props, num_srcs=2)\n",
	"def basic3(name: str, hw_opcode: HwOpcodeInput,\n           props: Props = Props.NONE) -> None:\n"
	"    op(name, 'GEN_FORMAT_BASIC_THREE_SRC', hw_opcode, props, num_srcs=3)\n",
	"def branch1(name: str, hw_opcode: HwOpcodeInput,\n            props: Props = Props.NONE) -> None:\n"
	"    branch_props = Props.NO_DST\n    if name != 'join':\n        branch_props |= Props.BRANCH_CTRL\n"
	"    op(name, 'GEN_FORMAT_BRANCH_ONE_SRC', hw_opcode, branch_props | props,\n       num_srcs=1)\n",
	"def branch2(name: str, hw_opcode: HwOpcodeInput,\n            props: Props = Props.NONE) -> None:\n"
	"    op(name, 'GEN_FORMAT_BRANCH_TWO_SRC', hw_opcode,\n       Props.BRANCH_CTRL | Props.NO_DST | props, num_srcs=2)\n",
	"    pre_xe = hw_opcode.get(\"pre_xe\")\n    xe = hw_opcode.get(\"xe\", pre_xe)\n"
	"    xe2 = hw_opcode.get(\"xe2\", xe)\n    xe3p = hw_opcode.get(\"xe3p\", xe2)\n"
	"    xe3p_64bit = hw_opcode.get(\"xe3p_64bit\", xe3p)\n",
	NULL};

static void read_opcodes(const char *rel)
{
	size_t n, k;
	char *text = read_file(cat3(mesa_dir, "/", rel), &n);
	const char *line;
	int lineno = 1;
	read_files[nread_files++] = xstrdup(rel);
	pfile = rel;
	for (k = 0; helpers[k]; k++)
		if (!strstr(text, helpers[k]))
			die("%s: a helper is not as i915gen reads it:\n%s", rel, helpers[k]);
	for (line = text; *line; lineno++) {
		const char *eol = strchr(line, '\n');
		static const struct {
			const char *call, *format;
			int srcs;
		} calls[] = {{"basic1(", "BASIC_ONE_SRC", 1},  {"basic2(", "BASIC_TWO_SRC", 2},
			     {"basic3(", "BASIC_THREE_SRC", 3}, {"branch1(", "BRANCH_ONE_SRC", 1},
			     {"branch2(", "BRANCH_TWO_SRC", 2}, {"op(", NULL, 0}};
		size_t c;
		for (c = 0; c < sizeof calls / sizeof calls[0]; c++)
			if (!strncmp(line, calls[c].call, strlen(calls[c].call)))
				break;
		if (c < sizeof calls / sizeof calls[0]) {
			Op o;
			long long hw[NHWKEYS];
			memset(&o, 0, sizeof o);
			pp = line + strlen(calls[c].call);
			pline = lineno;
			o.name = pstr();
			if (calls[c].format) {
				o.format = (char *)calls[c].format;
				o.srcs = calls[c].srcs;
				pexpect(',');
				phw(hw);
				pspace();
				if (*pp == ',') {
					pp++;
					o.props = pprops();
				}
				if (!strcmp(calls[c].call, "branch1(")) {
					o.props |= P_NO_DST;
					if (strcmp(o.name, "join"))
						o.props |= P_BRANCH_CTRL;
				} else if (!strcmp(calls[c].call, "branch2(")) {
					o.props |= P_BRANCH_CTRL | P_NO_DST;
				}
			} else {
				char *fmt;
				pexpect(',');
				fmt = pstr();
				if (strncmp(fmt, "GEN_FORMAT_", 11))
					pdie("a format that is not GEN_FORMAT_*");
				o.format = fmt + 11;
				pexpect(',');
				phw(hw);
				pexpect(',');
				pspace();
				if (strncmp(pp, "num_srcs", 8)) {
					o.props = pprops();
					pexpect(',');
				}
				if (!pword("num_srcs"))
					pdie("num_srcs= expected");
				pexpect('=');
				o.srcs = (int)pint();
			}
			pexpect(')');
			for (k = 0; k < NHWKEYS; k++)
				o.hw[k] = hw[k];
			o.nhw = NHWKEYS;
			for (k = 0; k < nops; k++)
				if (!strcmp(ops[k].name, o.name))
					pdie("an opcode named twice");
			ops = xrealloc(ops, (nops + 1) * sizeof *ops);
			ops[nops++] = o;
			while (*pp == ' ')
				pp++;
			if (*pp != '\n' && *pp)
				pdie("text after the call");
			lineno = pline;
			line = pp + (*pp == '\n');
			continue;
		}
		if (!eol)
			break;
		line = eol + 1;
	}
	if (!nops)
		die("%s: no opcodes", rel);
}

static void write_eu(void)
{
	static const char *const encfiles[] = {"src/intel/compiler/gen/pre_xe.json", "src/intel/compiler/gen/xe.json",
					       NULL};
	const char *opfile = "src/intel/compiler/gen/gen_opcodes.py";
	size_t i, k, f, p, o, first = nread_files;
	for (i = 0; encfiles[i]; i++)
		read_encodings(encfiles[i]);
	for (i = 0; i < nencs; i++)
		enc_resolve(&encs[i]);
	read_opcodes(opfile);
	/* every encoding has its key in the opcodes' table (gen_inst_info.py: the encoding's name in lower case) */
	for (i = 0; i < nencs; i++) {
		char low[64];
		for (k = 0; encs[i].name[k] && k + 1 < sizeof low; k++)
			low[k] = (char)tolower((unsigned char)encs[i].name[k]);
		low[k] = 0;
		for (k = 0; k < NHWKEYS; k++)
			if (!strcmp(low, hw_keys[k]))
				break;
		if (k == NHWKEYS)
			die("the encoding %s has no column in %s", encs[i].name, opfile);
	}
	open_out("eu.lisp", "the Intel GPUs' EU instruction encodings and opcodes, from Mesa's compiler");
	fprintf(out, ";;;; From Mesa %s's EU instruction library ([MESAINTEL], MIT), src/intel/compiler/gen/:\n", version);
	for (i = first; i < nread_files; i++)
		fprintf(out, ";;;;   %s\n", read_files[i] + strlen("src/intel/compiler/gen/"));
	fprintf(out, ";;;; The release tarball's SHA-512 is %s.\n", sha512);
	fprintf(out, ";;;; An encoding's fields are flattened as gen_inst_info.py reads them (an import's fields that\n"
		     ";;;; the encoding does not name, nulls dropped, adjacent ranges joined); a field's ranges are\n"
		     ";;;; (high low) bit pairs, the first the value's most significant bits (gen_compact.cpp's\n"
		     ";;;; uc_get). An opcode's :hw is its number in each encoding (normalize_hw_opcode: a missing\n"
		     ";;;; key takes the one before it), none where the encoding has no such instruction.\n\n");
	fprintf(out, "(in-package :isa.i915)\n");
	for (i = 0; i < nencs; i++) {
		fprintf(out, "\n(defi915-encoding \"%s\"", encs[i].name);
		for (k = 0; k < NKINDS; k++) {
			fprintf(out, "\n  :%s (", kinds[k]);
			for (f = 0; f < encs[i].nf[k]; f++) {
				const EField *e = &encs[i].f[k][f];
				fprintf(out, "%s(\"%s\"", f ? "\n    " : "", e->name);
				for (p = 0; p < e->nr; p++)
					fprintf(out, " (%lld %lld)", e->r[2 * p], e->r[2 * p + 1]);
				fprintf(out, ")");
			}
			fprintf(out, ")");
		}
		fprintf(out, ")\n");
	}
	fprintf(out, "\n;;; the opcodes, in gen_opcodes.py's order\n\n");
	for (o = 0; o < nops; o++) {
		int any = 0;
		fprintf(out, "(defi915-op \"%s\" :format \"%s\" :srcs %d :props (", ops[o].name, ops[o].format, ops[o].srcs);
		for (k = 0; k < sizeof prop_names / sizeof prop_names[0]; k++)
			if (ops[o].props & (1u << k)) {
				const char *s;
				fprintf(out, "%s:", any ? " " : "");
				for (s = prop_names[k]; *s; s++)
					fputc(*s == '_' ? '-' : tolower((unsigned char)*s), out);
				any = 1;
			}
		fprintf(out, ") :hw (");
		any = 0;
		for (i = 0; i < nencs; i++) {
			char low[64];
			for (k = 0; encs[i].name[k] && k + 1 < sizeof low; k++)
				low[k] = (char)tolower((unsigned char)encs[i].name[k]);
			low[k] = 0;
			for (k = 0; k < NHWKEYS; k++)
				if (!strcmp(low, hw_keys[k]) && ops[o].hw[k] >= 0) {
					fprintf(out, "%s(\"%s\" %lld)", any ? " " : "", encs[i].name, ops[o].hw[k]);
					any = 1;
				}
		}
		fprintf(out, "))\n");
	}
	fprintf(out, "\n;;; %zu encodings, %zu opcodes\n", nencs, nops);
	close_out();
}

int main(int argc, char **argv)
{
	int a;
	for (a = 1; a < argc; a++) {
		if (!strcmp(argv[a], "--mesa") && a + 1 < argc)
			mesa_dir = argv[++a];
		else if (!strcmp(argv[a], "--version") && a + 1 < argc)
			version = argv[++a];
		else if (!strcmp(argv[a], "--sha512") && a + 1 < argc)
			sha512 = argv[++a];
		else if (!strcmp(argv[a], "-o") && a + 1 < argc)
			outdir = argv[++a];
		else
			die("unknown argument %s (usage: i915gen --mesa DIR --version VERSION --sha512 HEX -o OUTDIR)",
			    argv[a]);
	}
	if (!mesa_dir || !version || !sha512 || !outdir)
		die("usage: i915gen --mesa DIR --version VERSION --sha512 HEX -o OUTDIR");
	read_genxml();
	write_genxml();
	write_eu();
	return 0;
}

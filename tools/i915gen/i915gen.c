/* SPDX-License-Identifier: GPL-3.0-or-later */
/* i915gen: the Intel GPU description's tables (src/isa/i915/gen) from Mesa's genxml and its EU encodings.

     i915gen --mesa DIR --version VERSION --sha512 HEX -o OUTDIR

   DIR is a Mesa source tree, the release tarball cpmfile.json pins (entry "mesa"; VERSION and its SHA-512 are
   named in the output's headers). Reads

     src/intel/genxml/gen40.xml to xe3p.xml, every generation meson.build lists, each with what it imports, and
       from gen 12.5 on its ray-tracing file (gen125_rt.xml ...): the command streamer's commands
       (<instruction>), the structs they and the GPU's memory hold (<struct>), the enumerations (<enum>) and
       the MMIO registers (<register>) of each generation
     src/intel/compiler/gen/pre_xe.json, xe.json: the EU instruction encodings (Pre_Xe, Xe, Xe2, Xe3P,
       Xe3P_64bit): each field's bit ranges, the sub-fields relative to a field, the compact (64-bit) fields
     src/intel/compiler/gen/gen_opcodes.py: the EU opcodes, each with its format, its sources and its
       opcode number in each encoding
     src/intel/compiler/elk/elk_inst.h, elk_eu.c, src/intel/compiler/intel_gfx_ver_enum.h: the EU of gens 4
       to 8 (encodings Gen4, Gen45, Gen5, Gen6, Gen7, Gen75, Gen8): elk's field macros evaluated for each
       generation, its opcode table

   and writes

     OUTDIR/structs.lisp  every enumeration and struct (DEFI915-ENUM, DEFI915-STRUCT)
     OUTDIR/cmds.lisp     every command (DEFI915-CMD)
     OUTDIR/mmio.lisp     every register (DEFI915-REG)
     OUTDIR/eu.lisp       the encodings and the opcodes (DEFI915-ENCODING, DEFI915-OP)

   each form with the generations it is in (:gens, Mesa's verx10: 40 45 50 60 70 75 80 90 110 120 125 200 300
   350). A generation's set is its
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
	    attr(f, "name") ? attr(f, "name") : "(no name)", t, cur_gen);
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
			die("%s line %d: the field %s of %s at bits %lld..%lld", cur_file, c->line, attr(c, "name") ? attr(c, "name") : "(no name)", owner,
			    lo, hi);
		bput(b, "\n%*s(", indent, "");
		/* a field of no name is a must-be-one or must-be-zero bit (gen70.xml's BLEND_STATE_POINTERS ...):
		   nil, packed by its type */
		if (!attr(c, "name") && attr(c, "type") && (!strcmp(attr(c, "type"), "mbo") || !strcmp(attr(c, "type"), "mbz")))
			bput(b, "nil");
		else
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

/* every generation the release's genxml describes (meson.build's gen_xml_files), with its ray-tracing file
   (gen_xml_rt_files: structs only, their names apart from the generation's own) where it has one, and its
   verx10 (intel_gfx_ver_enum.h's gfx_ver_from_devinfo; a file's gen attribute times ten) */
static const struct {
	const char *file, *rt;
	int verx10;
} gens[] = {{"gen40.xml", NULL, 40},	{"gen45.xml", NULL, 45},
	    {"gen50.xml", NULL, 50},	{"gen60.xml", NULL, 60},
	    {"gen70.xml", NULL, 70},	{"gen75.xml", NULL, 75},
	    {"gen80.xml", NULL, 80},	{"gen90.xml", NULL, 90},
	    {"gen110.xml", NULL, 110},	{"gen120.xml", NULL, 120},
	    {"gen125.xml", "gen125_rt.xml", 125}, {"xe2.xml", "xe2_rt.xml", 200},
	    {"xe3.xml", "xe3_rt.xml", 300},	{"xe3p.xml", "xe3p_rt.xml", 350}};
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

/* a file's gen attribute ("4.5", "12.5", "20") is VERX10 / 10 */
static void check_gen_attr(const char *file, int verx10)
{
	char *rel = cat3("src/intel/genxml/", file, "");
	const X *doc = load_doc(rel);
	const char *v = need(doc, "gen"), *dot = strchr(v, '.');
	long x = strtol(v, NULL, 10) * 10 + (dot ? strtol(dot + 1, NULL, 10) : 0);
	if (x != verx10)
		die("%s: gen=\"%s\", not the verx10 %d i915gen gives it", rel, v, verx10);
	free(rel);
}

static void read_genxml(void)
{
	size_t g, i, f;
	for (g = 0; g < NGENS; g++) {
		Items items = {0};
		load_genxml(gens[g].file, &items, &gen_names[g]);
		check_gen_attr(gens[g].file, gens[g].verx10);
		if (gens[g].rt) {
			Items rt = {0};
			char *rt_name;
			load_genxml(gens[g].rt, &rt, &rt_name);
			check_gen_attr(gens[g].rt, gens[g].verx10);
			for (i = 0; i < rt.n; i++) {
				if (items_find(&items, rt.v[i].tag, rt.v[i].name))
					die("%s: <%s> %s is in %s too", gens[g].rt, rt.v[i].tag, rt.v[i].name, gens[g].file);
				items_add(&items, rt.v[i]);
			}
		}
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
	fprintf(out, ";;;; From Mesa %s's genxml ([MESAINTEL], MIT): %s of", version, what);
	for (g = 0; g < NGENS; g++)
		fprintf(out, "%s %s%s%s (%s, gen %d)%s", g % 3 ? "" : "\n;;;;", gens[g].file, gens[g].rt ? " + " : "",
			gens[g].rt ? gens[g].rt : "", gen_names[g], gens[g].verx10, g + 1 < NGENS ? "," : "");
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

/* ---- the EU before gen 9: Mesa's elk (src/intel/compiler/elk) -------------------------------------------------

   elk_inst.h describes the 128-bit and the compact (64-bit) instruction of gens 4 to 8 as macro calls, each at
   the start of a line: F(name, hi, lo), FC(name, hi, lo, condition), FJ (as FC), F8(name, hi, lo, hi8, lo8),
   FF(name, a range for each of 4, 4.5, 5, 6, 7 and 8), ELK_IA1_ADDR_IMM and ELK_IA16_ADDR_IMM(reg, hi4, lo4,
   nine8, hi8, lo8); -1 is a field the generation does not have, a false condition one it asserts against.
   REG_TYPE calls convert types (no bits of their own) and are skipped. The compact ones are those after the
   #define that writes elk_compact_inst. Gen 7.5 reads gen 7's ranges (BOUNDS: ver >= 7); it is an encoding
   of its own because its opcodes are not gen 7's. elk_eu.c's opcode_descs give the opcodes, each with the
   generations (intel_gfx_ver_enum.h's enum gfx_ver bits) where its number holds. */

#define NELK 7
static const struct {
	const char *enc, *bit;
	int verx10;
} elk_gens[NELK] = {{"Gen4", "GFX4", 40},  {"Gen45", "GFX45", 45}, {"Gen5", "GFX5", 50}, {"Gen6", "GFX6", 60},
		    {"Gen7", "GFX7", 70},  {"Gen75", "GFX75", 75}, {"Gen8", "GFX8", 80}};
static int elk_enc[NELK]; /* each one's index in encs */
static long long *elk_op_hw; /* nops x NELK, -1: none */

static unsigned long long elk_bit(int g);

static const char *ep, *efile;
static int eline, ever10;

static void edie(const char *why)
{
	die("%s near line %d: %s", efile, eline, why);
}

static void espace(void)
{
	while (*ep == ' ' || *ep == '\t' || *ep == '\n') {
		if (*ep == '\n')
			eline++;
		ep++;
	}
}

static int eword(const char *w)
{
	size_t n = strlen(w);
	espace();
	if (strncmp(ep, w, n) || isalnum((unsigned char)ep[n]) || ep[n] == '_')
		return 0;
	ep += n;
	return 1;
}

static int esym(const char *s)
{
	size_t n = strlen(s);
	espace();
	if (strncmp(ep, s, n))
		return 0;
	ep += n;
	return 1;
}

static long long eor(void);

/* a number, -x, (x), MD(x) (x + 96: a message descriptor bit), devinfo->ver, devinfo->verx10, true, false */
static long long eprim(void)
{
	long long v;
	espace();
	if (esym("-"))
		return -eprim();
	if (esym("(")) {
		v = eor();
		if (!esym(")"))
			edie("no )");
		return v;
	}
	if (eword("MD")) {
		if (!esym("("))
			edie("MD without (");
		v = eor();
		if (!esym(")"))
			edie("no ) after MD");
		return v + 96;
	}
	if (eword("true"))
		return 1;
	if (eword("false"))
		return 0;
	if (eword("devinfo")) {
		if (!esym("->"))
			edie("devinfo without ->");
		if (eword("verx10"))
			return ever10;
		if (eword("ver"))
			return ever10 / 10;
		edie("a devinfo member other than ver and verx10");
	}
	if (isdigit((unsigned char)*ep)) {
		char *end;
		v = strtoll(ep, &end, 0);
		ep = end;
		return v;
	}
	edie("an expression i915gen does not read");
	return 0;
}

static long long eadd(void)
{
	long long v = eprim();
	for (;;) {
		if (esym("+"))
			v += eprim();
		else if (*ep == '-' && ep[1] != '>' && esym("-"))
			v -= eprim();
		else
			return v;
	}
}

static long long ecmp(void)
{
	long long v = eadd();
	espace();
	if (esym(">="))
		return v >= eadd();
	if (esym("<="))
		return v <= eadd();
	if (esym("=="))
		return v == eadd();
	if (esym("!="))
		return v != eadd();
	if (esym(">"))
		return v > eadd();
	if (esym("<"))
		return v < eadd();
	return v;
}

static long long eand(void)
{
	long long v = ecmp();
	while (esym("&&")) {
		long long w = ecmp();
		v = v && w;
	}
	return v;
}

static long long eor(void)
{
	long long v = eand();
	while (esym("||")) {
		long long w = eand();
		v = v || w;
	}
	return v;
}

/* argument A (0-based) of the call whose arguments are ARGS (the text between its parentheses), evaluated for
   generation VERX10 */
static long long earg(char **args, size_t nargs, size_t a, int verx10, int line)
{
	const char *save = ep;
	long long v;
	if (a >= nargs)
		die("%s line %d: a call with %zu arguments", efile, line, nargs);
	ep = args[a];
	eline = line;
	ever10 = verx10;
	v = eor();
	espace();
	if (*ep)
		edie("text after an argument");
	ep = save;
	return v;
}

/* a field of encoding E, kind K: name NAME (upper-cased), NR ranges R (hi lo ...); none when a range is -1 */
static void elk_add(Enc *e, int k, const char *name, const long long *r, size_t nr, int line)
{
	EField f;
	size_t i, top = k == 2 ? 64 : 128;
	char *up = xstrdup(name);
	for (i = 0; up[i]; i++)
		up[i] = (char)toupper((unsigned char)up[i]);
	for (i = 0; i < nr; i++)
		if (r[2 * i] == -1 || r[2 * i + 1] == -1) {
			if (r[2 * i] != -1 || r[2 * i + 1] != -1)
				die("%s line %d: %s has a range (%lld %lld) half -1", efile, line, up, r[2 * i], r[2 * i + 1]);
			free(up);
			return;
		}
	for (i = 0; i < nr; i++)
		if (r[2 * i] < r[2 * i + 1] || r[2 * i + 1] < 0 || (size_t)r[2 * i] >= top ||
		    r[2 * i] / 64 != r[2 * i + 1] / 64)
			die("%s line %d: %s's range (%lld %lld) in %s", efile, line, up, r[2 * i], r[2 * i + 1], e->name);
	for (i = 0; i < e->nf[k]; i++)
		if (!strcmp(e->f[k][i].name, up))
			die("%s line %d: a second %s in %s", efile, line, up, e->name);
	f.name = up;
	f.nr = nr;
	f.null = 0;
	f.r = xmalloc(2 * nr * sizeof *f.r);
	memcpy(f.r, r, 2 * nr * sizeof *f.r);
	e->f[k] = xrealloc(e->f[k], (e->nf[k] + 1) * sizeof *e->f[k]);
	e->f[k][e->nf[k]++] = f;
}

/* the text of REL with comments removed and continued lines joined (line breaks kept, for the line numbers) */
static char *elk_clean(const char *rel)
{
	size_t n, i, o = 0;
	char *t = read_file(cat3(mesa_dir, "/", rel), &n), *c = xmalloc(n + 1);
	read_files[nread_files++] = xstrdup(rel);
	for (i = 0; i < n; i++) {
		if (t[i] == '/' && t[i + 1] == '*') {
			for (i += 2; i < n && !(t[i] == '*' && t[i + 1] == '/'); i++)
				if (t[i] == '\n')
					c[o++] = '\n';
			i++;
			c[o++] = ' ';
		} else if (t[i] == '/' && t[i + 1] == '/') {
			while (i < n && t[i] != '\n')
				i++;
			i--;
		} else if (t[i] == '\\' && t[i + 1] == '\n') {
			c[o++] = ' ';
			c[o++] = '\001'; /* a joined line: counted, not a break */
			i++;
		} else {
			c[o++] = t[i];
		}
	}
	c[o] = 0;
	free(t);
	return c;
}

static void read_elk_inst(const char *rel)
{
	static const char *const macros[] = {"F", "FC", "FJ", "F8", "FF", "ELK_IA1_ADDR_IMM", "ELK_IA16_ADDR_IMM",
					     "REG_TYPE", NULL};
	char *text = elk_clean(rel), *line = text;
	int lineno = 1, compact = 0, g, any[2] = {0, 0};
	size_t m;
	efile = rel;
	for (g = 0; g < NELK; g++) {
		Enc *e;
		if (nencs == sizeof encs / sizeof encs[0])
			die("too many encodings");
		e = &encs[nencs];
		memset(e, 0, sizeof *e);
		e->name = (char *)elk_gens[g].enc;
		e->file = (char *)rel;
		e->done = 1;
		elk_enc[g] = (int)nencs++;
	}
	while (*line) {
		char *eol = strchr(line, '\n'), *p, *args[16];
		size_t nargs = 0, len, joined = 0;
		int depth = 0, at = lineno;
		if (line[0] == '#') {
			/* a directive (with its joined lines): the compact macros are defined to write elk_compact_inst */
			char *end = eol ? eol : line + strlen(line);
			char save = *end;
			*end = 0;
			if (!strncmp(line, "#define", 7) && strstr(line, "elk_compact_inst_set_bits"))
				compact = 1;
			*end = save;
		} else {
			for (m = 0; macros[m]; m++) {
				len = strlen(macros[m]);
				if (!strncmp(line, macros[m], len) && line[len] == '(')
					break;
			}
			if (macros[m]) {
				/* the arguments: split at the commas outside parentheses, up to the closing one */
				p = line + strlen(macros[m]) + 1;
				args[nargs++] = p;
				for (; *p; p++) {
					if (*p == '\n')
						lineno++;
					else if (*p == '\001')
						*p = ' ';
					if (*p == '(')
						depth++;
					else if (*p == ')' && depth-- == 0)
						break;
					else if (*p == ',' && depth == 0) {
						*p = 0;
						if (nargs == sizeof args / sizeof args[0])
							die("%s line %d: too many arguments", rel, at);
						args[nargs++] = p + 1;
					}
				}
				if (!*p)
					die("%s line %d: no closing parenthesis", rel, at);
				*p = 0;
				eol = strchr(p + 1, '\n');
				if (!strcmp(macros[m], "REG_TYPE"))
					goto next;
				for (g = 0; g < NELK; g++) {
					int v = elk_gens[g].verx10, k = compact ? 2 : 0;
					long long r[4];
					size_t nr = 1;
					const char *name = NULL;
					char nbuf[64];
					Enc *e = &encs[elk_enc[g]];
					/* every argument but the name read, so each holds an expression i915gen knows */
					for (len = 1; len < nargs; len++)
						earg(args, nargs, len, v, at);
					{
						const char *s = args[0];
						while (*s == ' ' || *s == '\n')
							s++;
						snprintf(nbuf, sizeof nbuf, "%.*s", (int)strcspn(s, " \n"), s);
						name = nbuf;
					}
					if (!strcmp(macros[m], "F")) {
						if (nargs != 3)
							die("%s line %d: F with %zu arguments", rel, at, nargs);
						r[0] = earg(args, nargs, 1, v, at), r[1] = earg(args, nargs, 2, v, at);
					} else if (!strcmp(macros[m], "FC") || !strcmp(macros[m], "FJ")) {
						if (nargs != 4)
							die("%s line %d: %s with %zu arguments", rel, at, macros[m], nargs);
						if (!earg(args, nargs, 3, v, at))
							continue;
						r[0] = earg(args, nargs, 1, v, at), r[1] = earg(args, nargs, 2, v, at);
					} else if (!strcmp(macros[m], "F8")) {
						if (nargs != 5)
							die("%s line %d: F8 with %zu arguments", rel, at, nargs);
						r[0] = earg(args, nargs, v >= 80 ? 3 : 1, v, at);
						r[1] = earg(args, nargs, v >= 80 ? 4 : 2, v, at);
					} else if (!strcmp(macros[m], "FF")) {
						/* BOUNDS: ver >= 8, >= 7, >= 6, >= 5, verx10 >= 45, else 4 */
						int i = v >= 80 ? 5 : v >= 70 ? 4 : v >= 60 ? 3 : v >= 50 ? 2 : v >= 45 ? 1 : 0;
						if (nargs != 13 || compact)
							die("%s line %d: FF with %zu arguments", rel, at, nargs);
						r[0] = earg(args, nargs, 1 + 2 * i, v, at), r[1] = earg(args, nargs, 2 + 2 * i, v, at);
					} else {
						/* ELK_IA1_ADDR_IMM, ELK_IA16_ADDR_IMM: on 8 bit 9 alone and the bits below it
						   (IA16: AddrImm[8:4], the value shifted right by 4) */
						if (nargs != 6 || compact)
							die("%s line %d: %s with %zu arguments", rel, at, macros[m], nargs);
						snprintf(nbuf, sizeof nbuf, "%.*s_%s_addr_imm", (int)strcspn(args[0], " \n"), args[0],
							 strstr(macros[m], "IA16") ? "ia16" : "ia1");
						if (v >= 80) {
							r[0] = r[1] = earg(args, nargs, 3, v, at);
							r[2] = earg(args, nargs, 4, v, at), r[3] = earg(args, nargs, 5, v, at);
							nr = 2;
						} else {
							r[0] = earg(args, nargs, 1, v, at), r[1] = earg(args, nargs, 2, v, at);
						}
					}
					elk_add(e, k, name, r, nr, at);
				}
				any[compact] = 1;
			}
		}
	next:
		if (!eol)
			break;
		/* the joined lines of a directive or a call */
		for (p = line; p < eol; p++)
			if (*p == '\001')
				joined++;
		lineno += (int)joined + 1;
		line = eol + 1;
	}
	if (!any[0] || !any[1])
		die("%s: no %s fields", rel, any[0] ? "compact" : "128-bit");
}

/* intel_gfx_ver_enum.h: each gfx_ver's bit, and the three macros that combine them, as i915gen reads them */
static struct {
	char *name;
	unsigned long long bit;
} gfxv[32];
static size_t ngfxv;

static void read_gfx_vers(const char *rel)
{
	static const char *const defs[] = {"#define GFX_LT(ver) ((ver) - 1)", "#define GFX_GE(ver) (~GFX_LT(ver))",
					   "#define GFX_LE(ver) (GFX_LT(ver) | (ver))", NULL};
	char *t = elk_clean(rel), *p = strstr(t, "enum gfx_ver {"), *end;
	size_t i;
	if (!p || !(end = strstr(p, "};")))
		die("%s: no enum gfx_ver", rel);
	for (i = 0; defs[i]; i++)
		if (!strstr(t, defs[i]))
			die("%s: no \"%s\": i915gen reads GFX_LT, GFX_GE and GFX_LE so", rel, defs[i]);
	p += strlen("enum gfx_ver {");
	while (p < end) {
		char name[32];
		int n, shift;
		while (p < end && (isspace((unsigned char)*p) || *p == ','))
			p++;
		if (p >= end)
			break;
		if (sscanf(p, "%31[A-Z0-9_] = (1 << %d)%n", name, &shift, &n) == 2) {
			gfxv[ngfxv].name = xstrdup(name);
			gfxv[ngfxv++].bit = 1ull << shift;
		} else if (sscanf(p, "%31[A-Z0-9_] = ~0%n", name, &n) == 1 && !strcmp(name, "GFX_ALL")) {
			gfxv[ngfxv].name = xstrdup(name);
			gfxv[ngfxv++].bit = ~0ull;
		} else {
			die("%s: an enum gfx_ver value i915gen does not read: %.40s", rel, p);
		}
		p += n;
		if (ngfxv == sizeof gfxv / sizeof gfxv[0])
			die("%s: too many gfx_ver values", rel);
	}
	free(t);
}

static unsigned long long gor(void);

static unsigned long long gprim(void)
{
	size_t i;
	unsigned long long v;
	espace();
	if (esym("~"))
		return ~gprim();
	if (esym("(")) {
		v = gor();
		if (!esym(")"))
			edie("no )");
		return v;
	}
	{
		int kind = eword("GFX_LT") ? 1 : eword("GFX_GE") ? 2 : eword("GFX_LE") ? 3 : 0;
		if (kind) {
			if (!esym("("))
				edie("no ( after GFX_*");
			v = gor();
			if (!esym(")"))
				edie("no ) after GFX_*");
			/* the #defines read_gfx_vers found: (ver) - 1, ~GFX_LT(ver), GFX_LT(ver) | (ver) */
			return kind == 1 ? v - 1 : kind == 2 ? ~(v - 1) : (v - 1) | v;
		}
	}
	for (i = 0; i < ngfxv; i++)
		if (eword(gfxv[i].name))
			return gfxv[i].bit;
	edie("a generation i915gen does not know");
	return 0;
}

static unsigned long long gand(void)
{
	unsigned long long v = gprim();
	while ((espace(), *ep == '&')) {
		ep++;
		v &= gprim();
	}
	return v;
}

static unsigned long long gor(void)
{
	unsigned long long v = gand();
	while ((espace(), *ep == '|')) {
		ep++;
		v |= gand();
	}
	return v;
}

/* elk_eu.c's opcode_descs: { ELK_OPCODE_<IR>, number, "name", sources, destinations, generations }. An opcode is
   gen_opcodes.py's when its IR name is that one's enum name (the name upper-cased: CONTINUE is elk's "cont"),
   else one of its own, of format "ELK" */
static void read_elk_opcodes(const char *rel)
{
	char *t = elk_clean(rel), *p = strstr(t, "opcode_descs[] = {"), *end;
	size_t o, nelk = 0;
	int g;
	if (!p || !(end = strstr(p, "};")))
		die("%s: no opcode_descs", rel);
	efile = rel;
	elk_op_hw = xmalloc(nops * NELK * sizeof *elk_op_hw);
	for (o = 0; o < nops * NELK; o++)
		elk_op_hw[o] = -1;
	p += strlen("opcode_descs[] = {");
	for (;;) {
		char ir[64], name[64];
		int hw, nsrc, ndst, n;
		unsigned long long gens;
		char *close;
		while (p < end && (isspace((unsigned char)*p) || *p == ','))
			p++;
		if (p >= end)
			break;
		if (sscanf(p, "{ ELK_OPCODE_%63[A-Z0-9_], %d, \"%63[^\"]\", %d, %d,%n", ir, &hw, name, &nsrc, &ndst, &n) != 5)
			die("%s: an opcode_descs entry i915gen does not read: %.60s", rel, p);
		close = strchr(p, '}');
		if (!close || close > end)
			die("%s: an opcode_descs entry with no }", rel);
		*close = 0;
		ep = p + n;
		eline = 0;
		gens = gor();
		espace();
		if (*ep)
			edie("text after an opcode's generations");
		p = close + 1;
		nelk++;
		for (o = 0; o < nops; o++) {
			char up[64];
			size_t k;
			for (k = 0; ops[o].name[k] && k + 1 < sizeof up; k++)
				up[k] = (char)toupper((unsigned char)ops[o].name[k]);
			up[k] = 0;
			if (!strcmp(up, ir))
				break;
		}
		if (o == nops) {
			/* an opcode gen_opcodes.py does not have: its IR name lower-cased */
			Op x;
			size_t k;
			int on = 0;
			for (g = 0; g < NELK; g++)
				on |= (gens & elk_bit(g)) != 0;
			if (!on)
				continue;
			memset(&x, 0, sizeof x);
			x.name = xstrdup(ir);
			for (k = 0; x.name[k]; k++)
				x.name[k] = (char)tolower((unsigned char)x.name[k]);
			if (strcmp(x.name, name))
				die("%s: ELK_OPCODE_%s is printed \"%s\", and gen_opcodes.py has no %s", rel, ir, name, x.name);
			x.format = "ELK";
			x.srcs = nsrc;
			x.props = ndst ? 0 : P_NO_DST;
			for (k = 0; k < NHWKEYS; k++)
				x.hw[k] = -1;
			ops = xrealloc(ops, (nops + 1) * sizeof *ops);
			ops[nops] = x;
			elk_op_hw = xrealloc(elk_op_hw, (nops + 1) * NELK * sizeof *elk_op_hw);
			for (g = 0; g < NELK; g++)
				elk_op_hw[nops * NELK + g] = -1;
			nops++;
		}
		for (g = 0; g < NELK; g++)
			if (gens & elk_bit(g)) {
				if (elk_op_hw[o * NELK + g] >= 0)
					die("%s: two numbers for %s on %s", rel, ops[o].name, elk_gens[g].enc);
				elk_op_hw[o * NELK + g] = hw;
			}
	}
	if (!nelk)
		die("%s: no opcodes", rel);
	free(t);
}

static unsigned long long elk_bit(int g)
{
	size_t i;
	for (i = 0; i < ngfxv; i++)
		if (!strcmp(gfxv[i].name, elk_gens[g].bit))
			return gfxv[i].bit;
	die("intel_gfx_ver_enum.h has no %s", elk_gens[g].bit);
	return 0;
}

static void write_eu(void)
{
	static const char *const encfiles[] = {"src/intel/compiler/gen/pre_xe.json", "src/intel/compiler/gen/xe.json",
					       NULL};
	const char *opfile = "src/intel/compiler/gen/gen_opcodes.py";
	size_t i, k, f, p, o, first = nread_files;
	int g;
	read_elk_inst("src/intel/compiler/elk/elk_inst.h");
	for (i = 0; encfiles[i]; i++)
		read_encodings(encfiles[i]);
	for (i = 0; i < nencs; i++)
		enc_resolve(&encs[i]);
	read_opcodes(opfile);
	read_gfx_vers("src/intel/compiler/intel_gfx_ver_enum.h");
	read_elk_opcodes("src/intel/compiler/elk/elk_eu.c");
	/* every encoding but elk's has its key in the opcodes' table (gen_inst_info.py: the encoding's name in lower
	   case) */
	for (i = NELK; i < nencs; i++) {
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
	fprintf(out, ";;;; From Mesa %s's compilers ([MESAINTEL], MIT), src/intel/compiler/: elk's (gens 4 to 8) and the\n"
		     ";;;; EU instruction library's (gen/: gen 9 on):\n", version);
	for (i = first; i < nread_files; i++)
		fprintf(out, ";;;;   %s\n", read_files[i] + strlen("src/intel/compiler/"));
	fprintf(out, ";;;; The release tarball's SHA-512 is %s.\n", sha512);
	fprintf(out, ";;;; An encoding's fields are flattened as gen_inst_info.py reads them (an import's fields that\n"
		     ";;;; the encoding does not name, nulls dropped, adjacent ranges joined); a field's ranges are\n"
		     ";;;; (high low) bit pairs, the first the value's most significant bits (gen_compact.cpp's\n"
		     ";;;; uc_get). An opcode's :hw is its number in each encoding (normalize_hw_opcode: a missing\n"
		     ";;;; key takes the one before it), none where the encoding has no such instruction.\n"
		     ";;;; Gen4 to Gen8 are elk_inst.h's fields, named as its accessors upper-cased, each range where\n"
		     ";;;; the generation has one and the accessor does not assert against it (Gen75 reads Gen7's);\n"
		     ";;;; *_IA16_ADDR_IMM holds AddrImm[9:4] on Gen8. Their opcode numbers are elk_eu.c's\n"
		     ";;;; opcode_descs; an opcode gen_opcodes.py lacks has the format \"ELK\" and elk's sources.\n\n");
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
	/* a field whose ranges share a bit: kept as Mesa writes it, listed (no value of it reads back whole) */
	{
		int any = 0;
		for (i = 0; i < nencs; i++)
			for (k = 0; k < NKINDS; k++)
				for (f = 0; f < encs[i].nf[k]; f++) {
					const EField *e = &encs[i].f[k][f];
					size_t a, b;
					for (a = 0; a < e->nr; a++)
						for (b = a + 1; b < e->nr; b++)
							if (e->r[2 * a + 1] <= e->r[2 * b] && e->r[2 * b + 1] <= e->r[2 * a]) {
								fprintf(out, "%s%s %s %s: (%lld %lld) and (%lld %lld)\n",
									any ? ";;;   " : "\n;;; fields whose ranges share bits, as Mesa writes them:\n;;;   ",
									encs[i].name, kinds[k], e->name, e->r[2 * a], e->r[2 * a + 1],
									e->r[2 * b], e->r[2 * b + 1]);
								any = 1;
								a = b = e->nr;
							}
				}
	}
	fprintf(out, "\n;;; the opcodes, in gen_opcodes.py's order, then elk's that it lacks, in opcode_descs' order\n\n");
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
		for (g = 0; g < NELK; g++)
			if (elk_op_hw[o * NELK + g] >= 0) {
				fprintf(out, "%s(\"%s\" %lld)", any ? " " : "", elk_gens[g].enc, elk_op_hw[o * NELK + g]);
				any = 1;
			}
		for (i = NELK; i < nencs; i++) {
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

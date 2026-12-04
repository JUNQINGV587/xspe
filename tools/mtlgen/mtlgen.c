/* SPDX-License-Identifier: GPL-3.0-or-later */
/* mtlgen: Apple Metal SDK headers -> Lisp tables for src/isa/mtl/gen.

   mtlgen -v VERSION -b BUILD -o DIR <metal-headers-dir>

   Parses curated Apple Metal framework headers ([MTLSDK]) and emits four
   deterministic Lisp files into DIR:

     DIR/enums.lisp    MTL enums and option bitmasks with evaluated values
     DIR/types.lisp    base scalar types and Metal 3 / Metal 4 object handles
     DIR/structs.lisp  C value structs and ObjC descriptor classes (@property)
     DIR/cmds.lisp     @protocol selector signatures

   Pure C99 with zero external dependencies. Element order follows HEADERS and
   header declaration order so a rerun on the same SDK produces identical bytes. */
#include <ctype.h>
#include <inttypes.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- headers to scan, in deterministic order ---- */

static const char *const HEADERS[] = {
	"MTLTypes.h",
	"MTLGPUAddress.h",
	"MTLResource.h",
	"MTLPixelFormat.h",
	"MTLDataType.h",
	"MTLDepthStencil.h",
	"MTLSampler.h",
	"MTLTexture.h",
	"MTLVertexDescriptor.h",
	"MTLStageInputOutputDescriptor.h",
	"MTLArgument.h",
	"MTLPipeline.h",
	"MTLDevice.h",
	"MTLCommandEncoder.h",
	"MTLCommandQueue.h",
	"MTLCommandBuffer.h",
	"MTLBlitCommandEncoder.h",
	"MTLComputeCommandEncoder.h",
	"MTLRenderPass.h",
	"MTLRenderCommandEncoder.h",
	"MTLRenderPipeline.h",
	"MTLLibrary.h",
	"MTLResidencySet.h",
	"MTL4BufferRange.h",
	"MTL4CommandEncoder.h",
	"MTL4CommandAllocator.h",
	"MTL4CommandBuffer.h",
	"MTL4CommandQueue.h",
	"MTL4ArgumentTable.h",
	"MTL4PipelineState.h",
	"MTL4RenderPass.h",
	"MTL4RenderCommandEncoder.h",
	"MTL4RenderPipeline.h",
	"MTL4ComputeCommandEncoder.h",
	"MTL4ComputePipeline.h",
	NULL,
};

/* ---- errors and memory ---- */

static void die(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	fprintf(stderr, "mtlgen: ");
	vfprintf(stderr, fmt, ap);
	fprintf(stderr, "\n");
	va_end(ap);
	exit(1);
}

static void *xmalloc(size_t n)
{
	void *p = malloc(n ? n : 1);
	if (!p)
		die("out of memory");
	return p;
}

static void *xrealloc(void *p, size_t n)
{
	p = realloc(p, n ? n : 1);
	if (!p)
		die("out of memory");
	return p;
}

static char *xstrndup(const char *s, size_t n)
{
	char *p = xmalloc(n + 1);
	memcpy(p, s, n);
	p[n] = 0;
	return p;
}

static char *xstrdup(const char *s)
{
	return xstrndup(s, strlen(s));
}

typedef struct {
	char *data;
	size_t len;
	size_t cap;
} StrBuf;

static void sb_init(StrBuf *b)
{
	b->cap = 256;
	b->data = xmalloc(b->cap);
	b->data[0] = 0;
	b->len = 0;
}

static void sb_append_n(StrBuf *b, const char *s, size_t n)
{
	if (b->len + n + 1 > b->cap) {
		while (b->len + n + 1 > b->cap)
			b->cap *= 2;
		b->data = xrealloc(b->data, b->cap);
	}
	memcpy(b->data + b->len, s, n);
	b->len += n;
	b->data[b->len] = 0;
}

static void sb_append(StrBuf *b, const char *s)
{
	sb_append_n(b, s, strlen(s));
}

static void sb_append_ch(StrBuf *b, char c)
{
	sb_append_n(b, &c, 1);
}

static char *read_file(const char *path)
{
	FILE *f = fopen(path, "rb");
	char *buf;
	size_t cap = 4096, len = 0, r;
	if (!f)
		die("cannot open %s", path);
	buf = xmalloc(cap);
	while ((r = fread(buf + len, 1, cap - len - 1, f)) > 0) {
		len += r;
		if (cap - len - 1 == 0) {
			cap *= 2;
			buf = xrealloc(buf, cap);
		}
	}
	fclose(f);
	buf[len] = 0;
	return buf;
}

/* ---- constant symbol table (#define and enum values) ---- */

typedef struct {
	char *name;
	uint64_t val;
	int is_signed;
} ConstSym;

static ConstSym *g_consts = NULL;
static size_t g_nconsts = 0, g_capconsts = 0;

static void const_set(const char *name, uint64_t val, int is_signed)
{
	size_t i;
	for (i = 0; i < g_nconsts; i++) {
		if (strcmp(g_consts[i].name, name) == 0) {
			g_consts[i].val = val;
			g_consts[i].is_signed = is_signed;
			return;
		}
	}
	if (g_nconsts == g_capconsts) {
		g_capconsts = g_capconsts ? g_capconsts * 2 : 256;
		g_consts = xrealloc(g_consts, g_capconsts * sizeof(*g_consts));
	}
	g_consts[g_nconsts].name = xstrdup(name);
	g_consts[g_nconsts].val = val;
	g_consts[g_nconsts].is_signed = is_signed;
	g_nconsts++;
}

static int const_get(const char *name, uint64_t *val, int *is_signed)
{
	size_t i;
	if (strcmp(name, "NSUIntegerMax") == 0) {
		*val = UINT64_MAX;
		if (is_signed)
			*is_signed = 0;
		return 1;
	}
	if (strcmp(name, "NSIntegerMax") == 0) {
		*val = (uint64_t)INT64_MAX;
		if (is_signed)
			*is_signed = 1;
		return 1;
	}
	if (strcmp(name, "NSIntegerMin") == 0) {
		*val = (uint64_t)INT64_MIN;
		if (is_signed)
			*is_signed = 1;
		return 1;
	}
	for (i = 0; i < g_nconsts; i++) {
		if (strcmp(g_consts[i].name, name) == 0) {
			*val = g_consts[i].val;
			if (is_signed)
				*is_signed = g_consts[i].is_signed;
			return 1;
		}
	}
	return 0;
}

/* ---- comment & preprocessor normalization ---- */

typedef struct {
	int active;
	int branch_taken;
} CondFrame;

static int is_ident_start(unsigned char c)
{
	return isalpha(c) || c == '_';
}

static int is_ident_char(unsigned char c)
{
	return isalnum(c) || c == '_';
}

static char *preprocess_header(const char *src)
{
	StrBuf out;
	StrBuf line;
	const char *p = src;
	CondFrame stack[64];
	int sp = 0;
	int in_block_comment = 0;

	sb_init(&out);

	while (*p) {
		sb_init(&line);
		while (*p) {
			if (!in_block_comment && p[0] == '\\' && (p[1] == '\n' || (p[1] == '\r' && p[2] == '\n'))) {
				p += (p[1] == '\r') ? 3 : 2;
				sb_append_ch(&line, ' ');
				continue;
			}
			if (in_block_comment) {
				if (p[0] == '*' && p[1] == '/') {
					in_block_comment = 0;
					p += 2;
					sb_append_ch(&line, ' ');
					continue;
				}
				if (*p == '\n') {
					p++;
					break;
				}
				p++;
				continue;
			}
			if (p[0] == '/' && p[1] == '*') {
				in_block_comment = 1;
				p += 2;
				continue;
			}
			if (p[0] == '/' && p[1] == '/') {
				while (*p && *p != '\n')
					p++;
				if (*p == '\n')
					p++;
				break;
			}
			if (*p == '"') {
				sb_append_ch(&line, *p++);
				while (*p && *p != '"' && *p != '\n') {
					if (*p == '\\' && p[1])
						sb_append_ch(&line, *p++);
					sb_append_ch(&line, *p++);
				}
				if (*p == '"')
					sb_append_ch(&line, *p++);
				continue;
			}
			if (*p == '\n') {
				p++;
				break;
			}
			if (*p != '\r')
				sb_append_ch(&line, *p);
			p++;
		}

		const char *s = line.data;
		while (*s && isspace((unsigned char)*s))
			s++;

		int currently_active = 1;
		for (int i = 0; i < sp; i++) {
			if (!stack[i].active) {
				currently_active = 0;
				break;
			}
		}

		if (*s == '#') {
			s++;
			while (*s && isspace((unsigned char)*s))
				s++;
			if (strncmp(s, "ifdef", 5) == 0 && isspace((unsigned char)s[5])) {
				s += 5;
				while (*s && isspace((unsigned char)*s))
					s++;
				int cond = 1;
				if ((strncmp(s, "__cplusplus", 11) == 0 && !is_ident_char((unsigned char)s[11])) ||
				    (strncmp(s, "__METAL_VERSION__", 17) == 0 && !is_ident_char((unsigned char)s[17])))
					cond = 0;
				if (sp < 64) {
					stack[sp].active = cond;
					stack[sp].branch_taken = cond;
					sp++;
				}
			} else if (strncmp(s, "ifndef", 6) == 0 && isspace((unsigned char)s[6])) {
				if (sp < 64) {
					stack[sp].active = 1;
					stack[sp].branch_taken = 1;
					sp++;
				}
			} else if (strncmp(s, "if", 2) == 0 && (isspace((unsigned char)s[2]) || s[2] == '(')) {
				int cond = 1;
				if (strstr(s, "__cplusplus") || strstr(s, "__METAL_VERSION__"))
					cond = 0;
				if (sp < 64) {
					stack[sp].active = cond;
					stack[sp].branch_taken = cond;
					sp++;
				}
			} else if (strncmp(s, "else", 4) == 0 && (!s[4] || isspace((unsigned char)s[4]))) {
				if (sp > 0) {
					stack[sp - 1].active = !stack[sp - 1].branch_taken;
					stack[sp - 1].branch_taken = 1;
				}
			} else if (strncmp(s, "elif", 4) == 0 && isspace((unsigned char)s[4])) {
				if (sp > 0) {
					stack[sp - 1].active = !stack[sp - 1].branch_taken;
					if (stack[sp - 1].active)
						stack[sp - 1].branch_taken = 1;
				}
			} else if (strncmp(s, "endif", 5) == 0) {
				if (sp > 0)
					sp--;
			} else if (currently_active && strncmp(s, "define", 6) == 0 && isspace((unsigned char)s[6])) {
				sb_append(&out, "\n#define ");
				sb_append(&out, s + 6);
				sb_append_ch(&out, '\n');
			}
			free(line.data);
			continue;
		}

		if (currently_active) {
			sb_append(&out, line.data);
			sb_append_ch(&out, '\n');
		}
		free(line.data);
	}
	return out.data;
}

/* ---- integer expression evaluator ---- */

typedef struct {
	const char *p;
	int err;
	int is_signed;
} ExprParser;

static uint64_t parse_expr(ExprParser *ep);

static void ep_skip(ExprParser *ep)
{
	while (*ep->p && isspace((unsigned char)*ep->p))
		ep->p++;
}

static uint64_t parse_primary(ExprParser *ep)
{
	ep_skip(ep);
	if (*ep->p == '(') {
		ep->p++;
		const char *save = ep->p;
		while (*save && isspace((unsigned char)*save))
			save++;
		if (is_ident_start((unsigned char)*save)) {
			const char *id0 = save;
			while (is_ident_char((unsigned char)*save))
				save++;
			size_t idlen = (size_t)(save - id0);
			while (*save && isspace((unsigned char)*save))
				save++;
			if (*save == ')' && ((idlen == 8 && strncmp(id0, "uint64_t", 8) == 0) ||
					     (idlen == 7 && strncmp(id0, "int64_t", 7) == 0) ||
					     (idlen == 8 && strncmp(id0, "uint32_t", 8) == 0) ||
					     (idlen == 7 && strncmp(id0, "int32_t", 7) == 0) ||
					     (idlen == 10 && strncmp(id0, "NSUInteger", 10) == 0) ||
					     (idlen == 9 && strncmp(id0, "NSInteger", 9) == 0))) {
				ep->p = save + 1;
				return parse_primary(ep);
			}
		}
		uint64_t v = parse_expr(ep);
		ep_skip(ep);
		if (*ep->p == ')')
			ep->p++;
		else
			ep->err = 1;
		return v;
	}
	if (*ep->p == '-') {
		ep->p++;
		ep->is_signed = 1;
		return (uint64_t)(-(int64_t)parse_primary(ep));
	}
	if (*ep->p == '+') {
		ep->p++;
		return parse_primary(ep);
	}
	if (*ep->p == '~') {
		ep->p++;
		return ~parse_primary(ep);
	}
	if (isdigit((unsigned char)*ep->p)) {
		char *end = NULL;
		uint64_t v = strtoull(ep->p, &end, 0);
		ep->p = end;
		while (*ep->p == 'u' || *ep->p == 'U' || *ep->p == 'l' || *ep->p == 'L')
			ep->p++;
		return v;
	}
	if (is_ident_start((unsigned char)*ep->p)) {
		const char *s = ep->p;
		while (is_ident_char((unsigned char)*ep->p))
			ep->p++;
		char *name = xstrndup(s, (size_t)(ep->p - s));
		uint64_t v = 0;
		int sg = 0;
		if (!const_get(name, &v, &sg))
			ep->err = 1;
		else if (sg)
			ep->is_signed = 1;
		free(name);
		return v;
	}
	ep->err = 1;
	return 0;
}

static uint64_t parse_shift(ExprParser *ep)
{
	uint64_t v = parse_primary(ep);
	for (;;) {
		ep_skip(ep);
		if (ep->p[0] == '<' && ep->p[1] == '<') {
			ep->p += 2;
			uint64_t r = parse_primary(ep);
			v = (r < 64) ? (v << r) : 0;
		} else if (ep->p[0] == '>' && ep->p[1] == '>') {
			ep->p += 2;
			uint64_t r = parse_primary(ep);
			v = (r < 64) ? (v >> r) : 0;
		} else {
			break;
		}
	}
	return v;
}

static uint64_t parse_add(ExprParser *ep)
{
	uint64_t v = parse_shift(ep);
	for (;;) {
		ep_skip(ep);
		if (*ep->p == '+') {
			ep->p++;
			v += parse_shift(ep);
		} else if (*ep->p == '-') {
			ep->p++;
			v -= parse_shift(ep);
		} else {
			break;
		}
	}
	return v;
}

static uint64_t parse_bitand(ExprParser *ep)
{
	uint64_t v = parse_add(ep);
	for (;;) {
		ep_skip(ep);
		if (ep->p[0] == '&' && ep->p[1] != '&') {
			ep->p++;
			v &= parse_add(ep);
		} else {
			break;
		}
	}
	return v;
}

static uint64_t parse_bitor(ExprParser *ep)
{
	uint64_t v = parse_bitand(ep);
	for (;;) {
		ep_skip(ep);
		if (ep->p[0] == '|' && ep->p[1] != '|') {
			ep->p++;
			v |= parse_bitand(ep);
		} else {
			break;
		}
	}
	return v;
}

static uint64_t parse_expr(ExprParser *ep)
{
	return parse_bitor(ep);
}

static int eval_int_expr(const char *s, uint64_t *out, int *is_signed)
{
	ExprParser ep;
	ep.p = s;
	ep.err = 0;
	ep.is_signed = 0;
	uint64_t v = parse_expr(&ep);
	ep_skip(&ep);
	if (ep.err || *ep.p != 0)
		return 0;
	*out = v;
	if (is_signed)
		*is_signed = ep.is_signed;
	return 1;
}

/* ---- annotation stripping helpers ---- */

static const char *skip_balanced(const char *p, char open, char close)
{
	int depth = 1;
	if (*p != open)
		return p;
	p++;
	while (*p && depth > 0) {
		if (*p == '"') {
			p++;
			while (*p && *p != '"') {
				if (*p == '\\' && p[1])
					p++;
				p++;
			}
			if (*p == '"')
				p++;
			continue;
		}
		if (*p == open)
			depth++;
		else if (*p == close)
			depth--;
		p++;
	}
	return p;
}

static int match_kw(const char *p, const char *kw)
{
	size_t n = strlen(kw);
	return strncmp(p, kw, n) == 0 && !is_ident_char((unsigned char)p[n]);
}

static char *strip_annotations(const char *src)
{
	static const char *const paren_macros[] = {
		"API_AVAILABLE",
		"API_DEPRECATED",
		"API_DEPRECATED_WITH_REPLACEMENT",
		"API_UNAVAILABLE",
		"NS_AVAILABLE",
		"NS_DEPRECATED",
		"NS_SWIFT_NAME",
		"NS_SWIFT_UNAVAILABLE",
		"NS_ENUM_AVAILABLE",
		"NS_AVAILABLE_MAC",
		"NS_AVAILABLE_IOS",
		"__attribute__",
		NULL
	};
	static const char *const bare_macros[] = {
		"MTL_EXPORT",
		"NS_ASSUME_NONNULL_BEGIN",
		"NS_ASSUME_NONNULL_END",
		"NS_SWIFT_SENDABLE",
		"NS_RETURNS_RETAINED",
		"NS_RETURNS_NOT_RETAINED",
		"NS_RETURNS_INNER_POINTER",
		"nullable",
		"nonnull",
		"null_resettable",
		"__nullable",
		"_Nullable",
		"__nonnull",
		"_Nonnull",
		"__kindof",
		"__autoreleasing",
		"__strong",
		"__weak",
		"__unsafe_unretained",
		NULL
	};
	StrBuf sb;
	const char *p = src;
	sb_init(&sb);

	while (*p) {
		if (p[0] == '\n' && strncmp(p + 1, "#define ", 8) == 0) {
			/* Keep #define lines intact */
			sb_append_ch(&sb, *p++);
			while (*p && *p != '\n')
				sb_append_ch(&sb, *p++);
			continue;
		}
		if (is_ident_start((unsigned char)*p)) {
			int matched = 0;
			int i;
			for (i = 0; paren_macros[i]; i++) {
				if (match_kw(p, paren_macros[i])) {
					const char *q = p + strlen(paren_macros[i]);
					while (*q && isspace((unsigned char)*q))
						q++;
					if (*q == '(')
						p = skip_balanced(q, '(', ')');
					else
						p = q;
					sb_append_ch(&sb, ' ');
					matched = 1;
					break;
				}
			}
			if (matched)
				continue;
			for (i = 0; bare_macros[i]; i++) {
				if (match_kw(p, bare_macros[i])) {
					p += strlen(bare_macros[i]);
					sb_append_ch(&sb, ' ');
					matched = 1;
					break;
				}
			}
			if (matched)
				continue;
			while (is_ident_char((unsigned char)*p))
				sb_append_ch(&sb, *p++);
			continue;
		}
		if (*p == '"') {
			sb_append_ch(&sb, *p++);
			while (*p && *p != '"') {
				if (*p == '\\' && p[1])
					sb_append_ch(&sb, *p++);
				sb_append_ch(&sb, *p++);
			}
			if (*p == '"')
				sb_append_ch(&sb, *p++);
			continue;
		}
		sb_append_ch(&sb, *p++);
	}
	return sb.data;
}

static char *trim_ws(const char *s, size_t n)
{
	while (n > 0 && isspace((unsigned char)*s)) {
		s++;
		n--;
	}
	while (n > 0 && isspace((unsigned char)s[n - 1]))
		n--;
	return xstrndup(s, n);
}

static char *collapse_ws(const char *s)
{
	StrBuf sb;
	int in_ws = 1;
	sb_init(&sb);
	while (*s) {
		if (isspace((unsigned char)*s)) {
			if (!in_ws) {
				sb_append_ch(&sb, ' ');
				in_ws = 1;
			}
		} else {
			sb_append_ch(&sb, *s);
			in_ws = 0;
		}
		s++;
	}
	if (sb.len > 0 && sb.data[sb.len - 1] == ' ')
		sb.data[--sb.len] = 0;
	return sb.data;
}

/* ---- collected AST records ---- */

typedef struct {
	char *name;
	uint64_t val;
	int is_signed;
} EnumEntry;

typedef struct {
	char *name;
	int is_bitmask;
	int width;
	char *header;
	EnumEntry *entries;
	size_t nentries;
} EnumDef;

typedef struct {
	char *name;
	char *type;
	int ptr;
	char *array_dim;
} StructMember;

typedef struct {
	char *name;
	char *header;
	StructMember *members;
	size_t nmembers;
} StructDef;

typedef struct {
	char *name;
	char *type;
	int ptr;
	int readonly;
	int copy;
	char *getter;
} PropDef;

typedef struct {
	char *name;
	char *super;
	char *header;
	PropDef *props;
	size_t nprops;
} DescDef;

typedef struct {
	char *name;
	char *type;
	int ptr;
} ParamDef;

typedef struct {
	char *proto;
	char *selector;
	char *ret_type;
	int ret_ptr;
	char *header;
	ParamDef *params;
	size_t nparams;
} CmdDef;

typedef struct {
	char *name;
	char *header;
	char *kind;
} HandleDef;

static EnumDef *g_enums = NULL;
static size_t g_nenums = 0;
static StructDef *g_structs = NULL;
static size_t g_nstructs = 0;
static DescDef *g_descs = NULL;
static size_t g_ndescs = 0;
static CmdDef *g_cmds = NULL;
static size_t g_ncmds = 0;
static HandleDef *g_handles = NULL;
static size_t g_nhandles = 0;

static void add_handle(const char *name, const char *header, const char *kind)
{
	size_t i;
	for (i = 0; i < g_nhandles; i++) {
		if (strcmp(g_handles[i].name, name) == 0)
			return;
	}
	g_handles = xrealloc(g_handles, (g_nhandles + 1) * sizeof(*g_handles));
	g_handles[g_nhandles].name = xstrdup(name);
	g_handles[g_nhandles].header = xstrdup(header);
	g_handles[g_nhandles].kind = xstrdup(kind);
	g_nhandles++;
}

static int base_type_width(const char *t)
{
	if (strcmp(t, "uint8_t") == 0 || strcmp(t, "int8_t") == 0)
		return 8;
	if (strcmp(t, "uint16_t") == 0 || strcmp(t, "int16_t") == 0)
		return 16;
	if (strcmp(t, "uint32_t") == 0 || strcmp(t, "int32_t") == 0)
		return 32;
	return 64;
}

static int base_type_signed(const char *t)
{
	return strcmp(t, "NSInteger") == 0 || strcmp(t, "int8_t") == 0 ||
	       strcmp(t, "int16_t") == 0 || strcmp(t, "int32_t") == 0 ||
	       strcmp(t, "int64_t") == 0;
}

/* Normalize a C/ObjC type string into base type + pointer depth.
   Handles array parameters like "const id<MTLBuffer> [__nonnull]" as ptr+1. */
static void normalize_type(const char *raw, char **out_type, int *out_ptr)
{
	char *clean = collapse_ws(raw);
	size_t len = strlen(clean);
	int ptr = 0;
	StrBuf tb;
	char *tmp = xstrdup(clean);

	/* Strip trailing [...] parameter array syntax and count as pointer */
	for (;;) {
		while (len > 0 && isspace((unsigned char)tmp[len - 1]))
			tmp[--len] = 0;
		if (len > 0 && tmp[len - 1] == ']') {
			char *lb = strrchr(tmp, '[');
			if (lb) {
				ptr++;
				*lb = 0;
				len = strlen(tmp);
				continue;
			}
		}
		if (len > 0 && tmp[len - 1] == '*') {
			ptr++;
			tmp[--len] = 0;
			continue;
		}
		if (len >= 5 && strcmp(tmp + len - 5, "const") == 0 &&
		    (len == 5 || isspace((unsigned char)tmp[len - 6]))) {
			len -= 5;
			tmp[len] = 0;
			continue;
		}
		break;
	}

	const char *p = tmp;
	for (;;) {
		while (*p && isspace((unsigned char)*p))
			p++;
		if (match_kw(p, "const"))
			p += 5;
		else if (match_kw(p, "struct"))
			p += 6;
		else if (match_kw(p, "oneway"))
			p += 6;
		else
			break;
	}

	sb_init(&tb);
	if (match_kw(p, "id")) {
		const char *q = p + 2;
		while (*q && isspace((unsigned char)*q))
			q++;
		if (*q == '<') {
			const char *gt = strchr(q, '>');
			if (gt) {
				sb_append(&tb, "id<");
				q++;
				while (*q && isspace((unsigned char)*q))
					q++;
				const char *e = gt;
				while (e > q && isspace((unsigned char)e[-1]))
					e--;
				sb_append_n(&tb, q, (size_t)(e - q));
				sb_append_ch(&tb, '>');
			} else {
				sb_append(&tb, "id");
			}
		} else {
			sb_append(&tb, "id");
		}
	} else {
		/* Collapse spaces inside pointer/generic types cleanly */
		char *c2 = collapse_ws(p);
		sb_append(&tb, c2);
		free(c2);
	}

	free(tmp);
	free(clean);
	*out_type = tb.data;
	*out_ptr = ptr;
}

/* ---- curated target filters ---- */

static int wanted_struct(const char *name)
{
	static const char *const list[] = {
		"MTLOrigin",
		"MTLSize",
		"MTLRegion",
		"MTLSamplePosition",
		"MTLResourceID",
		"MTLScissorRect",
		"MTLViewport",
		"MTLClearColor",
		"MTLTextureSwizzleChannels",
		"MTLDrawPrimitivesIndirectArguments",
		"MTLDrawIndexedPrimitivesIndirectArguments",
		"MTLDrawPatchIndirectArguments",
		"MTLDispatchThreadgroupsIndirectArguments",
		"MTLVertexAmplificationViewMapping",
		"MTLQuadTessellationFactorsHalf",
		"MTLTriangleTessellationFactorsHalf",
		"MTL4BufferRange",
		NULL
	};
	int i;
	for (i = 0; list[i]; i++) {
		if (strcmp(name, list[i]) == 0)
			return 1;
	}
	return 0;
}

static int wanted_descriptor(const char *name)
{
	static const char *const list[] = {
		"MTLRenderPipelineColorAttachmentDescriptor",
		"MTLRenderPipelineDescriptor",
		"MTLStencilDescriptor",
		"MTLDepthStencilDescriptor",
		"MTLRenderPassAttachmentDescriptor",
		"MTLRenderPassColorAttachmentDescriptor",
		"MTLRenderPassDepthAttachmentDescriptor",
		"MTLRenderPassStencilAttachmentDescriptor",
		"MTLRenderPassDescriptor",
		"MTLSamplerDescriptor",
		"MTLTextureDescriptor",
		"MTLVertexBufferLayoutDescriptor",
		"MTLVertexAttributeDescriptor",
		"MTLVertexDescriptor",
		"MTLPipelineBufferDescriptor",
		"MTLCompileOptions",
		"MTLResidencySetDescriptor",
		"MTLCommandQueueDescriptor",
		"MTLCommandBufferDescriptor",
		"MTL4CommandBufferOptions",
		"MTL4CommandAllocatorDescriptor",
		"MTL4CommandQueueDescriptor",
		"MTL4ArgumentTableDescriptor",
		"MTL4PipelineOptions",
		"MTL4PipelineDescriptor",
		"MTL4RenderPassDescriptor",
		"MTL4RenderPipelineColorAttachmentDescriptor",
		"MTL4RenderPipelineDescriptor",
		"MTL4ComputePipelineDescriptor",
		NULL
	};
	int i;
	for (i = 0; list[i]; i++) {
		if (strcmp(name, list[i]) == 0)
			return 1;
	}
	return 0;
}

static int wanted_protocol(const char *name)
{
	static const char *const list[] = {
		"MTLDevice",
		"MTLCommandQueue",
		"MTLCommandBuffer",
		"MTLCommandEncoder",
		"MTLRenderCommandEncoder",
		"MTLComputeCommandEncoder",
		"MTLBlitCommandEncoder",
		"MTLResidencySet",
		"MTL4CommandEncoder",
		"MTL4CommandAllocator",
		"MTL4CommandBuffer",
		"MTL4CommandQueue",
		"MTL4ArgumentTable",
		"MTL4RenderCommandEncoder",
		"MTL4ComputeCommandEncoder",
		NULL
	};
	int i;
	for (i = 0; list[i]; i++) {
		if (strcmp(name, list[i]) == 0)
			return 1;
	}
	return 0;
}

/* ---- parsers ---- */

static void parse_define_line(const char *line)
{
	const char *p = line;
	while (*p && isspace((unsigned char)*p))
		p++;
	if (!is_ident_start((unsigned char)*p))
		return;
	const char *id0 = p;
	while (is_ident_char((unsigned char)*p))
		p++;
	if (*p == '(')
		return; /* function-like macro */
	char *name = xstrndup(id0, (size_t)(p - id0));
	while (*p && isspace((unsigned char)*p))
		p++;
	if (*p) {
		uint64_t val = 0;
		int sg = 0;
		if (eval_int_expr(p, &val, &sg))
			const_set(name, val, sg);
	}
	free(name);
}

static const char *parse_enum(const char *p, int is_bitmask, const char *header)
{
	/* positioned at '(' of NS_ENUM(base, Name) */
	if (*p != '(')
		return p;
	const char *endp = skip_balanced(p, '(', ')');
	const char *comma = strchr(p + 1, ',');
	if (!comma || comma >= endp)
		return endp;
	char *base = trim_ws(p + 1, (size_t)(comma - (p + 1)));
	char *name = trim_ws(comma + 1, (size_t)(endp - 1 - (comma + 1)));

	const char *q = endp;
	while (*q && isspace((unsigned char)*q))
		q++;
	if (*q != '{') {
		free(base);
		free(name);
		return q;
	}
	const char *close_b = skip_balanced(q, '{', '}');

	EnumDef ed;
	ed.name = name;
	ed.is_bitmask = is_bitmask;
	ed.width = base_type_width(base);
	ed.header = xstrdup(header);
	ed.entries = NULL;
	ed.nentries = 0;
	int def_signed = base_type_signed(base);
	free(base);

	/* split items inside { ... } by ',' at top level */
	uint64_t next_val = 0;
	int next_signed = def_signed;
	const char *cur = q + 1;
	const char *limit = close_b - 1;
	while (cur < limit) {
		const char *item_start = cur;
		int paren = 0;
		while (cur < limit) {
			if (*cur == '(')
				paren++;
			else if (*cur == ')' && paren > 0)
				paren--;
			else if (*cur == ',' && paren == 0)
				break;
			cur++;
		}
		char *item = trim_ws(item_start, (size_t)(cur - item_start));
		if (*cur == ',')
			cur++;
		if (*item) {
			char *eq = strchr(item, '=');
			char *ename;
			uint64_t val = next_val;
			int sg = next_signed;
			if (eq) {
				ename = trim_ws(item, (size_t)(eq - item));
				char *expr = trim_ws(eq + 1, strlen(eq + 1));
				if (!eval_int_expr(expr, &val, &sg))
					die("cannot evaluate enum %s.%s = %s", ed.name, ename, expr);
				free(expr);
			} else {
				ename = xstrdup(item);
			}
			const_set(ename, val, sg);
			ed.entries = xrealloc(ed.entries, (ed.nentries + 1) * sizeof(*ed.entries));
			ed.entries[ed.nentries].name = ename;
			ed.entries[ed.nentries].val = val;
			ed.entries[ed.nentries].is_signed = sg;
			ed.nentries++;
			next_val = val + 1;
			next_signed = sg;
		}
		free(item);
	}

	/* Append or replace if duplicate */
	g_enums = xrealloc(g_enums, (g_nenums + 1) * sizeof(*g_enums));
	g_enums[g_nenums++] = ed;
	return close_b;
}

static const char *parse_struct(const char *p, const char *header)
{
	/* p points after "typedef struct" */
	while (*p && isspace((unsigned char)*p))
		p++;
	/* Optional tag name */
	if (is_ident_start((unsigned char)*p)) {
		while (is_ident_char((unsigned char)*p))
			p++;
		while (*p && isspace((unsigned char)*p))
			p++;
	}
	if (*p != '{')
		return p;
	const char *close_b = skip_balanced(p, '{', '}');
	const char *q = close_b;
	while (*q && isspace((unsigned char)*q))
		q++;
	if (!is_ident_start((unsigned char)*q))
		return close_b;
	const char *n0 = q;
	while (is_ident_char((unsigned char)*q))
		q++;
	char *sname = xstrndup(n0, (size_t)(q - n0));
	if (!wanted_struct(sname)) {
		free(sname);
		return q;
	}

	StructDef sd;
	sd.name = sname;
	sd.header = xstrdup(header);
	sd.members = NULL;
	sd.nmembers = 0;

	/* Parse statements inside { ... } separated by ';' */
	const char *cur = p + 1;
	const char *limit = close_b - 1;
	while (cur < limit) {
		const char *semi = memchr(cur, ';', (size_t)(limit - cur));
		if (!semi)
			break;
		char *stmt = trim_ws(cur, (size_t)(semi - cur));
		cur = semi + 1;
		if (!*stmt) {
			free(stmt);
			continue;
		}
		/* Handle multi-declarator fields like "NSUInteger x, y, z" or single "type name[dim]" */
		/* Find the first ',' or end to separate base type from declarators */
		char *first_comma = strchr(stmt, ',');
		size_t first_part_len = first_comma ? (size_t)(first_comma - stmt) : strlen(stmt);
		/* In first_part, the member name is the last identifier before any '[' */
		char *first_part = trim_ws(stmt, first_part_len);
		char *lb = strchr(first_part, '[');
		char *arr = NULL;
		if (lb) {
			char *rb = strchr(lb, ']');
			if (rb)
				arr = trim_ws(lb + 1, (size_t)(rb - (lb + 1)));
			*lb = 0;
		}
		size_t flen = strlen(first_part);
		while (flen > 0 && isspace((unsigned char)first_part[flen - 1]))
			first_part[--flen] = 0;
		size_t nend = flen;
		while (flen > 0 && is_ident_char((unsigned char)first_part[flen - 1]))
			flen--;
		char *mname = xstrndup(first_part + flen, nend - flen);
		char *raw_ty = trim_ws(first_part, flen);
		char *ty = NULL;
		int ptr = 0;
		normalize_type(raw_ty, &ty, &ptr);

		sd.members = xrealloc(sd.members, (sd.nmembers + 1) * sizeof(*sd.members));
		sd.members[sd.nmembers].name = mname;
		sd.members[sd.nmembers].type = xstrdup(ty);
		sd.members[sd.nmembers].ptr = ptr;
		sd.members[sd.nmembers].array_dim = arr;
		sd.nmembers++;

		if (first_comma) {
			const char *mc = first_comma + 1;
			while (*mc) {
				const char *nc = strchr(mc, ',');
				size_t mlen = nc ? (size_t)(nc - mc) : strlen(mc);
				char *rest = trim_ws(mc, mlen);
				if (*rest) {
					sd.members = xrealloc(sd.members, (sd.nmembers + 1) * sizeof(*sd.members));
					sd.members[sd.nmembers].name = rest;
					sd.members[sd.nmembers].type = xstrdup(ty);
					sd.members[sd.nmembers].ptr = ptr;
					sd.members[sd.nmembers].array_dim = NULL;
					sd.nmembers++;
				} else {
					free(rest);
				}
				if (!nc)
					break;
				mc = nc + 1;
			}
		}

		free(ty);
		free(raw_ty);
		free(first_part);
		free(stmt);
	}

	g_structs = xrealloc(g_structs, (g_nstructs + 1) * sizeof(*g_structs));
	g_structs[g_nstructs++] = sd;
	return q;
}

static void parse_property(DescDef *dd, const char *line)
{
	/* @property (attrs...) type name; */
	const char *p = line;
	int readonly = 0, copy = 0;
	char *getter = NULL;
	while (*p && isspace((unsigned char)*p))
		p++;
	if (*p == '(') {
		const char *endp = skip_balanced(p, '(', ')');
		char *attrs = trim_ws(p + 1, (size_t)(endp - 1 - (p + 1)));
		if (strstr(attrs, "readonly"))
			readonly = 1;
		if (strstr(attrs, "copy"))
			copy = 1;
		const char *g = strstr(attrs, "getter");
		if (g) {
			const char *eq = strchr(g, '=');
			if (eq) {
				eq++;
				while (*eq && isspace((unsigned char)*eq))
					eq++;
				const char *e = eq;
				while (is_ident_char((unsigned char)*e))
					e++;
				if (e > eq)
					getter = xstrndup(eq, (size_t)(e - eq));
			}
		}
		free(attrs);
		p = endp;
	}
	while (*p && isspace((unsigned char)*p))
		p++;
	size_t len = strlen(p);
	while (len > 0 && (isspace((unsigned char)p[len - 1]) || p[len - 1] == ';'))
		len--;
	if (len == 0) {
		free(getter);
		return;
	}
	char *decl = xstrndup(p, len);
	size_t dlen = strlen(decl);
	size_t nend = dlen;
	while (dlen > 0 && is_ident_char((unsigned char)decl[dlen - 1]))
		dlen--;
	char *pname = xstrndup(decl + dlen, nend - dlen);
	char *raw_ty = trim_ws(decl, dlen);
	char *ty = NULL;
	int ptr = 0;
	normalize_type(raw_ty, &ty, &ptr);

	dd->props = xrealloc(dd->props, (dd->nprops + 1) * sizeof(*dd->props));
	dd->props[dd->nprops].name = pname;
	dd->props[dd->nprops].type = ty;
	dd->props[dd->nprops].ptr = ptr;
	dd->props[dd->nprops].readonly = readonly;
	dd->props[dd->nprops].copy = copy;
	dd->props[dd->nprops].getter = getter;
	dd->nprops++;

	free(raw_ty);
	free(decl);
}

static const char *parse_interface(const char *p, const char *header)
{
	/* p points after "@interface" */
	while (*p && isspace((unsigned char)*p))
		p++;
	const char *n0 = p;
	while (is_ident_char((unsigned char)*p))
		p++;
	char *cname = xstrndup(n0, (size_t)(p - n0));
	while (*p && isspace((unsigned char)*p))
		p++;
	if (*p == '(') {
		/* category: skip */
		free(cname);
		const char *end = strstr(p, "@end");
		return end ? end + 4 : p;
	}
	char *super = NULL;
	if (*p == ':') {
		p++;
		while (*p && isspace((unsigned char)*p))
			p++;
		const char *s0 = p;
		while (is_ident_char((unsigned char)*p))
			p++;
		super = xstrndup(s0, (size_t)(p - s0));
	}
	const char *end = strstr(p, "@end");
	if (!end) {
		free(cname);
		free(super);
		return p;
	}
	if (!wanted_descriptor(cname)) {
		free(cname);
		free(super);
		return end + 4;
	}

	DescDef dd;
	dd.name = cname;
	dd.super = super ? super : xstrdup("NSObject");
	dd.header = xstrdup(header);
	dd.props = NULL;
	dd.nprops = 0;

	const char *cur = p;
	while (cur < end) {
		if (match_kw(cur, "@property")) {
			cur += 9;
			const char *semi = memchr(cur, ';', (size_t)(end - cur));
			if (!semi)
				break;
			char *prop_text = trim_ws(cur, (size_t)(semi - cur));
			parse_property(&dd, prop_text);
			free(prop_text);
			cur = semi + 1;
			continue;
		}
		cur++;
	}

	g_descs = xrealloc(g_descs, (g_ndescs + 1) * sizeof(*g_descs));
	g_descs[g_ndescs++] = dd;
	return end + 4;
}

static void parse_method_decl(const char *proto, const char *header, const char *decl)
{
	/* "- (ret)selPart1:(type1)arg1 selPart2:(type2)arg2" or "- (ret)sel" */
	const char *p = decl;
	while (*p && isspace((unsigned char)*p))
		p++;
	if (*p != '(')
		return;
	const char *ret_end = skip_balanced(p, '(', ')');
	char *raw_ret = trim_ws(p + 1, (size_t)(ret_end - 1 - (p + 1)));
	char *ret_ty = NULL;
	int ret_ptr = 0;
	normalize_type(raw_ret, &ret_ty, &ret_ptr);
	free(raw_ret);

	StrBuf sel;
	sb_init(&sel);
	ParamDef *params = NULL;
	size_t nparams = 0;

	p = ret_end;
	while (*p) {
		while (*p && isspace((unsigned char)*p))
			p++;
		if (!*p)
			break;
		const char *s0 = p;
		while (is_ident_char((unsigned char)*p))
			p++;
		if (p == s0)
			break;
		char *part = xstrndup(s0, (size_t)(p - s0));
		while (*p && isspace((unsigned char)*p))
			p++;
		if (*p == ':') {
			sb_append(&sel, part);
			sb_append_ch(&sel, ':');
			free(part);
			p++;
			while (*p && isspace((unsigned char)*p))
				p++;
			char *pty = NULL;
			int pptr = 0;
			if (*p == '(') {
				const char *pend = skip_balanced(p, '(', ')');
				char *raw_p = trim_ws(p + 1, (size_t)(pend - 1 - (p + 1)));
				normalize_type(raw_p, &pty, &pptr);
				free(raw_p);
				p = pend;
			} else {
				pty = xstrdup("id");
			}
			while (*p && isspace((unsigned char)*p))
				p++;
			const char *a0 = p;
			while (is_ident_char((unsigned char)*p))
				p++;
			char *aname = (p > a0) ? xstrndup(a0, (size_t)(p - a0)) : xstrdup("arg");
			params = xrealloc(params, (nparams + 1) * sizeof(*params));
			params[nparams].name = aname;
			params[nparams].type = pty;
			params[nparams].ptr = pptr;
			nparams++;
		} else {
			sb_append(&sel, part);
			free(part);
			break;
		}
	}

	if (sel.len > 0) {
		g_cmds = xrealloc(g_cmds, (g_ncmds + 1) * sizeof(*g_cmds));
		g_cmds[g_ncmds].proto = xstrdup(proto);
		g_cmds[g_ncmds].selector = sel.data;
		g_cmds[g_ncmds].ret_type = ret_ty;
		g_cmds[g_ncmds].ret_ptr = ret_ptr;
		g_cmds[g_ncmds].header = xstrdup(header);
		g_cmds[g_ncmds].params = params;
		g_cmds[g_ncmds].nparams = nparams;
		g_ncmds++;
	} else {
		free(sel.data);
		free(ret_ty);
		free(params);
	}
}

static const char *parse_protocol(const char *p, const char *header)
{
	/* p points after "@protocol" */
	while (*p && isspace((unsigned char)*p))
		p++;
	const char *n0 = p;
	while (is_ident_char((unsigned char)*p))
		p++;
	char *pname = xstrndup(n0, (size_t)(p - n0));
	while (*p && isspace((unsigned char)*p))
		p++;
	/* Forward declaration "@protocol Foo;" or "@protocol Foo, Bar;" */
	if (*p == ';' || *p == ',') {
		free(pname);
		return p;
	}
	add_handle(pname, header, "protocol");
	const char *end = strstr(p, "@end");
	if (!end) {
		free(pname);
		return p;
	}
	if (!wanted_protocol(pname)) {
		free(pname);
		return end + 4;
	}

	const char *cur = p;
	/* Skip optional <SuperProtocol> list */
	if (*cur == '<')
		cur = skip_balanced(cur, '<', '>');
	while (cur < end) {
		/* Look for start of method declaration '-' at line/statement start */
		if (*cur == '-' && (cur == p || cur[-1] == '\n' || isspace((unsigned char)cur[-1]))) {
			const char *q = cur + 1;
			while (q < end && isspace((unsigned char)*q))
				q++;
			if (q < end && *q == '(') {
				const char *semi = memchr(q, ';', (size_t)(end - q));
				if (!semi)
					break;
				char *mdecl = trim_ws(q, (size_t)(semi - q));
				parse_method_decl(pname, header, mdecl);
				free(mdecl);
				cur = semi + 1;
				continue;
			}
		}
		cur++;
	}

	free(pname);
	return end + 4;
}

static void scan_header(const char *dir, const char *fname)
{
	char path[4096];
	snprintf(path, sizeof(path), "%s/%s", dir, fname);
	char *raw = read_file(path);
	char *pp = preprocess_header(raw);
	free(raw);
	char *clean = strip_annotations(pp);
	free(pp);

	const char *p = clean;
	while (*p) {
		if (strncmp(p, "#define ", 8) == 0 && (p == clean || p[-1] == '\n')) {
			p += 8;
			const char *nl = strchr(p, '\n');
			size_t len = nl ? (size_t)(nl - p) : strlen(p);
			char *line = trim_ws(p, len);
			parse_define_line(line);
			free(line);
			p += len;
			continue;
		}
		if (*p == '"') {
			p++;
			while (*p && *p != '"') {
				if (*p == '\\' && p[1])
					p++;
				p++;
			}
			if (*p == '"')
				p++;
			continue;
		}
		if (match_kw(p, "typedef")) {
			const char *q = p + 7;
			while (*q && isspace((unsigned char)*q))
				q++;
			if (match_kw(q, "NS_ENUM")) {
				q += 7;
				while (*q && isspace((unsigned char)*q))
					q++;
				p = parse_enum(q, 0, fname);
				continue;
			}
			if (match_kw(q, "NS_OPTIONS")) {
				q += 10;
				while (*q && isspace((unsigned char)*q))
					q++;
				p = parse_enum(q, 1, fname);
				continue;
			}
			if (match_kw(q, "struct")) {
				q += 6;
				p = parse_struct(q, fname);
				continue;
			}
			p += 7;
			continue;
		}
		if (strncmp(p, "@interface", 10) == 0 && !is_ident_char((unsigned char)p[10])) {
			p = parse_interface(p + 10, fname);
			continue;
		}
		if (strncmp(p, "@protocol", 9) == 0 && !is_ident_char((unsigned char)p[9])) {
			p = parse_protocol(p + 9, fname);
			continue;
		}
		p++;
	}
	free(clean);
}

/* ---- Lisp emitters ---- */

static FILE *open_out(const char *dir, const char *name, const char *summary, const char *ver, const char *bld)
{
	char path[4096];
	FILE *f;
	snprintf(path, sizeof(path), "%s/%s", dir, name);
	f = fopen(path, "wb");
	if (!f)
		die("cannot write %s", path);
	fprintf(f, ";;;; %s - %s (generated, do not edit).\n", name, summary);
	fprintf(f, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n");
	fprintf(f, ";;;;\n");
	fprintf(f, ";;;; Generated by tools/mtlgen/mtlgen.c from Apple Metal SDK headers\n");
	fprintf(f, ";;;; [MTLSDK] (macOS SDK %s, build %s).\n", ver, bld);
	fprintf(f, ";;;; Regenerate on macOS with cmake -DXSPE_REGEN=ON (target mtl_gen).\n\n");
	fprintf(f, "(in-package :isa.mtl)\n\n");
	return f;
}

static void emit_enums(const char *dir, const char *ver, const char *bld)
{
	FILE *f = open_out(dir, "enums.lisp", "Metal API enums and option bitmasks", ver, bld);
	size_t i, j;
	fprintf(f, ";; (mtl-enum \"MTLType\" width (\"MTLName\" value) ...)\n");
	fprintf(f, ";; (mtl-bitmask \"MTLOptions\" width (\"MTLBit\" value) ...)\n\n");
	for (i = 0; i < g_nenums; i++) {
		EnumDef *ed = &g_enums[i];
		fprintf(f, "(%s \"%s\" %d\n", ed->is_bitmask ? "mtl-bitmask" : "mtl-enum", ed->name, ed->width);
		for (j = 0; j < ed->nentries; j++) {
			EnumEntry *e = &ed->entries[j];
			if (ed->is_bitmask) {
				fprintf(f, "  (\"%s\" #x%" PRIx64 ")", e->name, e->val);
			} else if (e->is_signed && (int64_t)e->val < 0) {
				fprintf(f, "  (\"%s\" %" PRId64 ")", e->name, (int64_t)e->val);
			} else if (e->val > 0xFFFFFFFFULL) {
				fprintf(f, "  (\"%s\" #x%" PRIx64 ")", e->name, e->val);
			} else {
				fprintf(f, "  (\"%s\" %" PRIu64 ")", e->name, e->val);
			}
			if (j + 1 < ed->nentries)
				fputc('\n', f);
		}
		fprintf(f, ")\n\n");
	}
	fclose(f);
}

static void emit_types(const char *dir, const char *ver, const char *bld)
{
	FILE *f = open_out(dir, "types.lisp", "Metal base types and protocol handles", ver, bld);
	size_t i;
	fprintf(f, ";; (mtl-basetype \"Name\" \"C type\")\n");
	fprintf(f, ";; (mtl-handle \"MTLProtocol\" :kind \"header\")\n\n");
	fprintf(f, "(mtl-basetype \"NSInteger\" \"int64_t\")\n");
	fprintf(f, "(mtl-basetype \"NSUInteger\" \"uint64_t\")\n");
	fprintf(f, "(mtl-basetype \"BOOL\" \"int8_t\")\n");
	fprintf(f, "(mtl-basetype \"MTLGPUAddress\" \"uint64_t\")\n");
	fprintf(f, "(mtl-basetype \"MTLCoordinate2D\" \"MTLSamplePosition\")\n\n");
	for (i = 0; i < g_nhandles; i++) {
		fprintf(f, "(mtl-handle \"%s\" :%s \"%s\")\n",
			g_handles[i].name, g_handles[i].kind, g_handles[i].header);
	}
	fclose(f);
}

static void emit_structs(const char *dir, const char *ver, const char *bld)
{
	FILE *f = open_out(dir, "structs.lisp", "Metal value structs and ObjC descriptors", ver, bld);
	size_t i, j;
	fprintf(f, ";; (mtl-struct \"MTLName\" (:header \"H.h\") (\"member\" \"type\" ...) ...)\n");
	fprintf(f, ";; (mtl-descriptor \"MTLNameDescriptor\" (:header \"H.h\" :super \"Super\") (\"prop\" \"type\" ...) ...)\n\n");
	for (i = 0; i < g_nstructs; i++) {
		StructDef *sd = &g_structs[i];
		fprintf(f, "(mtl-struct \"%s\" (:header \"%s\")\n", sd->name, sd->header);
		for (j = 0; j < sd->nmembers; j++) {
			StructMember *m = &sd->members[j];
			fprintf(f, "  (\"%s\" \"%s\"", m->name, m->type);
			if (m->ptr > 0)
				fprintf(f, " :ptr %d", m->ptr);
			if (m->array_dim)
				fprintf(f, " :array (%s)", m->array_dim);
			fputc(')', f);
			if (j + 1 < sd->nmembers)
				fputc('\n', f);
		}
		fprintf(f, ")\n\n");
	}
	for (i = 0; i < g_ndescs; i++) {
		DescDef *dd = &g_descs[i];
		fprintf(f, "(mtl-descriptor \"%s\" (:header \"%s\" :super \"%s\")", dd->name, dd->header, dd->super);
		for (j = 0; j < dd->nprops; j++) {
			PropDef *pr = &dd->props[j];
			fprintf(f, "\n  (\"%s\" \"%s\"", pr->name, pr->type);
			if (pr->ptr > 0)
				fprintf(f, " :ptr %d", pr->ptr);
			if (pr->readonly)
				fprintf(f, " :readonly");
			if (pr->copy)
				fprintf(f, " :copy");
			if (pr->getter)
				fprintf(f, " :getter \"%s\"", pr->getter);
			fputc(')', f);
		}
		fprintf(f, ")\n\n");
	}
	fclose(f);
}

static void emit_cmds(const char *dir, const char *ver, const char *bld)
{
	FILE *f = open_out(dir, "cmds.lisp", "Metal protocol command selectors", ver, bld);
	size_t i, j;
	fprintf(f, ";; (mtl-command \"MTLProtocol\" \"selector:\" \"retType\" (:header \"H.h\" [:ret-ptr n]) (\"param\" \"type\" ...) ...)\n\n");
	for (i = 0; i < g_ncmds; i++) {
		CmdDef *c = &g_cmds[i];
		fprintf(f, "(mtl-command \"%s\" \"%s\" \"%s\" (:header \"%s\"",
			c->proto, c->selector, c->ret_type, c->header);
		if (c->ret_ptr > 0)
			fprintf(f, " :ret-ptr %d", c->ret_ptr);
		fputc(')', f);
		for (j = 0; j < c->nparams; j++) {
			ParamDef *pm = &c->params[j];
			fprintf(f, "\n  (\"%s\" \"%s\"", pm->name, pm->type);
			if (pm->ptr > 0)
				fprintf(f, " :ptr %d", pm->ptr);
			fputc(')', f);
		}
		fprintf(f, ")\n");
	}
	fclose(f);
}

int main(int argc, char **argv)
{
	const char *ver = "unknown";
	const char *bld = "unknown";
	const char *out_dir = NULL;
	const char *hdr_dir = NULL;
	int i;

	for (i = 1; i < argc; i++) {
		if (strcmp(argv[i], "-v") == 0 && i + 1 < argc) {
			ver = argv[++i];
		} else if (strcmp(argv[i], "-b") == 0 && i + 1 < argc) {
			bld = argv[++i];
		} else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc) {
			out_dir = argv[++i];
		} else if (argv[i][0] == '-') {
			die("unknown option: %s", argv[i]);
		} else {
			hdr_dir = argv[i];
		}
	}
	if (!out_dir || !hdr_dir)
		die("usage: mtlgen [-v VERSION] [-b BUILD] -o OUT_DIR METAL_HEADERS_DIR");

	for (i = 0; HEADERS[i]; i++)
		scan_header(hdr_dir, HEADERS[i]);

	emit_enums(out_dir, ver, bld);
	emit_types(out_dir, ver, bld);
	emit_structs(out_dir, ver, bld);
	emit_cmds(out_dir, ver, bld);
	return 0;
}

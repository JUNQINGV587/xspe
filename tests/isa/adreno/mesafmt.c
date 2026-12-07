/* SPDX-License-Identifier: GPL-3.0-or-later */
/* mesafmt: Mesa's a6xx format table and Gallium's format layouts, as Lisp forms for tests/isa/adreno/fmtjudge.lisp.

     mesafmt OUT.lisp FD6_FORMAT_TABLE.C U_FORMAT.YAML

   FD6_FORMAT_TABLE.C is src/freedreno/fdl/fd6_format_table.c: each row of its formats[] table pairs a Gallium
   format with the a6xx_format its vertex fetch, its textures and its colour targets use (FMT6_NONE: not that
   use) and one a3xx_color_swap (the VTC, _TC, _T_, VT_, V__ and FMT macros). U_FORMAT.YAML is
   src/util/format/u_format.yaml: each Gallium format's layout, colour space, block and channels (from bit 0
   up on a little-endian host: a little_endian block's channels and swizzles replace the entry's), found by
   its name or an alias. Writes,
   one per table row whose Gallium format the YAML describes:

     (mesa-fmt "PIPE" "VTX" "TEX" "RB" "SWAP" "COLORSPACE" "LAYOUT" '(W H) '(("TYPE" BITS) ...) '("SW" "SW" "SW" "SW"))

   VTX, TEX and RB without their FMT6_ prefix; TYPE a channel's letters (UN unorm, SN snorm, UP pure
   unsigned, SP pure signed, U uscaled, S sscaled, F float, H fixed, X void), SW a swizzle (X Y Z W 0 1 _).
   A table row whose format the YAML lacks is an error: the two files are of one Mesa. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAXF 1024

struct yfmt {
	char name[64], alias[2][64], layout[32], colorspace[16];
	int nalias;
	int bw, bh;
	char channels[8][16], swizzles[4][4];
	int nch, nsw;
};

static struct yfmt yf[MAXF];
static int nyf;

static char *trim(char *s)
{
	while (isspace((unsigned char)*s))
		s++;
	size_t n = strlen(s);
	while (n && isspace((unsigned char)s[n - 1]))
		s[--n] = 0;
	return s;
}

/* "[A, B, C]" into up to MAX items of SIZE bytes */
static int list(const char *s, char *items, int max, int size)
{
	const char *p = strchr(s, '[');
	int n = 0;
	if (!p)
		return -1;
	p++;
	while (*p && *p != ']') {
		while (*p == ' ' || *p == ',')
			p++;
		if (*p == ']')
			break;
		if (n == max)
			return -1;
		int k = 0;
		while (*p && *p != ',' && *p != ']' && *p != ' ') {
			if (k < size - 1)
				items[n * size + k++] = *p;
			p++;
		}
		items[n * size + k] = 0;
		n++;
	}
	return n;
}

static void read_yaml(const char *path)
{
	FILE *f = fopen(path, "r");
	char line[512];
	int sub = 0; /* 0 the entry's own keys, 1 inside little_endian, 2 inside big_endian */
	if (!f) {
		fprintf(stderr, "mesafmt: %s: cannot open\n", path);
		exit(1);
	}
	while (fgets(line, sizeof line, f)) {
		if (line[0] == '#')
			continue;
		int indent = 0;
		while (line[indent] == ' ')
			indent++;
		char *t = trim(line);
		if (!*t)
			continue;
		if (!strncmp(t, "- name:", 7)) {
			if (nyf == MAXF) {
				fprintf(stderr, "mesafmt: more than %d formats in %s\n", MAXF, path);
				exit(1);
			}
			memset(&yf[nyf], 0, sizeof yf[nyf]);
			snprintf(yf[nyf].name, sizeof yf[nyf].name, "%s", trim(t + 7));
			nyf++;
			sub = 0;
			continue;
		}
		if (!nyf)
			continue;
		struct yfmt *y = &yf[nyf - 1];
		if (indent == 2) {
			sub = !strcmp(t, "little_endian:") ? 1 : !strcmp(t, "big_endian:") ? 2 : 0;
			if (sub)
				continue;
		}
		if (sub == 2 || (indent > 2 && sub == 0))
			continue;
		if (!strncmp(t, "alias:", 6)) {
			/* the entry's other name (Y8_400_UNORM is Y8_UNORM), or a little-endian host's */
			if (y->nalias == 2) {
				fprintf(stderr, "mesafmt: %s: more than 2 aliases\n", y->name);
				exit(1);
			}
			snprintf(y->alias[y->nalias++], sizeof y->alias[0], "%s", trim(t + 6));
		} else if (!strncmp(t, "layout:", 7))
			snprintf(y->layout, sizeof y->layout, "%s", trim(t + 7));
		else if (!strncmp(t, "colorspace:", 11))
			snprintf(y->colorspace, sizeof y->colorspace, "%s", trim(t + 11));
		else if (!strncmp(t, "block:", 6)) {
			const char *w = strstr(t, "width:"), *h = strstr(t, "height:");
			if (!w || !h) {
				fprintf(stderr, "mesafmt: %s: block without width and height: %s\n", y->name, t);
				exit(1);
			}
			y->bw = atoi(w + 6);
			y->bh = atoi(h + 7);
		} else if (!strncmp(t, "channels:", 9)) {
			y->nch = list(t, &y->channels[0][0], 8, 16);
			if (y->nch < 0) {
				fprintf(stderr, "mesafmt: %s: channels not read: %s\n", y->name, t);
				exit(1);
			}
		} else if (!strncmp(t, "swizzles:", 9)) {
			y->nsw = list(t, &y->swizzles[0][0], 4, 4);
			if (y->nsw != 4) {
				fprintf(stderr, "mesafmt: %s: %d swizzles, not 4: %s\n", y->name, y->nsw, t);
				exit(1);
			}
		}
	}
	fclose(f);
}

static struct yfmt *find(const char *name)
{
	for (int i = 0; i < nyf; i++)
		if (!strcmp(yf[i].name, name))
			return &yf[i];
	for (int i = 0; i < nyf; i++)
		for (int k = 0; k < yf[i].nalias; k++)
			if (!strcmp(yf[i].alias[k], name))
				return &yf[i];
	return NULL;
}

/* the next identifier of S after its position *P, past spaces and one comma */
static int ident(const char *s, int *p, char *out, int size)
{
	int i = *p, k = 0;
	while (s[i] == ' ' || s[i] == ',')
		i++;
	if (!isalnum((unsigned char)s[i]) && s[i] != '_')
		return 0;
	while (isalnum((unsigned char)s[i]) || s[i] == '_') {
		if (k < size - 1)
			out[k++] = s[i];
		i++;
	}
	out[k] = 0;
	*p = i;
	return 1;
}

int main(int argc, char **argv)
{
	if (argc != 4) {
		fprintf(stderr, "usage: mesafmt OUT.lisp FD6_FORMAT_TABLE.C U_FORMAT.YAML\n");
		return 1;
	}
	read_yaml(argv[3]);
	FILE *t = fopen(argv[2], "r");
	FILE *out = fopen(argv[1], "w");
	if (!t || !out) {
		fprintf(stderr, "mesafmt: cannot open %s\n", !t ? argv[2] : argv[1]);
		return 1;
	}
	fprintf(out, "(in-package :isa.adreno)\n");
	char line[512];
	int in_table = 0, rows = 0;
	while (fgets(line, sizeof line, t)) {
		if (strstr(line, "static const struct fd6_format formats[")) {
			in_table = 1;
			continue;
		}
		if (!in_table)
			continue;
		if (!strncmp(line, "};", 2))
			break;
		const char *s = trim(line);
		static const char *const macros[] = {"VTC(", "_TC(", "_T_(", "VT_(", "V__(", "FMT("};
		int m = -1;
		for (int i = 0; i < 6; i++)
			if (!strncmp(s, macros[i], 4))
				m = i;
		if (m < 0)
			continue;
		char pipe[64], a[64], b[64], c[64], sw[16];
		int p = 4;
		if (!ident(s, &p, pipe, sizeof pipe) || !ident(s, &p, a, sizeof a)) {
			fprintf(stderr, "mesafmt: a table row not read: %s\n", s);
			return 1;
		}
		const char *vtx, *tex, *rb;
		if (m == 5) {
			if (!ident(s, &p, b, sizeof b) || !ident(s, &p, c, sizeof c) || !ident(s, &p, sw, sizeof sw)) {
				fprintf(stderr, "mesafmt: a FMT row not read: %s\n", s);
				return 1;
			}
			vtx = a, tex = b, rb = c;
		} else {
			if (!ident(s, &p, sw, sizeof sw)) {
				fprintf(stderr, "mesafmt: a table row's swap not read: %s\n", s);
				return 1;
			}
			/* VTC vertex texture colour, _TC texture colour, _T_ texture, VT_ vertex texture, V__ vertex */
			vtx = (m == 0 || m == 3 || m == 4) ? a : "NONE";
			tex = (m == 0 || m == 1 || m == 2 || m == 3) ? a : "NONE";
			rb = (m == 0 || m == 1) ? a : "NONE";
		}
		struct yfmt *y = find(pipe);
		if (!y) {
			fprintf(stderr, "mesafmt: the table's %s is not in %s\n", pipe, argv[3]);
			return 1;
		}
		fprintf(out, "(mesa-fmt \"%s\" \"%s\" \"%s\" \"%s\" \"%s\" \"%s\" \"%s\" '(%d %d) '(", pipe, vtx, tex, rb, sw,
			y->colorspace, y->layout, y->bw, y->bh);
		for (int i = 0; i < y->nch; i++) {
			const char *ch = y->channels[i];
			int k = 0;
			while (isalpha((unsigned char)ch[k]))
				k++;
			fprintf(out, "%s(\"%.*s\" %d)", i ? " " : "", k, ch, atoi(ch + k));
		}
		fprintf(out, ") '(");
		for (int i = 0; i < 4; i++)
			fprintf(out, "%s\"%s\"", i ? " " : "", y->nsw == 4 ? y->swizzles[i] : "_");
		fprintf(out, "))\n");
		rows++;
	}
	fclose(t);
	if (fclose(out) || !rows) {
		fprintf(stderr, "mesafmt: %d rows written from %s\n", rows, argv[2]);
		return 1;
	}
	return 0;
}

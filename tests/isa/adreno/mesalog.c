/* SPDX-License-Identifier: GPL-3.0-or-later */
/* mesalog: what Mesa's reference decodes say, as Lisp forms for tests/isa/adreno/mesa.lisp.

     mesalog OUT.lisp LOG...

   Each LOG is one of Mesa's src/freedreno/tests/reference/*.log: cffdump's decode of a recorded command
   stream, with the ir3 disassembly of the shaders it loads. Writes, in the logs' order:

     (mesa-log "name")                  a log begins
     (mesa-ir3 #xHI #xLO "text")        a shader word and what the disassembler printed after it
     (mesa-write #xOFF "NAME")          cffdump named the register at OFF ("write NAME (off)")
     (mesa-op #xOP "NAME" N)            cffdump named a packet's opcode ("opcode: NAME (op) (N dwords)")
     (mesa-pkt7 #xW "NAME")             the PKT7 header of that packet: the first dword line after it whose
                                        first word is a type-7 header of that opcode and N - 1 dwords
     (mesa-pkt4 #xW "NAME")             the PKT4 header of a group of writes: the first dword line after the
                                        group's first write whose first word is a type-4 header of its offset

   Only what cffdump printed decides which dword is a header; the test then reads each header itself. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static FILE *out;

static void str(const char *s, size_t n)
{
	fputc('"', out);
	for (size_t i = 0; i < n; i++) {
		if (s[i] == '"' || s[i] == '\\')
			fputc('\\', out);
		fputc(s[i], out);
	}
	fputc('"', out);
}

static const char *skip_ws(const char *p)
{
	while (*p == ' ' || *p == '\t')
		p++;
	return p;
}

static int hexn(const char *p, int n, unsigned long *v)
{
	char buf[24];
	char *end;
	if (n > 20)
		return 0;
	for (int i = 0; i < n; i++)
		if (!isxdigit((unsigned char)p[i]))
			return 0;
	memcpy(buf, p, (size_t)n);
	buf[n] = 0;
	*v = strtoul(buf, &end, 16);
	return 1;
}

int main(int argc, char **argv)
{
	char line[8192];
	if (argc < 3) {
		fprintf(stderr, "usage: mesalog OUT.lisp LOG...\n");
		return 2;
	}
	out = fopen(argv[1], "wb");
	if (!out) {
		fprintf(stderr, "mesalog: cannot write %s\n", argv[1]);
		return 1;
	}
	fprintf(out, ";;;; what Mesa's reference decodes say (tests/isa/adreno/mesalog.c): generated, do not edit\n\n(in-package :isa.adreno)\n\n");
	for (int a = 2; a < argc; a++) {
		FILE *f = fopen(argv[a], "rb");
		const char *base = strrchr(argv[a], '/');
		/* the pending packet: an opcode line, or a group of writes, waiting for its header's dword line */
		unsigned long op = 0, ndw = 0, off = 0;
		char opname[128] = "", wname[256] = "";
		int have_op = 0, have_write = 0, last_write = 0;
		if (!f) {
			fprintf(stderr, "mesalog: cannot read %s\n", argv[a]);
			return 1;
		}
		fprintf(out, "(mesa-log ");
		base = base ? base + 1 : argv[a];
		str(base, strlen(base));
		fprintf(out, ")\n");
		while (fgets(line, sizeof line, f)) {
			const char *p = skip_ws(line);
			size_t n = strlen(line);
			unsigned long v1, v2;
			while (n && (line[n - 1] == '\n' || line[n - 1] == '\r'))
				line[--n] = 0;
			/* :2:0000:0000[42bc080bx_00080009x] text */
			if (p[0] == ':' && isdigit((unsigned char)p[1]) && p[2] == ':' && p[7] == ':' && p[12] == '[' &&
			    hexn(p + 13, 8, &v1) && p[21] == 'x' && p[22] == '_' && hexn(p + 23, 8, &v2) && p[31] == 'x' &&
			    p[32] == ']') {
				const char *t = skip_ws(p + 33), *e = t;
				/* a branch target's label ("l170:", "fxn2:") is a line of its own: the word comes again on
				   the next line with its text */
				while (isalnum((unsigned char)*e))
					e++;
				if (*e == ':' && e[1] == 0 && e > t)
					continue;
				fprintf(out, "(mesa-ir3 #x%08lx #x%08lx ", v1, v2);
				str(t, strlen(t));
				fprintf(out, ")\n");
				last_write = 0;
				continue;
			}
			/* write NAME (off) */
			if (!strncmp(p, "write ", 6)) {
				const char *nm = p + 6, *sp = strchr(nm, ' ');
				if (sp && sp[1] == '(' && strchr(sp, ')')) {
					unsigned long o = strtoul(sp + 2, NULL, 16);
					fprintf(out, "(mesa-write #x%lx ", o);
					str(nm, (size_t)(sp - nm));
					fprintf(out, ")\n");
					if (!last_write) {
						have_write = 1;
						off = o;
						snprintf(wname, sizeof wname, "%.*s", (int)(sp - nm), nm);
					}
					last_write = 1;
				}
				continue;
			}
			/* opcode: NAME (op) (N dwords) */
			if (!strncmp(p, "opcode: ", 8)) {
				const char *nm = p + 8, *sp = strchr(nm, ' ');
				if (sp && sp[1] == '(') {
					char *q;
					op = strtoul(sp + 2, &q, 16);
					if (*q == ')' && q[1] == ' ' && q[2] == '(') {
						ndw = strtoul(q + 3, NULL, 10);
						snprintf(opname, sizeof opname, "%.*s", (int)(sp - nm), nm);
						have_op = 1;
						have_write = 0;
						fprintf(out, "(mesa-op #x%lx ", op);
						str(nm, (size_t)(sp - nm));
						fprintf(out, " %lu)\n", ndw);
					}
				}
				last_write = 0;
				continue;
			}
			/* 0000000001058000:		0000: 70460001 00000031 */
			if (hexn(p, 16, &v1) && p[16] == ':') {
				const char *q = skip_ws(p + 17);
				unsigned long w;
				last_write = 0;
				if (!(hexn(q, 4, &v1) && q[4] == ':'))
					continue;
				q = skip_ws(q + 5);
				if (!hexn(q, 8, &w))
					continue;
				if (have_op && (w >> 28) == 7 && ((w >> 16) & 0x7f) == op && (w & 0x3fff) + 1 == ndw) {
					fprintf(out, "(mesa-pkt7 #x%08lx ", w);
					str(opname, strlen(opname));
					fprintf(out, ")\n");
					have_op = 0;
				} else if (have_write && (w >> 28) == 4 && ((w >> 8) & 0x7ffff) == off) {
					fprintf(out, "(mesa-pkt4 #x%08lx ", w);
					str(wname, strlen(wname));
					fprintf(out, ")\n");
					have_write = 0;
				}
				continue;
			}
		}
		fclose(f);
	}
	if (fclose(out)) {
		fprintf(stderr, "mesalog: cannot write %s\n", argv[1]);
		return 1;
	}
	return 0;
}

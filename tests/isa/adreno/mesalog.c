/* SPDX-License-Identifier: GPL-3.0-or-later */
/* mesalog: what Mesa's reference decodes say, as Lisp forms for tests/isa/adreno/mesa.lisp.

     mesalog OUT.lisp LOG...

   Each LOG is one of Mesa's src/freedreno/tests/reference/<name>.log: cffdump's decode of a recorded command
   stream, with the ir3 disassembly of the shaders it loads. Writes, in the logs' order:

     (mesa-log "name")                  a log begins
     (mesa-ir3 #xHI #xLO "text")        a shader word and what the disassembler printed after it
     (mesa-write #xOFF "NAME")          cffdump named the register at OFF ("write NAME (off)")
     (mesa-op #xOP "NAME" N)            cffdump named a packet's opcode ("opcode: NAME (op) (N dwords)")
     (mesa-pkt7 #xW "NAME")             the PKT7 header of that packet: the first dword line after it whose
                                        first word is a type-7 header of that opcode and N - 1 dwords
     (mesa-pkt4 #xW "NAME")             the PKT4 header of a group of writes: the first dword line after the
                                        group's first write whose first word is a type-4 header of its offset
     (mesa-pkt4-regs #xW '(#xV ...) '(("NAME" "text") ...))   that PKT4's payload (all its dwords, the rows
                                        of zeros cffdump leaves out as "*" put back) and the decode
                                        cffdump printed under the group's write line for each register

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

/* a group of writes' decodes ("NAME: text" under "write NAME (off)"), and the PKT4 being read: its dwords
   (cffdump prints 8 a line, and "*" for the rows of zeros it leaves out), how many it has */
static char dec[256][2][1024];
static int ndec;
static unsigned long pw[1024];
static int npw, want, star;

static void emit_pkt4(void)
{
	/* cffdump's "*" stands for rows of 8 zero dwords it left out (cffdec.c's dump_hex) */
	if (star)
		while (npw < want)
			pw[npw++] = 0;
	if (npw == want) {
		fprintf(out, "(mesa-pkt4-regs #x%08lx '(", pw[0]);
		for (int r = 1; r < npw; r++)
			fprintf(out, "%s#x%lx", r > 1 ? " " : "", pw[r]);
		fprintf(out, ") '(");
		for (int r = 0; r < ndec; r++) {
			fprintf(out, "%s(", r ? " " : "");
			str(dec[r][0], strlen(dec[r][0]));
			fputc(' ', out);
			str(dec[r][1], strlen(dec[r][1]));
			fputc(')', out);
		}
		fprintf(out, "))\n");
	}
	want = 0;
	star = 0;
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
		int in_group = 0;
		unsigned long next_off = 0;
		ndec = npw = want = star = 0;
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
			/* the dwords after a PKT4 header's line: "ADDR: 0020: w w w", or "*" for rows of zeros left out;
			   any other line ends the packet */
			if (want) {
				const char *q = p;
				unsigned long a, o;
				if (q[0] == '*' && q[1] == 0) {
					star = 1;
					continue;
				}
				if (hexn(q, 16, &a) && q[16] == ':') {
					const char *r = skip_ws(q + 17);
					if (hexn(r, 4, &o) && r[4] == ':' && (o == next_off || (star && o > next_off))) {
						while (next_off < o && npw < want) {
							pw[npw++] = 0;
							next_off += 4;
						}
						star = 0;
						r = skip_ws(r + 5);
						while (npw < want && hexn(r, 8, &a)) {
							pw[npw++] = a;
							next_off += 4;
							r = skip_ws(r + 8);
						}
						if (npw == want)
							emit_pkt4();
						continue;
					}
				}
				emit_pkt4();
			}
			/* NAME: text, a register's decode under its group's write line */
			if (in_group && strncmp(p, "write ", 6) && strncmp(p, "opcode: ", 8)) {
				const char *c = strchr(p, ':');
				const char *sp = strchr(p, ' ');
				if (c && c[1] == ' ' && (!sp || sp > c) && c > p && ndec < 256 && !(hexn(p, 16, &v1) && p[16] == ':')) {
					snprintf(dec[ndec][0], sizeof dec[ndec][0], "%.*s", (int)(c - p), p);
					snprintf(dec[ndec][1], sizeof dec[ndec][1], "%s", c + 2);
					ndec++;
					continue;
				}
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
						ndec = 0;
					}
					last_write = 1;
					in_group = 1;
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
				in_group = 0;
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
					/* this line and those after it hold the payload: read them as above */
					want = (int)(w & 0x7f) + 1;
					npw = star = 0;
					next_off = 0;
					while (npw < want && hexn(q, 8, &w)) {
						pw[npw++] = w;
						next_off += 4;
						q = skip_ws(q + 8);
					}
					if (npw == want)
						emit_pkt4();
				}
				in_group = 0;
				continue;
			}
		}
		if (want)
			emit_pkt4();
		fclose(f);
	}
	if (fclose(out)) {
		fprintf(stderr, "mesalog: cannot write %s\n", argv[1]);
		return 1;
	}
	return 0;
}

/* SPDX-License-Identifier: GPL-3.0-or-later
   Copyright 2026 the ScarletNX contributors */
/* opusgen: the tables of the Opus decoder for xspe, src/lib/opus/gen/silktab.lisp and celttab.lisp, read from
   the source of Appendix A of RFC 6716 ([RFC6716] in docs/refs.md) and committed. A build reads the committed
   files. With -DXSPE_OPUS_VECTORS=ON, cmake/opus.cmake extracts the source as A.1 says, the target opus_gen writes
   the files again, and the tests opus_gen_regen and opus_gen_regen_celt require them to be identical.

   Each table of the list below is a C array of numbers in a file of the source: its initializer, with the
   comments taken away, is the values in order (nested braces flatten, row by row). The file puts the tables of
   one element type in one array (*SILK-U8*, *SILK-S8*, *SILK-S16*), with a constant for the offset of each
   table, so that a function that takes a table has one form for each element type. It copies the copyright
   notice of the first source file (the Simplified BSD License of the RFC's code components) into its header.
   Without --celt it writes SILK's tables (from SRCDIR/silk), with --celt CELT's (from SRCDIR/celt).

   Usage: opusgen [--celt] --out OUT.lisp SRCDIR
   The output is only rewritten when it changes. */
#include <ctype.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { U8, S8, S16, NTYPES };

struct table {
	const char *file; /* in SRCDIR/silk or SRCDIR/celt */
	const char *name; /* the C name */
	int type;
};

/* the tables of the SILK decoder (decode_indices.c, decode_pulses.c, shell_coder.c, code_signs.c, dec_API.c,
   decode_pitch.c, NLSF_decode.c, NLSF_unpack.c, decode_parameters.c, stereo_decode_pred.c, decoder_set_fs.c),
   in the order of RFC 6716's Tables 4 to 53 where it has them */
static const struct table silk_tables[] = {
	{"tables_other.c", "silk_LBRR_flags_2_iCDF", U8},
	{"tables_other.c", "silk_LBRR_flags_3_iCDF", U8},
	{"tables_other.c", "silk_stereo_pred_joint_iCDF", U8},
	{"tables_other.c", "silk_uniform3_iCDF", U8},
	{"tables_other.c", "silk_uniform4_iCDF", U8},
	{"tables_other.c", "silk_uniform5_iCDF", U8},
	{"tables_other.c", "silk_uniform6_iCDF", U8},
	{"tables_other.c", "silk_uniform8_iCDF", U8},
	{"tables_other.c", "silk_stereo_only_code_mid_iCDF", U8},
	{"tables_other.c", "silk_type_offset_VAD_iCDF", U8},
	{"tables_other.c", "silk_type_offset_no_VAD_iCDF", U8},
	{"tables_gain.c", "silk_gain_iCDF", U8},
	{"tables_gain.c", "silk_delta_gain_iCDF", U8},
	{"tables_NLSF_CB_NB_MB.c", "silk_NLSF_CB1_iCDF_NB_MB", U8},
	{"tables_NLSF_CB_WB.c", "silk_NLSF_CB1_iCDF_WB", U8},
	{"tables_NLSF_CB_NB_MB.c", "silk_NLSF_CB2_SELECT_NB_MB", U8},
	{"tables_NLSF_CB_WB.c", "silk_NLSF_CB2_SELECT_WB", U8},
	{"tables_NLSF_CB_NB_MB.c", "silk_NLSF_CB2_iCDF_NB_MB", U8},
	{"tables_NLSF_CB_WB.c", "silk_NLSF_CB2_iCDF_WB", U8},
	{"tables_other.c", "silk_NLSF_EXT_iCDF", U8},
	{"tables_NLSF_CB_NB_MB.c", "silk_NLSF_CB1_NB_MB_Q8", U8},
	{"tables_NLSF_CB_WB.c", "silk_NLSF_CB1_WB_Q8", U8},
	{"tables_NLSF_CB_NB_MB.c", "silk_NLSF_PRED_NB_MB_Q8", U8},
	{"tables_NLSF_CB_WB.c", "silk_NLSF_PRED_WB_Q8", U8},
	{"tables_other.c", "silk_NLSF_interpolation_factor_iCDF", U8},
	{"tables_pitch_lag.c", "silk_pitch_lag_iCDF", U8},
	{"tables_pitch_lag.c", "silk_pitch_delta_iCDF", U8},
	{"tables_pitch_lag.c", "silk_pitch_contour_iCDF", U8},
	{"tables_pitch_lag.c", "silk_pitch_contour_NB_iCDF", U8},
	{"tables_pitch_lag.c", "silk_pitch_contour_10_ms_iCDF", U8},
	{"tables_pitch_lag.c", "silk_pitch_contour_10_ms_NB_iCDF", U8},
	{"tables_LTP.c", "silk_LTP_per_index_iCDF", U8},
	{"tables_LTP.c", "silk_LTP_gain_iCDF_0", U8},
	{"tables_LTP.c", "silk_LTP_gain_iCDF_1", U8},
	{"tables_LTP.c", "silk_LTP_gain_iCDF_2", U8},
	{"tables_other.c", "silk_LTPscale_iCDF", U8},
	{"tables_pulses_per_block.c", "silk_rate_levels_iCDF", U8},
	{"tables_pulses_per_block.c", "silk_pulses_per_block_iCDF", U8},
	{"tables_pulses_per_block.c", "silk_shell_code_table0", U8},
	{"tables_pulses_per_block.c", "silk_shell_code_table1", U8},
	{"tables_pulses_per_block.c", "silk_shell_code_table2", U8},
	{"tables_pulses_per_block.c", "silk_shell_code_table3", U8},
	{"tables_pulses_per_block.c", "silk_shell_code_table_offsets", U8},
	{"tables_other.c", "silk_lsb_iCDF", U8},
	{"tables_pulses_per_block.c", "silk_sign_iCDF", U8},
	{"tables_LTP.c", "silk_LTP_gain_vq_0", S8},
	{"tables_LTP.c", "silk_LTP_gain_vq_1", S8},
	{"tables_LTP.c", "silk_LTP_gain_vq_2", S8},
	{"pitch_est_tables.c", "silk_CB_lags_stage2", S8},
	{"pitch_est_tables.c", "silk_CB_lags_stage3", S8},
	{"pitch_est_tables.c", "silk_CB_lags_stage2_10_ms", S8},
	{"pitch_est_tables.c", "silk_CB_lags_stage3_10_ms", S8},
	{"tables_other.c", "silk_stereo_pred_quant_Q13", S16},
	{"tables_NLSF_CB_NB_MB.c", "silk_NLSF_DELTA_MIN_NB_MB_Q15", S16},
	{"tables_NLSF_CB_WB.c", "silk_NLSF_DELTA_MIN_WB_Q15", S16},
	{"tables_other.c", "silk_LTPScales_table_Q14", S16},
	/* the parameters and the synthesis (NLSF2A.c), and the resampler (resampler_rom.c) */
	{"table_LSF_cos.c", "silk_LSFCosTab_FIX_Q12", S16},
	{"resampler_rom.c", "silk_resampler_up2_hq_0", S16},
	{"resampler_rom.c", "silk_resampler_up2_hq_1", S16},
	{"resampler_rom.c", "silk_Resampler_3_4_COEFS", S16},
	{"resampler_rom.c", "silk_Resampler_2_3_COEFS", S16},
	{"resampler_rom.c", "silk_Resampler_1_2_COEFS", S16},
	{"resampler_rom.c", "silk_resampler_frac_FIR_12", S16},
};

/* the tables of the CELT decoder: the mode of 48 kHz with 960-sample frames (static_modes_fixed.h, modes.c), the
   energy (quant_bands.c), the allocation (rate.c), the symbols of a frame (celt.c), and the synthesis (the window,
   the FFT and the MDCT). Where a file has a fixed-point and a floating-point form of a table, the fixed-point form
   comes first */
static const struct table celt_tables[] = {
	{"rate.c", "LOG2_FRAC_TABLE", U8},
	{"quant_bands.c", "e_prob_model", U8},
	{"quant_bands.c", "small_energy_icdf", U8},
	{"modes.c", "band_allocation", U8},
	{"static_modes_fixed.h", "cache_bits50", U8},
	{"static_modes_fixed.h", "cache_caps50", U8},
	{"celt.c", "trim_icdf", U8},
	{"celt.c", "spread_icdf", U8},
	{"celt.c", "tapset_icdf", U8},
	{"quant_bands.c", "eMeans", S8},
	{"celt.c", "tf_select_table", S8},
	{"modes.c", "eband5ms", S16},
	{"quant_bands.c", "pred_coef", S16},
	{"quant_bands.c", "beta_coef", S16},
	{"static_modes_fixed.h", "logN400", S16},
	{"static_modes_fixed.h", "cache_index50", S16},
	{"static_modes_fixed.h", "window120", S16},
	{"static_modes_fixed.h", "fft_twiddles48000_960", S16},
	{"static_modes_fixed.h", "fft_bitrev480", S16},
	{"static_modes_fixed.h", "fft_bitrev240", S16},
	{"static_modes_fixed.h", "fft_bitrev120", S16},
	{"static_modes_fixed.h", "fft_bitrev60", S16},
	{"static_modes_fixed.h", "mdct_twiddles960", S16},
};

static const char *const type_lisp[NTYPES] = {"(unsigned-byte 8)", "(signed-byte 8)", "(signed-byte 16)"};
static const char *const type_suffix[NTYPES] = {"u8", "s8", "s16"};
static const long type_lo[NTYPES] = {0, -128, -32768}, type_hi[NTYPES] = {255, 127, 32767};

static void die(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	fputs("opusgen: ", stderr);
	vfprintf(stderr, fmt, ap);
	fputc('\n', stderr);
	va_end(ap);
	exit(1);
}

/* a growing string */
struct buf {
	char *p;
	size_t n, cap;
};

static void put(struct buf *b, const char *s, size_t n)
{
	if (b->n + n + 1 > b->cap) {
		b->cap = (b->n + n + 1) * 2;
		b->p = realloc(b->p, b->cap);
		if (!b->p)
			die("out of memory");
	}
	memcpy(b->p + b->n, s, n);
	b->n += n;
	b->p[b->n] = 0;
}

static void putf(struct buf *b, const char *fmt, ...)
{
	char tmp[512];
	va_list ap;
	va_start(ap, fmt);
	int n = vsnprintf(tmp, sizeof tmp, fmt, ap);
	va_end(ap);
	if (n < 0 || (size_t)n >= sizeof tmp)
		die("a line is too long");
	put(b, tmp, (size_t)n);
}

static char *read_file(const char *path)
{
	FILE *f = fopen(path, "rb");
	if (!f)
		die("cannot read %s", path);
	struct buf b = {0};
	char tmp[4096];
	size_t n;
	while ((n = fread(tmp, 1, sizeof tmp, f)) > 0)
		put(&b, tmp, n);
	fclose(f);
	if (!b.p)
		put(&b, "", 0);
	return b.p;
}

/* the text of PATH with each comment replaced by a space */
static char *read_code(const char *path)
{
	char *s = read_file(path), *o = s;
	for (char *p = s; *p;) {
		if (p[0] == '/' && p[1] == '*') {
			char *e = strstr(p + 2, "*/");
			if (!e)
				die("%s: a comment does not end", path);
			p = e + 2;
			*o++ = ' ';
		} else if (p[0] == '/' && p[1] == '/') {
			while (*p && *p != '\n')
				p++;
		} else
			*o++ = *p++;
	}
	*o = 0;
	return s;
}

/* the values of the table NAME in the code S: appended to V, their count returned */
static size_t table_values(const char *s, const char *name, const char *file, int type, struct buf *v)
{
	size_t len = strlen(name);
	const char *p = s;
	for (;;) {
		p = strstr(p, name);
		if (!p)
			die("%s: no table %s", file, name);
		if ((p == s || !(isalnum((unsigned char)p[-1]) || p[-1] == '_')) &&
		    !(isalnum((unsigned char)p[len]) || p[len] == '_'))
			break;
		p += len;
	}
	const char *eq = strchr(p, '='), *open = eq ? strchr(eq, '{') : NULL;
	if (!open || strchr(p, ';') < open)
		die("%s: %s has no initializer", file, name);
	size_t count = 0;
	int depth = 0;
	for (const char *q = open; *q; q++) {
		if (*q == '{')
			depth++;
		else if (*q == '}') {
			if (--depth == 0)
				return count;
		} else if (*q == '-' || isdigit((unsigned char)*q)) {
			/* a value is an integer, or a sum and difference of integers (39083 - 65536) */
			long x = 0;
			int sign = 1;
			const char *end = q;
			for (;;) {
				char *e;
				long t = strtol(end, &e, 10);
				if (e == end)
					die("%s: %s: a lone '-'", file, name);
				while (*e == 'u' || *e == 'U' || *e == 'l' || *e == 'L')
					e++;
				if (isalpha((unsigned char)*e) || *e == '_' || *e == '.')
					die("%s: %s: a value that is not an integer", file, name);
				x += sign * t;
				const char *n = e;
				while (*n == ' ' || *n == '\t')
					n++;
				end = e;
				if ((*n != '-' && *n != '+') || !(isdigit((unsigned char)n[1]) || n[1] == ' '))
					break;
				sign = *n == '-' ? -1 : 1;
				end = n + 1;
				while (*end == ' ' || *end == '\t')
					end++;
			}
			if (x < type_lo[type] || x > type_hi[type])
				die("%s: %s: %ld does not fit %s", file, name, x, type_lisp[type]);
			putf(v, "%s%ld", count % 16 ? " " : (count ? "\n    " : "    "), x);
			count++;
			q = end - 1;
		} else if (isalpha((unsigned char)*q) || *q == '_')
			die("%s: %s: a value that is not a number", file, name);
	}
	die("%s: %s: the initializer does not end", file, name);
	return 0;
}

/* silk_NLSF_CB1_iCDF_NB_MB -> silk-nlsf-cb1-icdf-nb-mb, eMeans -> emeans */
static void lisp_name(char *out, size_t size, const char *c)
{
	size_t i = 0;
	for (; c[i] && i + 1 < size; i++)
		out[i] = c[i] == '_' ? '-' : (char)tolower((unsigned char)c[i]);
	out[i] = 0;
}

int main(int argc, char **argv)
{
	const char *out = NULL, *src = NULL;
	int celt = 0;
	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--celt"))
			celt = 1;
		else if (!strcmp(argv[i], "--out") && i + 1 < argc)
			out = argv[++i];
		else if (argv[i][0] != '-' && !src)
			src = argv[i];
		else
			die("usage: opusgen [--celt] --out OUT.lisp SRCDIR");
	}
	if (!out || !src)
		die("usage: opusgen [--celt] --out OUT.lisp SRCDIR");

	const struct table *tables = celt ? celt_tables : silk_tables;
	size_t ntables = celt ? sizeof celt_tables / sizeof celt_tables[0] : sizeof silk_tables / sizeof silk_tables[0];
	const char *dir = celt ? "celt" : "silk";
	struct buf o = {0};
	if (celt)
		putf(&o, ";;;; celttab.lisp - CELT's tables, generated by tools/opusgen from RFC 6716's Appendix A.\n");
	else
		putf(&o, ";;;; silktab.lisp - SILK's tables, generated by tools/opusgen from RFC 6716's Appendix A.\n");
	putf(&o, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
	putf(&o, ";;;; Do not edit: tools/opusgen writes this file from the files of %s/ in the source of\n", dir);
	putf(&o, ";;;; [RFC6716] Appendix A (the target opus_gen, cmake/opus.cmake). Each table's values are\n");
	putf(&o, ";;;; those of its initializer, row by row. The tables of one element type are one array, and\n");
	putf(&o, ";;;; each table is a constant: its offset in that array.\n;;;;\n");
	putf(&o, ";;;; The tables come from a code component of RFC 6716, with this notice:\n;;;;\n");
	{
		char path[4096];
		snprintf(path, sizeof path, "%s/%s/%s", src, dir, tables[0].file);
		/* the notice: from the first comment to the end of the one with the license (SILK has one comment, CELT
		   a comment with the copyright and one with the license), without the comment marks and the lines of
		   stars */
		char *s = read_file(path), *a = strstr(s, "/*"), *lic = a ? strstr(a, "Redistribution") : NULL,
		     *e = lic ? strstr(lic, "*/") : NULL;
		if (!a || !e)
			die("%s: no notice", path);
		for (char *p = a; p <= e;) {
			char *n = strchr(p, '\n');
			if (!n)
				break;
			char *t = p, *end = n;
			int mark = 0;
			if (!strncmp(t, "/*", 2)) {
				t += 2;
				mark = 1;
				if (*t == ' ')
					t++;
			}
			char *close = strstr(t, "*/");
			if (close && close < end) {
				end = close;
				mark = 1;
				while (end > t && end[-1] == ' ')
					end--;
			}
			if (strncmp(t, "****", 4) && !(mark && end == t)) {
				put(&o, ";;;;", 4);
				if (end > t)
					put(&o, " ", 1);
				put(&o, t, (size_t)(end - t));
				put(&o, "\n", 1);
			}
			p = n + 1;
		}
		free(s);
	}
	putf(&o, "\n(in-package :lib.opus)\n");

	for (int t = 0; t < NTYPES; t++) {
		struct buf v = {0};
		put(&v, "", 0);
		size_t at = 0;
		putf(&o, "\n");
		for (size_t i = 0; i < ntables; i++) {
			if (tables[i].type != t)
				continue;
			char path[4096], name[128];
			snprintf(path, sizeof path, "%s/%s/%s", src, dir, tables[i].file);
			char *s = read_code(path);
			if (v.n)
				put(&v, "\n", 1);
			size_t n = table_values(s, tables[i].name, tables[i].file, t, &v);
			free(s);
			lisp_name(name, sizeof name, tables[i].name);
			/* CELT's C names have no prefix of their own: celt-NAME */
			putf(&o, "(defconstant %s%s %zu) ; %s, %zu values (%s)\n", celt ? "celt-" : "", name, at,
			     tables[i].name, n, tables[i].file);
			at += n;
		}
		if (!at)
			continue;
		putf(&o, "(declaim (type (simple-array %s (%zu)) *%s-%s*))\n", type_lisp[t], at, dir, type_suffix[t]);
		putf(&o, "(defparameter *%s-%s*\n  (make-array %zu :element-type '%s :initial-contents\n   '(\n",
		     dir, type_suffix[t], at, type_lisp[t]);
		put(&o, v.p, v.n);
		putf(&o, ")))\n");
		free(v.p);
	}

	/* only rewrite a file that changes */
	FILE *f = fopen(out, "rb");
	if (f) {
		fclose(f);
		char *old = read_file(out);
		int same = !strcmp(old, o.p);
		free(old);
		if (same)
			return 0;
	}
	f = fopen(out, "wb");
	if (!f || fwrite(o.p, 1, o.n, f) != o.n || fclose(f))
		die("cannot write %s", out);
	return 0;
}

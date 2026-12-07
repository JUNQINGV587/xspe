/* SPDX-License-Identifier: GPL-3.0-or-later */
/* xml10.c: gcngen --family gfx10 --xml, RDNA's families and opcode tables from AMD's machine-readable ISA spec.
     gcngen --xml ISA.XML --sha256 HEX --family gfx10 --model rdna1|rdna2 -o DIR
   ISA.XML is amdgpu_isa_rdna1.xml or amdgpu_isa_rdna2.xml of AMD's "Machine-Readable GPU ISA Specification"
   (AMD_GPU_MR_ISA_XML_2026_08_06.zip on GPUOpen, MIT licence; docs/refs.md [AMDMRISA]). Its <Encoding>s give each
   microcode format's fields (name, bit offset, width; a split field in two ranges) and the bits that identify it;
   its <Instruction>s give each instruction's opcode in each encoding. Two files come out:
     DIR/fmt-MODEL.lisp  (defrdnafmt vop2 32 "0 op:6 vdst:8 vsrc1:8 src0:9" :section "13.3.1") for every family
                         src/isa/rdna/defrdna.lisp knows, and (defrdnavop3 vop2 #x100) where every instruction of a
                         one-dword vector family has a VOP3 form at one offset from its own opcode
     DIR/MODEL.lisp      (defrdnaenc v_add_nc_u32 vop2 37): every instruction in its own family, its VOP3 form left
                         to the offset (as the guide's tables do)
   The families keep the guide's field names (k_names: CLAMP is clmp, OP_SEL opsel ...), the bits the identifiers
   fix written 0 and 1 (the ENCODING field, FLAT's SEG), a bit no field holds '.', a field in two ranges its low
   part op and its high part op-hi. Errors stop the generator, naming the value: an encoding a family needs and the
   XML lacks, a field with no name in k_names, two opcodes for one name in one family, a VOP3 offset that differs
   between two instructions of a family. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "gfx10.h"

#define MAXF 48
typedef struct { char name[32]; int off[2], width[2], nr; } XField;
typedef struct {
    char name[48];
    int bits;
    char mask[256], ident[256]; /* MSB first, as the XML writes them */
    XField f[MAXF];
    int nf;
} XEnc;
typedef struct { char enc[48]; int op; } XIEnc;
typedef struct { char name[48]; XIEnc e[16]; int ne; } XInsn;

static XEnc encs[96];
static int nencs;
static XInsn insns[2048];
static int ninsns;
static char arch[64], release[32], schema[32], licence[32];

/* the families of src/isa/rdna (defrdna.lisp, decode.lisp): the XML's encoding, our name, the guide's section, and
   for the extension dwords (DPP, SDWA) the 32 bits of the encoding that are theirs */
typedef struct { const char *xml, *fam, *section; int ext_lo; } Family;
static const Family k_families[] = {
    {"ENC_SOP2", "sop2", "13.1.1", -1},          {"ENC_SOPK", "sopk", "13.1.2", -1},
    {"ENC_SOP1", "sop1", "13.1.3", -1},          {"ENC_SOPC", "sopc", "13.1.4", -1},
    {"ENC_SOPP", "sopp", "13.1.5", -1},          {"ENC_SMEM", "smem", "13.2.1", -1},
    {"ENC_VOP2", "vop2", "13.3.1", -1},          {"ENC_VOP1", "vop1", "13.3.2", -1},
    {"ENC_VOPC", "vopc", "13.3.3", -1},          {"ENC_VOP3", "vop3a", "13.3.4", -1},
    {"VOP3_SDST_ENC", "vop3b", "13.3.5", -1},    {"ENC_VOP3P", "vop3p", "13.3.6", -1},
    {"VOP2_VOP_SDWA", "sdwa", "13.3.7", 32},     {"VOPC_VOP_SDWA_SDST_ENC", "sdwab", "13.3.8", 32},
    {"VOP2_VOP_DPP16", "dpp16", "13.3.9", 32},   {"VOP2_VOP_DPP8", "dpp8", "13.3.10", 32},
    {"ENC_VINTRP", "vintrp", "13.4.1", -1},      {"ENC_DS", "ds", "13.5.1", -1},
    {"ENC_MTBUF", "mtbuf", "13.6.1", -1},        {"ENC_MUBUF", "mubuf", "13.6.2", -1},
    {"ENC_MIMG", "mimg", "13.7.1", -1},          {"ENC_FLAT", "flat", "13.8.1", -1},
    {"ENC_FLAT_SCRATCH", "scratch", "13.8.3", -1}, {"ENC_FLAT_GLBL", "global", "13.8.2", -1},
    {"ENC_EXP", "exp", "13.9.1", -1},            {NULL, NULL, NULL, 0}};

/* the XML's field names -> the guide's chapter 13's; a field the identifiers fix is written as its bits */
static const char* const k_names[][2] = {
    {"SSRC0", "ssrc0"}, {"SSRC1", "ssrc1"}, {"SDST", "sdst"}, {"OP", "op"}, {"SIMM16", "simm16"},
    {"SOFFSET", "soffset"}, {"OFFSET", "offset"}, {"GLC", "glc"}, {"DLC", "dlc"}, {"SDATA", "sdata"},
    {"SBASE", "sbase"}, {"VDST", "vdst"}, {"VSRC1", "vsrc1"}, {"SRC0", "src0"}, {"SRC1", "src1"}, {"SRC2", "src2"},
    {"NEG", "neg"}, {"OMOD", "omod"}, {"CLAMP", "clmp"}, {"OP_SEL", "opsel"}, {"ABS", "abs"},
    {"OP_SEL_HI", "opsel-hi"}, {"OP_SEL_HI_2", "opsel-hi2"}, {"NEG_HI", "neg-hi"}, {"VSRC0", "vsrc0"},
    {"S1", "s1"}, {"SRC1_ABS", "src1-abs"}, {"SRC1_NEG", "src1-neg"}, {"SRC1_SEXT", "src1-sext"},
    {"SRC1_SEL", "src1-sel"}, {"S0", "s0"}, {"SRC0_ABS", "src0-abs"}, {"SRC0_NEG", "src0-neg"},
    {"SRC0_SEXT", "src0-sext"}, {"SRC0_SEL", "src0-sel"}, {"DST_UNUSED", "dst-u"}, {"DST_SEL", "dst-sel"},
    {"SD", "sd"}, {"ROW_MASK", "row-mask"}, {"BANK_MASK", "bank-mask"}, {"BOUND_CTRL", "bc"}, {"FI", "fi"},
    {"DPP_CTRL", "dpp-ctrl"}, {"LANE_SEL_7", "lane-sel7"}, {"LANE_SEL_6", "lane-sel6"}, {"LANE_SEL_5", "lane-sel5"},
    {"LANE_SEL_4", "lane-sel4"}, {"LANE_SEL_3", "lane-sel3"}, {"LANE_SEL_2", "lane-sel2"}, {"LANE_SEL_1", "lane-sel1"},
    {"LANE_SEL_0", "lane-sel0"}, {"ATTR", "attr"}, {"ATTRCHAN", "attr-chan"}, {"VSRC", "vsrc"},
    {"DATA1", "data1"}, {"DATA0", "data0"}, {"ADDR", "addr"}, {"GDS", "gds"}, {"OFFSET1", "offset1"},
    {"OFFSET0", "offset0"}, {"TFE", "tfe"}, {"SLC", "slc"}, {"SRSRC", "srsrc"}, {"VDATA", "vdata"},
    {"VADDR", "vaddr"}, {"FORMAT", "format"}, {"IDXEN", "idxen"}, {"OFFEN", "offen"}, {"LDS", "lds"},
    {"D16", "d16"}, {"A16", "a16"}, {"SSAMP", "ssamp"}, {"LWE", "lwe"}, {"R128", "r128"}, {"DA", "da"},
    {"UNORM", "unrm"}, {"DMASK", "dmask"}, {"DIM", "dim"}, {"NSA", "nsa"}, {"SADDR", "saddr"}, {"DATA", "data"},
    {"VSRC3", "vsrc3"}, {"VSRC2", "vsrc2"}, {"VM", "vm"}, {"DONE", "done"}, {"COMPR", "compr"}, {"TGT", "target"},
    {"EN", "en"}, {NULL, NULL}};

static void die(const char* what, const char* value) {
    fprintf(stderr, "gcngen --xml: %s: %s\n", what, value);
    exit(1);
}

/* ---- a reader of the XML's elements: the open tags' stack, each element's text ----------------------------- */

static char* doc;
static char stack[16][48];
static int depth;

static int in(const char* tag) { /* is TAG open anywhere above? */
    int i;
    for (i = 0; i < depth; ++i)
        if (!strcmp(stack[i], tag)) return 1;
    return 0;
}

static void element(const char* tag, const char* text);

static void read_doc(void) {
    char* p = doc;
    while ((p = strchr(p, '<'))) {
        char tag[48];
        int len = 0, close = p[1] == '/';
        char* q = p + 1 + close;
        if (*q == '?' || *q == '!') {
            p = q;
            continue;
        }
        while (*q && !isspace((unsigned char)*q) && *q != '>' && *q != '/' && len < 47) tag[len++] = *q++;
        tag[len] = 0;
        q = strchr(q, '>');
        if (!q) die("an unclosed tag", tag);
        if (close) {
            if (depth == 0 || strcmp(stack[depth - 1], tag)) die("a close with no open", tag);
            --depth;
            element(tag, NULL);
        } else if (q[-1] != '/') {
            char text[256];
            char* e = strchr(q + 1, '<');
            int tl = e ? (int)(e - q - 1) : 0;
            snprintf(text, sizeof text, "%.*s", tl < 255 ? tl : 255, q + 1);
            if (depth == 16) die("nesting past 16", tag);
            snprintf(stack[depth++], sizeof stack[0], "%s", tag);
            element(tag, text);
        }
        p = q + 1;
    }
}

static XEnc* cur_enc;
static XField* cur_field;
static int cur_range_off, cur_range_w;
static XInsn* cur_insn;

static void element(const char* tag, const char* text) {
    int top = in("Instruction"); /* an InstructionEncoding's EncodingName, or an Encoding's own */
    if (!text) {                 /* a close */
        if (!strcmp(tag, "Range") && cur_field) {
            int r = cur_field->nr;
            /* a range just above the one before is the same field's next bits (MUBUF's OP: 18-24, then 25) */
            if (r && cur_range_off == cur_field->off[r - 1] + cur_field->width[r - 1])
                cur_field->width[r - 1] += cur_range_w;
            else if (r && cur_range_off + cur_range_w == cur_field->off[r - 1])
                cur_field->off[r - 1] = cur_range_off, cur_field->width[r - 1] += cur_range_w;
            else {
                if (r == 2) die("a field in three ranges", cur_field->name);
                cur_field->off[r] = cur_range_off, cur_field->width[r] = cur_range_w, cur_field->nr = r + 1;
            }
        }
        if (!strcmp(tag, "Field")) cur_field = NULL;
        if (!strcmp(tag, "Encoding")) cur_enc = NULL;
        if (!strcmp(tag, "Instruction")) cur_insn = NULL;
        return;
    }
    if (!strcmp(tag, "ArchitectureName")) snprintf(arch, sizeof arch, "%s", text);
    else if (!strcmp(tag, "ReleaseDate")) snprintf(release, sizeof release, "%s", text);
    else if (!strcmp(tag, "SchemaVersion")) snprintf(schema, sizeof schema, "%s", text);
    else if (!strcmp(tag, "License")) snprintf(licence, sizeof licence, "%s", text);
    else if (!strcmp(tag, "Encoding") && in("Encodings") && !top) {
        if (nencs == (int)(sizeof encs / sizeof *encs)) die("more encodings than the table holds", "96");
        cur_enc = &encs[nencs++];
        memset(cur_enc, 0, sizeof *cur_enc);
    } else if (cur_enc && !top) {
        if (!strcmp(tag, "EncodingName") && !in("Field")) snprintf(cur_enc->name, sizeof cur_enc->name, "%s", text);
        else if (!strcmp(tag, "BitCount") && !in("Field")) cur_enc->bits = atoi(text);
        else if (!strcmp(tag, "EncodingIdentifierMask")) snprintf(cur_enc->mask, sizeof cur_enc->mask, "%s", text);
        else if (!strcmp(tag, "EncodingIdentifier") && !cur_enc->ident[0])
            snprintf(cur_enc->ident, sizeof cur_enc->ident, "%s", text);
        else if (!strcmp(tag, "Field") && in("BitMap")) {
            if (cur_enc->nf == MAXF) die("more fields than the table holds", cur_enc->name);
            cur_field = &cur_enc->f[cur_enc->nf++];
        } else if (cur_field && !strcmp(tag, "FieldName"))
            snprintf(cur_field->name, sizeof cur_field->name, "%s", text);
        else if (cur_field && !strcmp(tag, "BitOffset") && !in("Padding")) cur_range_off = atoi(text);
        else if (cur_field && !strcmp(tag, "BitCount") && !in("Padding")) cur_range_w = atoi(text);
    } else if (!strcmp(tag, "Instruction") && in("Instructions")) {
        if (ninsns == (int)(sizeof insns / sizeof *insns)) die("more instructions than the table holds", "2048");
        cur_insn = &insns[ninsns++];
        memset(cur_insn, 0, sizeof *cur_insn);
    } else if (cur_insn) {
        if (!strcmp(tag, "InstructionName")) snprintf(cur_insn->name, sizeof cur_insn->name, "%s", text);
        else if (!strcmp(tag, "EncodingName") && in("InstructionEncoding")) {
            if (cur_insn->ne == 16) die("more encodings of one instruction than the table holds", cur_insn->name);
            snprintf(cur_insn->e[cur_insn->ne++].enc, sizeof cur_insn->e[0].enc, "%s", text);
        } else if (!strcmp(tag, "Opcode") && in("InstructionEncoding") && cur_insn->ne)
            cur_insn->e[cur_insn->ne - 1].op = atoi(text);
    }
}

/* ---- the families --------------------------------------------------------------------------------------------- */

static const XEnc* find_enc(const char* name) {
    int i;
    for (i = 0; i < nencs; ++i)
        if (!strcmp(encs[i].name, name)) return &encs[i];
    return NULL;
}

static int ext_family; /* the family being written is an extension dword's (SDWA, DPP): its VSRC0 is src0 */

static const char* our_name(const char* xml) {
    int i;
    if (ext_family && !strcmp(xml, "VSRC0")) return "src0";
    for (i = 0; k_names[i][0]; ++i)
        if (!strcmp(k_names[i][0], xml)) return k_names[i][1];
    die("a field with no name in k_names", xml);
    return NULL;
}

/* bit B of the MSB-first binary string S of N bits ('0' where S is shorter) */
static int bit_of(const char* s, int n, int b) {
    int at = n - 1 - b, len = (int)strlen(s);
    return at >= 0 && at < len && s[at] == '1';
}

/* the family's encoding string (defrdnafmt's notation, MSB first, a 64-bit one as "hi | lo") from LO bit up */
static void fmt_string(const XEnc* e, int lo, int bits, char* out, size_t cap) {
    const char* owner[160] = {0};
    int part[160] = {0}, i, b;
    size_t n = 0;
    for (i = 0; i < e->nf; ++i) {
        int r;
        for (r = 0; r < e->f[i].nr; ++r)
            for (b = e->f[i].off[r]; b < e->f[i].off[r] + e->f[i].width[r]; ++b)
                if (b < 160) owner[b] = e->f[i].name, part[b] = r;
    }
    /* LAST: the token before, 0 none, 1 a field, 2 a fixed bit, 3 a '.' (a run of either is written together) */
    int last = 0;
    out[0] = 0;
    for (b = lo + bits - 1; b >= lo;) {
        const char* f = owner[b];
        if (bits == 64 && b == lo + 31) n += (size_t)snprintf(out + n, cap - n, " |"), last = 1;
        if (!f || !strcmp(f, "ENCODING") || !strcmp(f, "SEG")) { /* no field's, or fixed by the identifier */
            char c = !f ? '.' : bit_of(e->ident, e->bits, b) ? '1' : '0';
            int kind = c == '.' ? 3 : 2;
            n += (size_t)snprintf(out + n, cap - n, "%s%c", last && last != kind ? " " : "", c);
            last = kind;
            --b;
        } else {
            int w = 0, p = part[b];
            while (b - w >= lo && owner[b - w] == f && part[b - w] == p && !(bits == 64 && b - w == lo + 31 && w))
                ++w;
            n += (size_t)snprintf(out + n, cap - n, "%s%s%s:%d", last ? " " : "", our_name(f),
                                  (!strcmp(f, "OP") && p == 1) ? "-hi" : "", w);
            last = 1;
            b -= w;
        }
    }
}

int gfx10_xml(const char* xml, const char* sha, const char* dir, const char* model) {
    FILE *in, *out;
    long len;
    int i, k, j, nout = 0;
    char path[1024], s[512];
    in = fopen(xml, "rb");
    if (!in) return perror(xml), 1;
    fseek(in, 0, SEEK_END);
    len = ftell(in);
    fseek(in, 0, SEEK_SET);
    doc = malloc((size_t)len + 1);
    if (!doc || fread(doc, 1, (size_t)len, in) != (size_t)len) die("cannot read", xml);
    doc[len] = 0;
    fclose(in);
    read_doc();
    if (strcmp(licence, "MIT")) die("the XML's licence is not MIT", licence);

    snprintf(path, sizeof path, "%s/fmt-%s.lisp", dir, model);
    out = fopen(path, "w");
    if (!out) return perror(path), 1;
    fprintf(out, ";;;; fmt-%s.lisp - the RDNA (:%s) encoding families and their VOP3 forms\n", model, model);
    fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(out, ";;;; GENERATED by tools/gcngen (xml10.c) from AMD's Machine-Readable GPU ISA Specification, %s\n", arch);
    fprintf(out, ";;;; (release %s, schema %s, licence %s) [AMDMRISA]; the XML's SHA-256 is\n", release, schema, licence);
    fprintf(out, ";;;; %s.\n", sha);
    fprintf(out, ";;;; Field names are the guide's ([RDNA2ISA] chapter 13), the bits an encoding's identifier fixes 0\n");
    fprintf(out, ";;;; and 1. Do not edit: build with -DXSPE_REGEN=ON and run the target rdna-regen.\n\n");
    fprintf(out, "(in-package :isa.rdna)\n\n");
    for (k = 0; k_families[k].xml; ++k) {
        const Family* fa = &k_families[k];
        const XEnc* e = find_enc(fa->xml);
        if (!e) die("the XML has no encoding for a family", fa->xml);
        ext_family = fa->ext_lo >= 0;
        if (fa->ext_lo >= 0) {
            fmt_string(e, fa->ext_lo, 32, s, sizeof s);
            fprintf(out, "(defrdnafmt %s 32\n  \"%s\"\n  :ext t :section \"%s\")\n", fa->fam, s, fa->section);
        } else {
            int bits = e->bits > 64 ? 64 : e->bits;
            fmt_string(e, 0, bits, s, sizeof s);
            fprintf(out, "(defrdnafmt %s %d \"%s\" :section \"%s\")\n", fa->fam, bits, s, fa->section);
        }
    }
    /* the VOP3 forms: for each one-dword vector family, the offset every one of its instructions keeps */
    fprintf(out, "\n");
    {
        static const char* const v1[][2] = {{"ENC_VOPC", "vopc"}, {"ENC_VOP2", "vop2"}, {"ENC_VOP1", "vop1"},
                                            {"ENC_VINTRP", "vintrp"}};
        for (k = 0; k < 4; ++k) {
            int off = -1, n = 0;
            for (i = 0; i < ninsns; ++i) {
                int own = -1, v3 = -1;
                for (j = 0; j < insns[i].ne; ++j) {
                    if (!strcmp(insns[i].e[j].enc, v1[k][0])) own = insns[i].e[j].op;
                    if (!strcmp(insns[i].e[j].enc, "ENC_VOP3")) v3 = insns[i].e[j].op;
                }
                if (own < 0 || v3 < 0) continue;
                if (off >= 0 && v3 - own != off) {
                    snprintf(s, sizeof s, "%s: %s at %d, %s at %d, the offset %d before", insns[i].name, v1[k][0], own,
                             "ENC_VOP3", v3, off);
                    die("a VOP3 form at another offset", s);
                }
                off = v3 - own, ++n;
            }
            if (off < 0) die("no VOP3 form of a family", v1[k][0]);
            fprintf(out, "(defrdnavop3 %s #x%03X) ; %d instructions\n", v1[k][1], off, n);
        }
    }
    fclose(out);

    snprintf(path, sizeof path, "%s/%s.lisp", dir, model);
    out = fopen(path, "w");
    if (!out) return perror(path), 1;
    fprintf(out, ";;;; %s.lisp - the RDNA opcode table :%s, one line for each instruction\n", model, model);
    fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(out, ";;;; GENERATED by tools/gcngen (xml10.c) from AMD's Machine-Readable GPU ISA Specification, %s\n", arch);
    fprintf(out, ";;;; (release %s, schema %s, licence %s) [AMDMRISA]; the XML's SHA-256 is\n", release, schema, licence);
    fprintf(out, ";;;; %s.\n", sha);
    fprintf(out, ";;;; Each instruction in its own family; its VOP3 form is fmt-%s.lisp's offset (DEFRDNAVOP3).\n", model);
    fprintf(out, ";;;; EXP, the one instruction with no opcode field, is formats.lisp's.\n");
    fprintf(out, ";;;; Do not edit: build with -DXSPE_REGEN=ON and run the target rdna-regen.\n\n(in-package :isa.rdna)\n");
    /* each instruction's own family and opcode: a one-dword vector family where it has one (its VOP3 and VOP3B
       entries are that one's form), else the first family of its encodings, a plain one before its form with a
       literal (S_SETREG_IMM32_B32 is SOPK's with one, V_FMAAK_F32 VOP2's) */
    {
        static const char* const lit[][2] = {
            {"SOP1_INST_LITERAL", "ENC_SOP1"}, {"SOP2_INST_LITERAL", "ENC_SOP2"}, {"SOPC_INST_LITERAL", "ENC_SOPC"},
            {"SOPK_INST_LITERAL", "ENC_SOPK"}, {"VOP1_INST_LITERAL", "ENC_VOP1"}, {"VOP2_INST_LITERAL", "ENC_VOP2"},
            {"VOPC_INST_LITERAL", "ENC_VOPC"}, {"VOP3_INST_LITERAL", "ENC_VOP3"}, {"VOP3P_INST_LITERAL", "ENC_VOP3P"},
            {"VOP3_SDST_ENC_INST_LITERAL", "VOP3_SDST_ENC"}, {NULL, NULL}};
        static int fam_of[2048], op_of[2048];
        for (i = 0; i < ninsns; ++i) {
            const XInsn* x = &insns[i];
            int best = -1, best_op = 0, pass;
            for (pass = 0; pass < 3 && best < 0; ++pass)
                for (j = 0; j < x->ne && best < 0; ++j) {
                    const char* e = x->e[j].enc;
                    int f;
                    if (pass == 2) {
                        int l;
                        for (l = 0; lit[l][0]; ++l)
                            if (!strcmp(lit[l][0], e)) e = lit[l][1];
                    }
                    if (pass == 0 && strcmp(e, "ENC_VOP2") && strcmp(e, "ENC_VOP1") && strcmp(e, "ENC_VOPC") &&
                        strcmp(e, "ENC_VINTRP"))
                        continue;
                    for (f = 0; k_families[f].xml; ++f)
                        if (!strcmp(k_families[f].xml, e) && k_families[f].ext_lo < 0 && strcmp(k_families[f].fam, "exp"))
                            best = f, best_op = x->e[j].op;
                }
            fam_of[i] = best, op_of[i] = best_op;
        }
        for (k = 0; k_families[k].xml; ++k) {
            int first = 1, op;
            for (op = 0; op < 1024; ++op)
                for (i = 0; i < ninsns; ++i) {
                    char lname[48];
                    int c;
                    if (fam_of[i] != k || op_of[i] != op) continue;
                    for (c = 0; insns[i].name[c] && c < 47; ++c) lname[c] = (char)tolower((unsigned char)insns[i].name[c]);
                    lname[c] = 0;
                    for (j = 0; j < i; ++j)
                        if (fam_of[j] >= 0 && !strcmp(insns[j].name, insns[i].name)) die("an instruction twice", lname);
                    if (first) fprintf(out, "\n"), first = 0;
                    fprintf(out, "(defrdnaenc %s %s %d)\n", lname, k_families[k].fam, op);
                    ++nout;
                }
        }
        for (i = 0; i < ninsns; ++i)
            if (fam_of[i] < 0 && strcmp(insns[i].name, "EXP")) {
                fprintf(out, ";;; %s: no family of src/isa/rdna (its encodings: %s ...)\n", insns[i].name,
                        insns[i].ne ? insns[i].e[0].enc : "none");
                fprintf(stderr, "gcngen --xml: %s has no family of src/isa/rdna\n", insns[i].name);
            }
    }
    fprintf(out, "\n;;; %d instructions\n", nout);
    fclose(out);
    fprintf(stderr, "gcngen --xml: %s: %d families, %d instructions\n", model, k, nout);
    free(doc);
    return 0;
}

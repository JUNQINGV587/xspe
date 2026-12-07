/* SPDX-License-Identifier: GPL-3.0-or-later */
/* mkrd: a command stream as an .rd file, the format Mesa's cffdump decodes (src/freedreno/common/redump.h).
     mkrd OUT.rd < WORDS
   WORDS: "gpu N" or "chip HEX" first (the GPU cffdump decodes for), then the stream's dwords in hex, one a
   line. The .rd holds the GPU's id, the stream as a buffer at 0x1000000 (RD_GPUADDR, RD_BUFFER_CONTENTS)
   and one submission of it (RD_CMDSTREAM_ADDR): each section a type, a size and its bytes. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { RD_GPUADDR = 3, RD_CMDSTREAM_ADDR = 6, RD_BUFFER_CONTENTS = 12, RD_GPU_ID = 13, RD_CHIP_ID = 14 };

static FILE *out;

static void section(uint32_t type, const void *buf, uint32_t size)
{
	fwrite(&type, 4, 1, out);
	fwrite(&size, 4, 1, out);
	fwrite(buf, 1, size, out);
}

int main(int argc, char **argv)
{
	static uint32_t words[65536];
	char line[256];
	uint32_t n = 0, addr[3];
	if (argc != 2 || !(out = fopen(argv[1], "wb"))) {
		fprintf(stderr, "usage: mkrd OUT.rd < WORDS\n");
		return 2;
	}
	if (!fgets(line, sizeof line, stdin)) {
		fprintf(stderr, "mkrd: no input\n");
		return 1;
	}
	if (!strncmp(line, "gpu ", 4)) {
		uint32_t id = (uint32_t)strtoul(line + 4, NULL, 10);
		section(RD_GPU_ID, &id, 4);
	} else if (!strncmp(line, "chip ", 5)) {
		uint64_t id = strtoull(line + 5, NULL, 16);
		section(RD_CHIP_ID, &id, 8);
	} else {
		fprintf(stderr, "mkrd: the first line is \"gpu N\" or \"chip HEX\", not %s", line);
		return 1;
	}
	while (n < 65536 && fgets(line, sizeof line, stdin)) {
		char *end;
		unsigned long w = strtoul(line, &end, 16);
		if (end == line)
			continue;
		words[n++] = (uint32_t)w;
	}
	addr[0] = 0x1000000;
	addr[1] = n * 4;
	addr[2] = 0;
	section(RD_GPUADDR, addr, 12);
	section(RD_BUFFER_CONTENTS, words, n * 4);
	addr[1] = n;
	section(RD_CMDSTREAM_ADDR, addr, 12);
	return fclose(out) != 0;
}

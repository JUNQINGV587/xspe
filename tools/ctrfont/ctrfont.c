/* SPDX-License-Identifier: GPL-3.0-or-later
   ctrfont: the 3DS's shared font stand-in as a file. Azahar's externals/open_source_archives carries the shared font
   system archive that B3n30/citra_system_archives makes (a RomFS holding cbf_std.bcfnt.lz: Montserrat, SIL OFL 1.1,
   with GNU Unifont 10.0.05, GPL-2.0-or-later with the font exception) as a C header of one byte array; cmake/ctr.cmake
   fetches that header pinned (cpmfile.json, azahar-shared-font) and compiles it into this program with
   -DCTR_FONT_HEADER, which writes the array's bytes to the file it is given (docs/refs.md, [AZAHARFONT]).
   Usage: ctrfont OUT */
#include <stdio.h>
#include CTR_FONT_HEADER

int main(int argc, char** argv) {
    FILE* f;
    if (argc != 2) {
        fprintf(stderr, "usage: ctrfont OUT\n");
        return 1;
    }
    f = fopen(argv[1], "wb");
    if (!f || fwrite(SHARED_FONT_DATA, 1, SHARED_FONT_DATA_len, f) != SHARED_FONT_DATA_len || fclose(f)) {
        fprintf(stderr, "ctrfont: cannot write %s\n", argv[1]);
        return 1;
    }
    return 0;
}

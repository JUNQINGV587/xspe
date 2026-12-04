// SPDX-License-Identifier: GPL-3.0-or-later
// fpuref.cpp - the reference vectors of tests/isa/sh/fpu.lisp: FSCA, FSRRA,
// FIPR and FTRV as MAME's sh4fpu.cpp (MIT, commit 9827254c) computes them.
// Not a test and not built: run by hand when sh4fpu.cpp changes.
//   c++ -std=c++20 -I. -include emu.h -I$MAME/src/devices/cpu/sh fpuref.cpp \
//       $MAME/src/devices/cpu/sh/sh4fpu.cpp -o fpuref && ./fpuref
// Its output is the table *sh4-vectors* of fpu.lisp.
#include "emu.h"
#include "sh4fpu.h"
#include <cstdio>
static u32 rnd_state = 12345;
static u32 rnd() { rnd_state = rnd_state * 1103515245u + 12345u; return rnd_state ^ (rnd_state >> 15); }
static u32 rf() { // a float bit pattern of moderate exponent
  u32 r = rnd(); u32 e = 100 + (rnd() % 54); return (r & 0x807fffff) | (e << 23); }
int main() {
  // fsca: angles
  u32 angles[] = {0, 1, 0x100, 0x1ff, 0x200, 0x2000, 0x4000, 0x8000, 0xC000, 0xFFFF, 0x12345, 0x3fff, 0x7123, 0xABCD};
  for (u32 a : angles) for (int rz = 0; rz < 2; rz++)
    printf("(fsca #x%X %d #x%08X #x%08X)\n", a, rz, sh4fpu::fsca_round(sh4fpu::fsca(a), rz), sh4fpu::fsca_round(sh4fpu::fsca(a + 0x4000), rz));
  u32 xs[] = {0x3F800000, 0x40800000, 0x40000000, 0x3F000000, 0x41200000, 0x42C80000, 0x00000000, 0x80000000, 0x7F800000, 0xFF800000, 0xBF800000, 0x00000001, 0x7FC00000, 0x7F800001, 0x3E99999A, 0x4B000001};
  for (u32 x : xs) for (int rz = 0; rz < 2; rz++) for (int dn = 0; dn < 2; dn++) { u32 c; u32 r = sh4fpu::fsrra(x, rz, dn, c); printf("(fsrra #x%08X %d %d #x%08X #x%X)\n", x, rz, dn, r, c); }
  for (int k = 0; k < 6; k++) { u32 x = rf() & 0x7fffffff; u32 c; u32 r = sh4fpu::fsrra(x, 0, 1, c); printf("(fsrra #x%08X 0 1 #x%08X #x%X)\n", x, r, c); }
  // fipr
  u32 v[][8] = {
    {0x3F800000,0x40000000,0x40400000,0x40800000, 0x3F800000,0x3F800000,0x3F800000,0x3F800000},
    {0x3F800000,0,0,0, 0x3F800000,0,0,0},
    {0x7F800000,0,0,0, 0x3F800000,0,0,0},
    {0x7F800000,0x3F800000,0,0, 0x3F800000,0xFF800000,0,0},
    {0x7F800000,0,0,0, 0,0,0,0},
    {0x00000001,0,0,0, 0x3F800000,0,0,0},
    {0x3F800000,0xBF800000,0,0, 0x3F800000,0x3F800000,0,0},
    {0x7F000000,0x7F000000,0,0, 0x40000000,0x40000000,0,0},
  };
  for (auto &w : v) for (int rz = 0; rz < 2; rz++) for (int dn = 0; dn < 2; dn++) { u32 c; u32 r = sh4fpu::fipr(w, w + 4, rz, dn, c);
    printf("(fipr (#x%X #x%X #x%X #x%X) (#x%X #x%X #x%X #x%X) %d %d #x%08X #x%X)\n", w[0],w[1],w[2],w[3],w[4],w[5],w[6],w[7], rz, dn, r, c); }
  for (int k = 0; k < 12; k++) { u32 w[8]; for (int i = 0; i < 8; i++) w[i] = rf(); u32 c; u32 r = sh4fpu::fipr(w, w + 4, 0, 1, c);
    printf("(fipr (#x%X #x%X #x%X #x%X) (#x%X #x%X #x%X #x%X) 0 1 #x%08X #x%X)\n", w[0],w[1],w[2],w[3],w[4],w[5],w[6],w[7], r, c); }
  // ftrv
  for (int k = 0; k < 3; k++) { u32 x[16], fv[4]; for (int i = 0; i < 16; i++) x[i] = rf(); for (int i = 0; i < 4; i++) fv[i] = rf();
    printf("(ftrv ("); for (int i = 0; i < 16; i++) printf("#x%X ", x[i]); printf(") (#x%X #x%X #x%X #x%X)", fv[0],fv[1],fv[2],fv[3]);
    u32 c = sh4fpu::ftrv(x, fv, 0, 1); printf(" (#x%08X #x%08X #x%08X #x%08X) #x%X)\n", fv[0],fv[1],fv[2],fv[3], c); }
}

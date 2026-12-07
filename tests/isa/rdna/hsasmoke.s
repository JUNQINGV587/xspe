// SPDX-License-Identifier: GPL-3.0-or-later
// rdna_hsa's kernel (tests/isel/hsarun.c --smoke): for invocation g, word 128 of its 256 = 3 x + u0[0] + g and
// word 129 = u1[1] ^ g, x its word 0. The harness ABI of every xspe_main: the kernel arguments are the pointers
// to the storage buffer and the banks 0 and 1 (s[0:1] points at them), s2 the workgroup, v0 the invocation in it.
.text
.globl xspe_main
.p2align 8
.type xspe_main,@function
xspe_main:
  s_load_dwordx4 s[4:7], s[0:1], 0x0
  s_load_dwordx2 s[8:9], s[0:1], 0x10
  s_lshl_b32 s10, s2, 6
  v_add_nc_u32 v1, s10, v0
  v_lshlrev_b32 v2, 10, v1
  s_waitcnt lgkmcnt(0)
  s_load_dword s11, s[6:7], 0x0
  s_load_dword s12, s[8:9], 0x4
  global_load_dword v3, v2, s[4:5]
  s_waitcnt vmcnt(0) lgkmcnt(0)
  v_mul_lo_u32 v4, v3, 3
  v_add3_u32 v4, v4, s11, v1
  v_xor_b32 v5, s12, v1
  global_store_dword v2, v4, s[4:5] offset:512
  global_store_dword v2, v5, s[4:5] offset:516
  s_endpgm
.Lend:
.size xspe_main, .Lend-xspe_main

.rodata
.p2align 6
.amdhsa_kernel xspe_main
  .amdhsa_kernarg_size 24
  .amdhsa_user_sgpr_kernarg_segment_ptr 1
  .amdhsa_system_sgpr_workgroup_id_x 1
  .amdhsa_next_free_vgpr 6
  .amdhsa_next_free_sgpr 13
  .amdhsa_wavefront_size32 1
.end_amdhsa_kernel

.amdgpu_metadata
---
amdhsa.version: [ 1, 2 ]
amdhsa.kernels:
  - .name: xspe_main
    .symbol: xspe_main.kd
    .kernarg_segment_size: 24
    .group_segment_fixed_size: 0
    .private_segment_fixed_size: 0
    .kernarg_segment_align: 8
    .wavefront_size: 32
    .sgpr_count: 13
    .vgpr_count: 6
    .max_flat_workgroup_size: 64
    .args:
      - { .size: 8, .offset: 0, .value_kind: global_buffer, .address_space: global }
      - { .size: 8, .offset: 8, .value_kind: global_buffer, .address_space: global }
      - { .size: 8, .offset: 16, .value_kind: global_buffer, .address_space: global }
...
.end_amdgpu_metadata

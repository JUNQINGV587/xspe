@ SPDX-License-Identifier: GPL-3.0-or-later
@ gxm.s - a Vita program that draws through sceGxm, for test vita_gxm (our own code and programs: no game content).
@ Its module_start (Thumb) initializes SceGxm (a display queue of 2 entries whose callback sets the frame buffer),
@ makes a context, a 960 x 544 render target, four colour surfaces (U8U8U8U8 ABGR, linear), a D32F depth surface,
@ registers six GXP programs written below with their USSE code (a vertex program with a POSITION and a TEXCOORD
@ attribute; a fragment program of one colour; one that reads texture unit 0 at its coordinates; one that reads its
@ pixel's colour and swaps its red and blue; the two of scene 4), and an 8 x 8 swizzled U8U8U8U8 texture whose texel
@ (x, y) holds R = 32x + 16, G = 32y + 16, B = 255 where x + y is odd (its words in Z order, y in bit 0). Scene 1: a
@ flat triangle; scene 2: the triangle and the textured quad over it; scene 3: the triangle and the quad of the third
@ fragment program over it; scene 4, with a D32F depth buffer cleared to 1.0 and the depth test LESS: a triangle
@ (orange) whose z goes from -0.6 at its left corner to 0.6 at its right one (depth 0.2 to 0.8 through the default
@ viewport), then a quad (blue) at z 0 (depth 0.5) over it, by a fifth program (z from the second attribute's u) and a
@ sixth (a flat blue): the quad shows where the triangle is deeper than 0.5, its right part, and the triangle in front
@ of it on the left. Each scene goes to the display queue; then it waits for the queue and two vertical blanks and
@ returns 0x6D (the exit status).
        .syntax unified
        .arch armv7-a
        .text
        .globl seg0
seg0:
        .arm
        .align 2
s_init:     .word 0, 0, 0
s_ctx:      .word 0, 0, 0
s_rt:       .word 0, 0, 0
s_surf:     .word 0, 0, 0
s_patch:    .word 0, 0, 0
s_reg:      .word 0, 0, 0
s_vprog:    .word 0, 0, 0
s_fprog:    .word 0, 0, 0
s_tex:      .word 0, 0, 0
s_begin:    .word 0, 0, 0
s_setvp:    .word 0, 0, 0
s_setfp:    .word 0, 0, 0
s_stream:   .word 0, 0, 0
s_settex:   .word 0, 0, 0
s_draw:     .word 0, 0, 0
s_end:      .word 0, 0, 0
s_add:      .word 0, 0, 0
s_finish:   .word 0, 0, 0
s_setfb:    .word 0, 0, 0
s_vblank:   .word 0, 0, 0
s_dsinit:   .word 0, 0, 0
s_depthf:   .word 0, 0, 0
        .thumb
        .thumb_func
main_start:
        push {r4-r7, lr}
        sub sp, sp, #32
        ldr r0, =init_params
        blx s_init
        ldr r0, =ctx_params
        ldr r1, =v_ctx
        blx s_ctx
        ldr r0, =rt_params
        ldr r1, =v_rt
        blx s_rt
        @ four colour surfaces: (surface, format 0, type 0, mode 0 | size 0, 960, 544, stride 960, data)
        movs r4, #0
1:      movs r0, #0
        str r0, [sp]
        ldr r0, =960
        str r0, [sp, #4]
        ldr r0, =544
        str r0, [sp, #8]
        ldr r0, =960
        str r0, [sp, #12]
        ldr r0, =0x90000000
        lsls r1, r4, #21
        add r0, r0, r1
        str r0, [sp, #16]
        ldr r0, =surfaces
        lsls r1, r4, #6
        add r0, r0, r1
        movs r1, #0
        movs r2, #0
        movs r3, #0
        @ the stack's first word is the output register size: the width is the second
        ldr r5, =0
        str r5, [sp]
        blx s_surf
        adds r4, r4, #1
        cmp r4, #4
        bne 1b
        @ the depth surface: (surface, D32F, linear, stride 960 | data, background value 0)
        ldr r0, =0x90A00000
        str r0, [sp]
        movs r0, #0
        str r0, [sp, #4]
        ldr r0, =v_depth
        ldr r1, =0x00044000
        movs r2, #0
        ldr r3, =960
        blx s_dsinit
        @ the shader patcher and the programs
        ldr r0, =init_params
        ldr r1, =v_patcher
        blx s_patch
        ldr r4, =v_patcher
        ldr r4, [r4]
        mov r0, r4
        ldr r1, =gxp_v
        ldr r2, =v_id
        blx s_reg
        mov r0, r4
        ldr r1, =gxp_fa
        ldr r2, =v_id
        blx s_reg
        mov r0, r4
        ldr r1, =gxp_fb
        ldr r2, =v_id
        blx s_reg
        mov r0, r4
        ldr r1, =gxp_fc
        ldr r2, =v_id
        blx s_reg
        mov r0, r4
        ldr r1, =gxp_vd
        ldr r2, =v_id
        blx s_reg
        mov r0, r4
        ldr r1, =gxp_fd
        ldr r2, =v_id
        blx s_reg
        @ (patcher, program, attributes, 2 | streams, 1, &vp)
        ldr r0, =streams
        str r0, [sp]
        movs r0, #1
        str r0, [sp, #4]
        ldr r0, =v_vp
        str r0, [sp, #8]
        mov r0, r4
        ldr r1, =gxp_v
        ldr r2, =attributes
        movs r3, #2
        blx s_vprog
        ldr r0, =v_vpd
        str r0, [sp, #8]
        mov r0, r4
        ldr r1, =gxp_vd
        ldr r2, =attributes
        movs r3, #2
        blx s_vprog
        @ (patcher, program, format 0, mode 0 | blend 0, vertex program, &fp)
        movs r0, #0
        str r0, [sp]
        ldr r0, =v_vp
        ldr r0, [r0]
        str r0, [sp, #4]
        ldr r0, =v_fpa
        str r0, [sp, #8]
        mov r0, r4
        ldr r1, =gxp_fa
        movs r2, #0
        movs r3, #0
        blx s_fprog
        ldr r0, =v_fpb
        str r0, [sp, #8]
        mov r0, r4
        ldr r1, =gxp_fb
        movs r2, #0
        movs r3, #0
        blx s_fprog
        ldr r0, =v_fpc
        str r0, [sp, #8]
        mov r0, r4
        ldr r1, =gxp_fc
        movs r2, #0
        movs r3, #0
        blx s_fprog
        ldr r0, =v_vpd
        ldr r0, [r0]
        str r0, [sp, #4]
        ldr r0, =v_fpd
        str r0, [sp, #8]
        mov r0, r4
        ldr r1, =gxp_fd
        movs r2, #0
        movs r3, #0
        blx s_fprog
        @ the texture: (texture, data, U8U8U8U8 ABGR, width 8 | height 8, levels 1)
        movs r0, #8
        str r0, [sp]
        movs r0, #1
        str r0, [sp, #4]
        ldr r0, =v_texture
        ldr r1, =texels
        ldr r2, =0x0C000000
        movs r3, #8
        blx s_tex
        @ three scenes, then the fourth with depth
        movs r6, #0
2:      ldr r5, =v_ctx
        ldr r5, [r5]
        @ (context, flags 0, target, region 0 | vertex sync 0, fragment sync 0, colour, depth 0)
        movs r0, #0
        str r0, [sp]
        str r0, [sp, #4]
        str r0, [sp, #12]
        ldr r0, =surfaces
        lsls r1, r6, #6
        add r0, r0, r1
        str r0, [sp, #8]
        mov r0, r5
        movs r1, #0
        ldr r2, =v_rt
        ldr r2, [r2]
        movs r3, #0
        blx s_begin
        mov r0, r5
        ldr r1, =v_vp
        ldr r1, [r1]
        blx s_setvp
        mov r0, r5
        ldr r1, =v_fpa
        ldr r1, [r1]
        blx s_setfp
        mov r0, r5
        movs r1, #0
        ldr r2, =tri
        blx s_stream
        @ (context, triangles, U16 | indices, 3)
        movs r0, #3
        str r0, [sp]
        mov r0, r5
        movs r1, #0
        movs r2, #0
        ldr r3, =idx
        blx s_draw
        cmp r6, #0
        beq 3f
        mov r0, r5
        ldr r1, =v_fpb
        cmp r6, #2
        bne 4f
        ldr r1, =v_fpc
4:      ldr r1, [r1]
        blx s_setfp
        mov r0, r5
        movs r1, #0
        ldr r2, =v_texture
        blx s_settex
        mov r0, r5
        movs r1, #0
        ldr r2, =quad
        blx s_stream
        movs r0, #6
        str r0, [sp]
        mov r0, r5
        movs r1, #0
        movs r2, #0
        ldr r3, =idx
        blx s_draw
3:      mov r0, r5
        movs r1, #0
        movs r2, #0
        blx s_end
        @ the scene's surface to the display queue: (old, new, &its data address)
        ldr r2, =dq_data
        lsls r1, r6, #2
        add r2, r2, r1
        movs r0, #0
        movs r1, #0
        blx s_add
        adds r6, r6, #1
        cmp r6, #3
        bne 2b
        bl depth_scene
        blx s_finish
        blx s_vblank
        blx s_vblank
        movs r0, #0x6D
        add sp, sp, #32
        pop {r4-r7, pc}

        @ scene 4: surface 3 and the depth surface, the depth test LESS
        .thumb_func
depth_scene:
        push {r4-r7, lr}
        sub sp, sp, #32
        ldr r5, =v_ctx
        ldr r5, [r5]
        movs r0, #0
        str r0, [sp]
        str r0, [sp, #4]
        ldr r0, =surfaces + 192
        str r0, [sp, #8]
        ldr r0, =v_depth
        str r0, [sp, #12]
        mov r0, r5
        movs r1, #0
        ldr r2, =v_rt
        ldr r2, [r2]
        movs r3, #0
        blx s_begin
        mov r0, r5
        ldr r1, =0x00400000
        blx s_depthf
        mov r0, r5
        ldr r1, =v_vpd
        ldr r1, [r1]
        blx s_setvp
        mov r0, r5
        ldr r1, =v_fpa
        ldr r1, [r1]
        blx s_setfp
        mov r0, r5
        movs r1, #0
        ldr r2, =tri_d
        blx s_stream
        movs r0, #3
        str r0, [sp]
        mov r0, r5
        movs r1, #0
        movs r2, #0
        ldr r3, =idx
        blx s_draw
        mov r0, r5
        ldr r1, =v_fpd
        ldr r1, [r1]
        blx s_setfp
        mov r0, r5
        movs r1, #0
        ldr r2, =quad_d
        blx s_stream
        movs r0, #6
        str r0, [sp]
        mov r0, r5
        movs r1, #0
        movs r2, #0
        ldr r3, =idx
        blx s_draw
        mov r0, r5
        movs r1, #0
        movs r2, #0
        blx s_end
        ldr r2, =dq_data + 12
        movs r0, #0
        movs r1, #0
        blx s_add
        add sp, sp, #32
        pop {r4-r7, pc}
        .ltorg

        @ the display queue's callback (its data: the surface's address): that frame buffer shown
        .thumb_func
display_cb:
        push {r4, lr}
        sub sp, sp, #32
        ldr r1, [r0]
        str r1, [sp, #4]
        movs r1, #24
        str r1, [sp]
        ldr r1, =960
        str r1, [sp, #8]
        movs r1, #0
        str r1, [sp, #12]
        ldr r1, =960
        str r1, [sp, #16]
        ldr r1, =544
        str r1, [sp, #20]
        mov r0, sp
        movs r1, #1
        blx s_setfb
        add sp, sp, #32
        pop {r4, pc}
        .ltorg

        .align 2
@ SceGxmInitializeParams: flags, 2 pending entries, the callback (its Thumb bit from .thumb_func), its data's 4 bytes, the parameter buffer
init_params: .word 0, 2, display_cb, 4, 0x100000
@ SceGxmContextParams: host memory, its size, the VDM ring, the vertex ring, the fragment ring, the fragment USSE ring
ctx_params: .word 0x90800000, 0x1000, 0x90810000, 0x10000, 0x90900000, 0x10000, 0x90910000, 0x10000, 0x90920000, 0x10000, 0
@ SceGxmRenderTargetParams: flags, 960 x 544, 1 scene a frame, no multisampling
rt_params:  .word 0, 960 | (544 << 16), 1, 0, 0
@ SceGxmVertexAttribute: stream 0, offset, F32 (9), 2 components, register; SceGxmVertexStream: stride 16, 16-bit
attributes: .short 0, 0
            .byte 9, 2
            .short 0
            .short 0, 8
            .byte 9, 2
            .short 4
streams:    .short 16, 0
dq_data:    .word 0x90000000, 0x90200000, 0x90400000, 0x90600000
idx:        .short 0, 1, 2, 2, 1, 3
@ x y u v: a triangle, then a quad (two triangles over its four corners)
tri:        .float -0.9, -0.9, 0, 0,   0.9, -0.9, 0, 0,   0.0, 0.9, 0, 0
quad:       .float -0.5, -0.5, 0, 0,   0.5, -0.5, 1, 0,   -0.5, 0.5, 0, 1,   0.5, 0.5, 1, 1
@ x y z v for scene 4 (z in the u attribute)
tri_d:      .float -0.9, -0.9, -0.6, 0,   0.9, -0.9, 0.6, 0,   0.0, 0.9, 0, 0
quad_d:     .float -0.5, -0.5, 0, 0,   0.5, -0.5, 0, 0,   -0.5, 0.5, 0, 0,   0.5, 0.5, 0, 0
@ the texture's texels in Z order (y in bit 0): the word of (x, y) at index part1by1(x) << 1 | part1by1(y)
        .align 4
texels:
        .word 0xFF001010, 0xFFFF3010, 0xFFFF1030, 0xFF003030, 0xFF005010, 0xFFFF7010, 0xFFFF5030, 0xFF007030
        .word 0xFF001050, 0xFFFF3050, 0xFFFF1070, 0xFF003070, 0xFF005050, 0xFFFF7050, 0xFFFF5070, 0xFF007070
        .word 0xFF009010, 0xFFFFB010, 0xFFFF9030, 0xFF00B030, 0xFF00D010, 0xFFFFF010, 0xFFFFD030, 0xFF00F030
        .word 0xFF009050, 0xFFFFB050, 0xFFFF9070, 0xFF00B070, 0xFF00D050, 0xFFFFF050, 0xFFFFD070, 0xFF00F070
        .word 0xFF001090, 0xFFFF3090, 0xFFFF10B0, 0xFF0030B0, 0xFF005090, 0xFFFF7090, 0xFFFF50B0, 0xFF0070B0
        .word 0xFF0010D0, 0xFFFF30D0, 0xFFFF10F0, 0xFF0030F0, 0xFF0050D0, 0xFFFF70D0, 0xFFFF50F0, 0xFF0070F0
        .word 0xFF009090, 0xFFFFB090, 0xFFFF90B0, 0xFF00B0B0, 0xFF00D090, 0xFFFFF090, 0xFFFFD0B0, 0xFF00F0B0
        .word 0xFF0090D0, 0xFFFFB0D0, 0xFFFF90F0, 0xFF00B0F0, 0xFF00D0D0, 0xFFFFF0D0, 0xFFFFD0F0, 0xFF00F0F0
@ the GXP programs (src/isa/usse/gxp.lisp's layout): the header's magic, size (8), flags (20: bit 0 fragment),
@ parameter count (36) and offset (40), varyings (44), primary program count (60) and offset (64), secondary
@ program offset (72) and end (76: none), default uniform words (100), dependent sampler count (128) and offset
@ (132), container count (144) and offset (148); an offset counts from its own field; 16-byte parameters. Their
@ USSE words come from src/isa/usse/asm.lisp (usse-assemble) and are listed after each word:
@ the vertex program: O0-O3 the position (PA0 PA1, 0, 1), O4 O5 texture coordinate 0 (PA4 PA5)
        .align 4
gxp_v:  .word 0x00505847, 0, gxp_v_end - gxp_v, 0, 0, 0, 0, 0, 0, 2, gxp_v_params - (gxp_v + 40)
        .word gxp_v_vary - (gxp_v + 44), 0, 0, 0, 4, gxp_v_code - (gxp_v + 64), 0, 0, 0
        .space 152 - 80
gxp_v_params:
        .word name_pos - .
        .byte 0x00, 0x04, 11, 0
        .word 1, 0
        .word name_tc - .
        .byte 0x00, 0x04, 14, 0
        .word 1, 4
@ vo1 0 (no colour, fog or point size), vo2 1 (texture coordinate 0: two components)
gxp_v_vary:
        .word 0, 0, 0, 0, 0, 1
gxp_v_code:
        .quad 0x3800052183000000        @ vmov.f32 o0.xy, pa0.xy
        .quad 0x3802052181040000        @ vmov.f32 o2.x, #0
        .quad 0x3802052182040040        @ vmov.f32 o3.x, #1
        .quad 0x3800052183080080        @ vmov.f32 o4.xy, pa4.xy
name_pos:   .asciz "position"
name_tc:    .asciz "texcoord"
        .align 2
gxp_v_end:
@ vertex program d: as the first, with O2 (z) from PA4 (the second attribute's u)
        .align 4
gxp_vd: .word 0x00505847, 0, gxp_vd_end - gxp_vd, 0, 0, 0, 0, 0, 0, 2, gxp_vd_params - (gxp_vd + 40)
        .word gxp_vd_vary - (gxp_vd + 44), 0, 0, 0, 4, gxp_vd_code - (gxp_vd + 64), 0, 0, 0
        .space 152 - 80
gxp_vd_params:
        .word name_pos - .
        .byte 0x00, 0x04, 11, 0
        .word 1, 0
        .word name_tc - .
        .byte 0x00, 0x04, 14, 0
        .word 1, 4
gxp_vd_vary:
        .word 0, 0, 0, 0, 0, 1
gxp_vd_code:
        .quad 0x3800052183000000        @ vmov.f32 o0.xy, pa0.xy
        .quad 0x3800052181040080        @ vmov.f32 o2.x, pa4.x
        .quad 0x3802052182040040        @ vmov.f32 o3.x, #1
        .quad 0x3800052183080080        @ vmov.f32 o4.xy, pa4.xy
        .align 2
gxp_vd_end:
@ fragment program a: no input; PA0-PA3 the colour (1.0, 128/255, 64/255, 1.0: each exact as a byte, (255, 128,
@ 64, 255) on every device), the F32 output (type 0, register 0)
        .align 4
gxp_fa: .word 0x00505847, 0, gxp_fa_end - gxp_fa, 0, 0, 1, 0, 0, 0, 0, 0
        .word gxp_fa_vary - (gxp_fa + 44), 0, 0, 0, 4, gxp_fa_code - (gxp_fa + 64), 0, 0, 0
        .space 152 - 80
@ the output register (8), its type (10), no input descriptor (12)
gxp_fa_vary:
        .word 0, 0, 0, 0, 0
gxp_fa_code:
        .quad 0xFC20F1C200000000        @ limm pa0, #0x3F800000
        .quad 0xFC20F18200208081        @ limm pa1, #0x3F008081
        .quad 0xFC20F14200408081        @ limm pa2, #0x3E808081
        .quad 0xFC20F1C200600000        @ limm pa3, #0x3F800000
        .align 2
gxp_fa_end:
@ fragment program d: as a, the colour (64/255, 128/255, 1.0, 1.0)
        .align 4
gxp_fd: .word 0x00505847, 0, gxp_fd_end - gxp_fd, 0, 0, 1, 0, 0, 0, 0, 0
        .word gxp_fd_vary - (gxp_fd + 44), 0, 0, 0, 4, gxp_fd_code - (gxp_fd + 64), 0, 0, 0
        .space 152 - 80
gxp_fd_vary:
        .word 0, 0, 0, 0, 0
gxp_fd_code:
        .quad 0xFC20F14200008081        @ limm pa0, #0x3E808081
        .quad 0xFC20F18200208081        @ limm pa1, #0x3F008081
        .quad 0xFC20F1C200400000        @ limm pa2, #0x3F800000
        .quad 0xFC20F1C200600000        @ limm pa3, #0x3F800000
        .align 2
gxp_fd_end:
@ fragment program b: texture coordinate 0 into PA0 PA1 (F32), the texture of its sampler (unit 0, a dependent
@ sampler in SA2) read there into PA0-PA3 as F32, the F32 output
        .align 4
gxp_fb: .word 0x00505847, 0, gxp_fb_end - gxp_fb, 0, 0, 1, 0, 0, 0, 1, gxp_fb_params - (gxp_fb + 40)
        .word gxp_fb_vary - (gxp_fb + 44), 0, 0, 0, 1, gxp_fb_code - (gxp_fb + 64), 0, 0, 0
        .space 128 - 80
        .word 1, gxp_fb_deps - (gxp_fb + 132), 0, 0, 1, gxp_fb_cont - (gxp_fb + 148)
gxp_fb_params:
        .word name_tex - .
        .byte 0x02, 0x04, 0, 0
        .word 1, 0
@ the output register 0, type F32; one input descriptor: texture coordinate 0 (id 0), two components (bits 22-23:
@ 1), F32, no texture read of its own (coordinate field 0xF); one register (size bits 4-5: 1, two words)
gxp_fb_vary:
        .word 0, 0, 0, 1, gxp_fb_in - (gxp_fb_vary + 16)
gxp_fb_in:
        .word 0x0040000F, 0, 0x10, 0
@ container 19 (the base of the dependent samplers' registers): SA0; the dependent sampler: texture 0 in SA2
gxp_fb_cont:
        .short 19, 0, 0, 0
gxp_fb_deps:
        .short 0, 2
gxp_fb_code:
        .quad 0xE000C484C0000080        @ smp.2d.f32 pa0, pa0.xy, sa2 (texture 0)
name_tex:   .asciz "tex"
        .align 2
gxp_fb_end:
@ fragment program c: reads its pixel's colour (flags bit 7: it starts in O0-O3, in the output type F32), PA0-PA3
@ that colour with red and blue swapped, the F32 output
        .align 4
gxp_fc: .word 0x00505847, 0, gxp_fc_end - gxp_fc, 0, 0, 0x81, 0, 0, 0, 0, 0
        .word gxp_fc_vary - (gxp_fc + 44), 0, 0, 0, 4, gxp_fc_code - (gxp_fc + 64), 0, 0, 0
        .space 152 - 80
gxp_fc_vary:
        .word 0, 0, 0, 0, 0
gxp_fc_code:
        .quad 0x3800052241000040        @ vmov.f32 pa0.x, o2.x (F32 register numbers count pairs)
        .quad 0x3800052242000000        @ vmov.f32 pa0.y, o0.y (pa1 := o1)
        .quad 0x3800052241040000        @ vmov.f32 pa2.x, o0.x
        .quad 0x3800052242040040        @ vmov.f32 pa2.y, o2.y (pa3 := o3)
        .align 2
gxp_fc_end:

        .align 2
name_gxm:   .asciz "SceGxm"
name_disp:  .asciz "SceDisplay"
        .align 2
nids_gxm:   .word 0xB0F1E4EC, 0xE84CE5B4, 0x207AF96B, 0xED0F6E25, 0x05032658, 0x2B528462, 0xB7BBA6D5, 0x4ED2E49D
            .word 0xD572D547, 0x8734FF4E, 0x31FF8ABD, 0xAD2F48D9, 0x895DF2E9, 0x29C34DF5, 0xBC059AFC, 0xFE300E2F
            .word 0xEC5C26B5, 0xB98C5B0D, 0xCA9D41D1, 0x14BD831F
ents_gxm:   .word s_init, s_ctx, s_rt, s_surf, s_patch, s_reg, s_vprog, s_fprog
            .word s_tex, s_begin, s_setvp, s_setfp, s_stream, s_settex, s_draw, s_end
            .word s_add, s_finish, s_dsinit, s_depthf
nids_disp:  .word 0x7A410B64, 0x5795E898
ents_disp:  .word s_setfb, s_vblank
@ the import table: the 0x34-byte entries
imp_top:
        .short 0x34, 1, 0, 20, 0, 0
        .word 0, 0xF76B66BD, name_gxm, 0, nids_gxm, ents_gxm, 0, 0, 0, 0
        .short 0x34, 1, 0, 2, 0, 0
        .word 0, 0x5ED8F994, name_disp, 0, nids_disp, ents_disp, 0, 0, 0, 0
imp_end:
own_nids:   .word 0x935CD196
own_ents:   .word main_start
exp_top:
        .short 0x20, 1, 0x8000, 1
        .word 0, 0, 0, 0, own_nids, own_ents
exp_end:
        .align 2
        .globl __sce_modinfo
__sce_modinfo:
        .short 0, 0x101
        .ascii "TestGxm"
        .space 20
        .byte 0
        .word 0, exp_top - seg0, exp_end - seg0, imp_top - seg0, imp_end - seg0
        .word 0x87654321, 0, 0, 0
        .word 0xFFFFFFFF, 0xFFFFFFFF, 0, 0, 0, 0

        .data
        .globl seg1
seg1:
v_ctx:      .word 0
v_rt:       .word 0
v_patcher:  .word 0
v_id:       .word 0
v_vp:       .word 0
v_fpa:      .word 0
v_fpb:      .word 0
v_fpc:      .word 0
v_vpd:      .word 0
v_fpd:      .word 0
v_texture:  .space 16
v_depth:    .space 20
        .align 2
surfaces:   .space 256

@ crotest.s - ctr_cro's program: ldr:ro loading a CRO against a static module, from its IPC.
@ SPDX-License-Identifier: GPL-3.0-or-later
@
@ Two modules of the program's own (their headers and tables laid out below as the CRO format has them,
@ src/sys/ctr/service/cro.lisp): the static module "static" (a CRS) exports "entry" at 44h into its code
@ segment, which is the program's first page (00100000h); the CRO "mod" imports "entry" by name into its .data's
@ first word and points its .data's second word at its own code plus 8 (an internal relocation). The program
@ copies both into heap pages, then: a load before Initialize, Initialize, LoadCRO_New, the .data the load put
@ in place, a CRO that is not one, UnloadCRO and Shutdown. REPORT says "cro: <what> R0 R1 R2".
        .syntax unified
        .arm
        .text
        .include "ctrtest.inc"
        ctr_3dsx_header

        .equ    HEAP, 0x08000000        @ the CRS's buffer, the CRO's, its .data, its .bss: a page each
        .equ    CRS_AT, 0x00800000      @ where each module is shown
        .equ    CRO_AT, 0x00900000

        .macro  word i, value
        ldr     r0, =\value
        str     r0, [r10, #(0x80+4*\i)]
        .endm
        .macro  request
        mov     r0, r11
        svc     0x32
        ldr     r1, [r10, #0x84]
        ldr     r2, [r10, #0x88]
        .endm
        @ LoadCRO_New(the CRO's buffer, CRO_AT, 1000h, .data, 0, 1000h, .bss, 1000h, auto-link 1, fix 0, no CRR; this
        @ process)
        .macro  loadcro fix=0
        word    0, 0x000902C2
        word    1, HEAP+0x1000
        word    2, CRO_AT
        word    3, 0x1000
        word    4, HEAP+0x2000
        word    5, 0
        word    6, 0x1000
        word    7, HEAP+0x3000
        word    8, 0x1000
        word    9, 1
        word    10, \fix
        word    11, 0
        word    12, 0
        word    13, 0xFFFF8001
        request
        .endm

code:   mrc     p15, 0, r10, c13, c0, 3
        mov     r0, #3                  @ ControlMemory(ALLOC, HEAP, 0, 4000h, rw)
        ldr     r1, =HEAP
        mov     r2, #0
        mov     r3, #0x4000
        mov     r4, #3
        svc     0x01
        mov     r2, #0
        report  "ControlMemory, the heap"
        addr    r1, crs                 @ the two images into their buffers
        ldr     r2, =HEAP
        mov     r3, #(crs_end-crs)
        mov     lr, pc
        b       copy
        addr    r1, cro
        ldr     r2, =HEAP+0x1000
        mov     r3, #(cro_end-cro)
        mov     lr, pc
        b       copy
        ldr     r1, ldrname
        ldr     r2, ldrname+4
        mov     r3, #6
        mov     lr, pc
        b       service
        mov     r11, r0
        cmp     r0, #0
        movne   r0, #1
        mov     r1, #0
        mov     r2, #0
        report  "ldr:ro from srv:, a session"

        loadcro
        report  "LoadCRO_New before Initialize"
        word    0, 0x000100C2           @ Initialize(the CRS's buffer, 1000h, CRS_AT; this process)
        word    1, HEAP
        word    2, 0x1000
        word    3, CRS_AT
        word    4, 0
        word    5, 0xFFFF8001
        request
        report  "Initialize"
        loadcro
        report  "LoadCRO_New: the result, the size kept"
        ldr     r3, =HEAP+0x2000
        ldr     r0, [r3]
        ldr     r1, [r3, #4]
        ldr     r2, =CRO_AT
        ldr     r2, [r2, #0x80]
        report  "the CRO's .data: the import, the internal word, its magic"
        ldr     r3, =CRS_AT+0x80        @ the CRS's chain: its next is the CRO
        ldr     r0, [r3, #8]
        ldr     r1, =CRO_AT+0x80
        ldr     r1, [r1, #0x0C]
        mov     r2, #0
        report  "the CRS's next, the CRO's previous"
        ldr     r3, =CRO_AT+(cro_code-cro)   @ its code, called: 1
        mov     lr, pc
        bx      r3
        mov     r1, #0
        mov     r2, #0
        report  "the CRO's code, called"

        word    0, 0x000500C2           @ UnloadCRO(CRO_AT, 0, its buffer; this process)
        word    1, CRO_AT
        word    2, 0
        word    3, HEAP+0x1000
        word    4, 0
        word    5, 0xFFFF8001
        request
        report  "UnloadCRO"
        ldr     r3, =HEAP+0x1000+0x80   @ the image back to file offsets: its name field and segment table
        ldr     r0, [r3, #(4*18)]
        ldr     r1, [r3, #(4*12)]
        mov     r2, #0
        report  "the CRO's segment table and code offset fields after the unload"
        ldr     r0, =HEAP+0x1000+(cro_code-cro)   @ the next load's code returns 2: a block of the first must not run
        ldr     r1, =0xE3A00002
        str     r1, [r0]
        loadcro 3                       @ again, fixed at level 3: its tables from the named exports on dropped
        report  "LoadCRO_New at fix level 3: the result, the size kept"
        ldr     r3, =CRO_AT+0x80
        ldr     r0, [r3]
        ldr     r1, [r3, #(4*21)]
        ldr     r2, [r3, #(4*33)]
        report  "its magic, its named exports' and named imports' counts"
        ldr     r3, =CRO_AT+(cro_code-cro)
        mov     lr, pc
        bx      r3
        mov     r1, #0
        mov     r2, #0
        report  "the code of the CRO loaded again at its address, called"
        word    0, 0x000500C2
        word    1, CRO_AT
        word    2, 0
        word    3, HEAP+0x1000
        word    4, 0
        word    5, 0xFFFF8001
        request
        report  "UnloadCRO of the fixed one"
        ldr     r0, =HEAP+0x1000+0x80   @ a CRO that is not one: its magic broken
        ldr     r1, =0x31524F43
        str     r1, [r0]
        loadcro
        report  "LoadCRO_New of a broken CRO"
        word    0, 0x00080042           @ Shutdown(the CRS's buffer; this process)
        word    1, HEAP
        word    2, 0
        word    3, 0xFFFF8001
        request
        report  "Shutdown"
        svc     0x03

@ r3 bytes from r1 to r2, a word at a time
copy:   ldr     r0, [r1], #4
        str     r0, [r2], #4
        subs    r3, r3, #4
        bgt     copy
        bx      lr

        .balign 4
ldrname: .ascii "ldr:ro\0\0"

@ ---- the static module: "static", exporting "entry" at its code segment's 44h --------------------------------
        .balign 16
crs:    .fill   0x80, 1, 0              @ the hash
        .ascii  "CRO0"                  @ magic
        .long   0, 0, 0                 @ name offset, next, previous
        .long   crs_end-crs, 0, 0, 0    @ file size, .bss, fixed size, 0
        .long   0, 0, 0, 0              @ the tags: unknown, on load, on exit, on unresolved (segment 0 at 0)
        .long   crs_code-crs, 0         @ code
        .long   crs_data-crs, 0         @ data
        .long   crs_name-crs, 7         @ the module's name
        .long   crs_segs-crs, 1         @ segments
        .long   crs_exports-crs, 1      @ named exports
        .long   crs_tree-crs, 0         @ indexed exports
        .long   crs_strings-crs, 6      @ export strings
        .long   crs_tree-crs, 0         @ the export tree
        .long   crs_imports-crs, 0      @ import modules
        .long   crs_imports-crs, 0      @ external relocations
        .long   crs_imports-crs, 0      @ named imports
        .long   crs_imports-crs, 0      @ indexed imports
        .long   crs_imports-crs, 0      @ anonymous imports
        .long   crs_imports-crs, 0      @ import strings
        .long   crs_imports-crs, 0      @ static anonymous
        .long   crs_imports-crs, 0      @ internal relocations
        .long   crs_imports-crs, 0      @ static relocations
crs_code:
crs_name: .asciz "static"
        .balign 4
crs_segs: .long 0x00100000, 0x1000, 0   @ code: the program's first page, where it is
crs_exports: .long crs_entry-crs, (0x44<<4)|0
crs_tree:
crs_strings:
crs_entry: .asciz "entry"
        .balign 4
crs_imports:
crs_data:
crs_end:

@ ---- the CRO: "mod", importing "entry" into .data's first word ---------------------------------------------------
        .balign 16
cro:    .fill   0x80, 1, 0
        .ascii  "CRO0"
        .long   0, 0, 0
        .long   cro_end-cro, 0, 0, 0
        .long   0, 0, 0, 0              @ on unresolved: segment 0 at 0
        .long   cro_code-cro, 0x10
        .long   cro_data-cro, 8
        .long   cro_name-cro, 4
        .long   cro_segs-cro, 2
        .long   cro_exports-cro, 0
        .long   cro_exports-cro, 0
        .long   cro_exports-cro, 0
        .long   cro_exports-cro, 0
        .long   cro_exports-cro, 0      @ import modules
        .long   cro_external-cro, 1     @ external relocations
        .long   cro_named-cro, 1        @ named imports
        .long   cro_strings-cro, 0      @ indexed imports
        .long   cro_strings-cro, 0      @ anonymous imports
        .long   cro_strings-cro, 6      @ import strings
        .long   cro_static_anon-cro, 0  @ static anonymous
        .long   cro_internal-cro, 1     @ internal relocations
        .long   cro_static-cro, 0       @ static relocations
cro_code: .long 0xE3A00001, 0xE12FFF1E, 0, 0   @ mov r0, #1; bx lr, and room
cro_name: .asciz "mod"
cro_segs: .long cro_code-cro, 0x10, 0   @ code
        .long   cro_data-cro, 8, 2      @ .data
cro_exports:
cro_external:                           @ .data's word 0 to the import, absolute; the batch ends here
        .long   (0<<4)|1
        .byte   2, 1, 0, 0
        .long   0
cro_named: .long cro_entry-cro, cro_external-cro
cro_strings:
cro_entry: .asciz "entry"
        .balign 4
cro_static_anon:
cro_internal:                           @ .data's word 1 to the code segment plus 8, absolute
        .long   (4<<4)|1
        .byte   2, 0, 0, 0
        .long   8
cro_static:
cro_data: .long 0x11111111, 0x22222222
cro_end:

        ctr_service_routines
        ctr_report_routines cro
        .ltorg
code_end:
        .long   0                       @ the rodata: a word, so the segment has a page
ro_end:

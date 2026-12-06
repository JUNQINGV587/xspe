/* SPDX-License-Identifier: GPL-3.0-or-later */
/* the loader tests' modules: a text segment at BASE (0 for lib.s, 0x81000000 for main.s), the data on the next page */
PHDRS { text PT_LOAD FLAGS(5); data PT_LOAD FLAGS(6); }
SECTIONS {
    . = BASE;
    .text : { *(.text*) *(.rodata*) } :text
    . = ALIGN(0x1000);
    .data : { *(.data*) } :data
    .bss (NOLOAD) : { *(.bss*) } :data
    /DISCARD/ : { *(.ARM.exidx*) *(.comment) }
}

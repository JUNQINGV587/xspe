;;;; params.lisp - the PS Vita's memory map in the core's flat 4 GiB, and its clock.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Vita's ARM cores address 32 bits, so the guest's space is the core's
;;;; flat 4 GiB (src/core/mem.lisp) as it is. Where the console's kernel puts
;;;; things, the machine does: a game's eboot.bin is an ET_SCE_EXEC module
;;;; linked at 0x81000000 and stays there (a relocatable one, homebrew's
;;;; ET_SCE_RELEXEC, goes there too) [VITADEVWIKI "SELF"; SCARLETNX
;;;; src/vita/loader/image.h, VITA_LOAD_BASE]; user memory follows it. The rest
;;;; is this machine's choice, after ScarletNX's runtime
;;;; (src/vita/runtime/process.h) where it has one:
;;;;
;;;;   #x60000000  lib's staging area (src/lib/util.lisp): files read whole at
;;;;               load, below the modules
;;;;   #x71000000  the modules a game ships (sce_module/*.suprx), 16 MiB each,
;;;;               as ScarletNX's runtime places them (main.c, play)
;;;;   #x80000000  the kit's thunks: addresses where no code is fetched (an
;;;;               import bound to the HLE, an unknown import, a guest call's
;;;;               return), 16 bytes each, 1 MiB (cpu.lisp)
;;;;   #x80100000  the kernel's data: the threads' TLS areas (4 KiB each), the
;;;;               variables the HLE exports, names; to #x80800000
;;;;   #x81000000  the eboot
;;;;   #x82000000  user memory, to #xA0000000: memory blocks (main memory),
;;;;               thread stacks; past the eboot instead, on the next MiB,
;;;;               when its segments reach that far (a large .bss)
;;;;               [SCARLETNX src/vita/runtime/process.c]
;;;;   #xA0000000  CDRAM, 128 MiB: the memory blocks of type
;;;;               SCE_KERNEL_MEMBLOCK_TYPE_USER_CDRAM_RW (ScarletNX has it at
;;;;               0x60000000, where the staging area is here)
;;;;
;;;; The clock: the Cortex-A9 cores run at 444 MHz by default (a game may ask
;;;; for 333 or 500 with scePowerSetArmClockFrequency); the guest's time is
;;;; the instructions run on that clock, one an instruction, as a model of an
;;;; in-order core's average [VITADEVWIKI "ScePower"].

(in-package :sys.vita)

(defconstant +module-base+ #x71000000)
(defconstant +module-slot+ #x01000000)
(defconstant +module-end+ #x80000000)
(defconstant +thunk-base+ #x80000000)
(defconstant +thunk-size+ #x00100000)
(defconstant +kdata-base+ #x80100000)
(defconstant +kdata-end+ #x80800000)
(defconstant +eboot-base+ #x81000000)
(defconstant +eboot-end+ #x82000000)
(defconstant +user-base+ #x82000000)
(defconstant +user-end+ #xA0000000)
(defconstant +cdram-base+ #xA0000000)
(defconstant +cdram-end+ #xA8000000)

;; the guest's clock: instructions a second, a microsecond
(defconstant +cpu-hz+ 444000000)
(defconstant +insns-per-usec+ 444)

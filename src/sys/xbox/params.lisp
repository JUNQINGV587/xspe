;;;; params.lisp - the Xbox's memory map and clocks, as the machine and its kernel see them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The retail Xbox [XBOXDEVWIKI] ("Memory"): 64 MiB of RAM at physical 0;
;;;; the NV2A's registers at FD000000h (16 MiB), the APU's at FE800000h
;;;; (512 KiB), the AC97's at FEC00000h, the flash at FF000000h. The kernel
;;;; maps RAM at 80000000h too ("Boot Process": its page directory maps the
;;;; first 256 MiB of RAM at 0 and at 80000000h): the addresses of the
;;;; contiguous memory, which the CPU and the GPU both use.
;;;;
;;;; The machine has no paging (src/isa/i386 is a flat program): a guest
;;;; address below 64 MiB is its physical address, the program's and its
;;;; allocations' (the kernel gives virtual memory from the physical pages,
;;;; one for one), and 80000000h + P is RAM's byte P again (core's
;;;; HOST-FMEM-ALIAS, mem.lisp). The kernel's own data (its structures, the
;;;; exports that are data, the threads' kernel objects) is the +KERNEL-SIZE+
;;;; below RAM's top MiB (the GPU's), at its 80000000h addresses, as the console's
;;;; kernel is at 80010000h; the kernel's calls are a page that holds no
;;;; code (+TRAP-BASE+, cpu.lisp).

(in-package :sys.xbox)

(defconstant +page+ 4096)
(defconstant +ram-size+ #x4000000)                ; 64 MiB, retail
(defconstant +ram-pages+ (floor +ram-size+ +page+))
(defconstant +ram-mirror+ #x80000000)             ; RAM again, the contiguous memory's addresses
(defconstant +phys-mask+ #x7FFFFFFF)              ; MmGetPhysicalAddress of either view, within RAM
(defconstant +nv2a-base+ #xFD000000)
(defconstant +nv2a-size+ #x1000000)
(defconstant +apu-base+ #xFE800000)
(defconstant +apu-size+ #x80000)
(defconstant +aci-base+ #xFEC00000)
(defconstant +aci-size+ #x1000)
(defconstant +flash-base+ #xFF000000)

;; RAM's top 1 MiB is kept for the GPU's instance memory (MmClaimGpuInstanceMemory, sys/xbox/kernel);
;; the kernel's part is the MiB below it (physical 3E00000h), addressed at 80000000h + its physical address
(defconstant +gpu-instance-size+ #x100000)
(defconstant +kernel-size+ #x100000)
(defconstant +kernel-phys+ (- +ram-size+ +gpu-instance-size+ +kernel-size+))
(defconstant +kernel-base+ (+ +ram-mirror+ +kernel-phys+))
;; the kernel's calls: a thunk slot of ordinal N holds +TRAP-BASE+ + 4N; the last page of the kernel's part
(defconstant +trap-base+ (+ +kernel-base+ (- +kernel-size+ +page+)))
(defconstant +trap-count+ 1024)                   ; ordinals 0..511, then the kernel's own returns (cpu.lisp)

;; the CPU: a Pentium III at 733 MHz *(unverified)*; the guest's time is one tick per instruction, at this
;; rate
(defconstant +cpu-hz+ 733333333)
;; the frame: 60 a second (NTSC); a PAL game asks AvSetDisplayMode for 50 (the kernel's)
(defconstant +frame-ticks+ (floor +cpu-hz+ 60))

;; where the loader puts an XBE when its header says nothing else: the image base [XBOXDEVWIKI] ("Xbe")
(defconstant +xbe-base+ #x10000)

;;;; refuse.lisp - the N64 run loop stops when the CPU's description refuses a thing.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Our own program in RDRAM (physical 1000h, run from kseg1): a JR to
;;;; 1_0000_0000h, a target that an HLE build's 32-bit pc cannot hold. The
;;;; VR4300 refuses it (+exc-unsupported+, the gap +vr-gap-pc64+, said one
;;;; time: src/isa/mips/vrdefs.lisp), and N64-RUN stops with *N64-STOP* 3
;;;; after that one step, not at the instruction limit. HLE build only.

(in-package :sys.n64)

(n64-power-on)
(n64-reset)
(mem-write 32 #x1000 (isa-encode 'vr4300 'isa.mips::jr :rs 1))
(mem-write 32 #x1004 0)
(setf (aref (mips-gpr *cpu*) 1) #x100000000)
(mips-reset *cpu* #xA0001000)
(setq *frame-limit* 0 *insn-limit* 100 *cpi* 1)
(n64-run)
(format t "stop ~D insns ~D exc ~D why ~D pc ~X~%"
        *n64-stop* *insns* (mips-exc *cpu*) (mips-why *cpu*) (mips-pc *cpu*))

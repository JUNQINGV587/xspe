;;;; ppci386m.lisp - the PPU on IA-32: the host register map.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The first half of the PPU -> IA-32 pair (the glue is ppci386.lisp): the
;;;; register map must be known before emit.lisp loads. The roles are the
;;;; VR4300's on IA-32 (mipsi386m.lisp): EBP holds the state struct
;;;; (src/isa/ppc/state.lisp). EAX ECX EDX EBX ESI EDI are the plans'
;;;; temporaries, taken in that order, and ESI EDI also the block's hot
;;;; guest register halves: a block whose instructions need five or six
;;;; temporaries at once (the loads with update: an address, the loaded
;;;; halves and the updated register) takes them, a block that needs four
;;;; keeps two guest halves in them (emit.lisp, rec-choose-hot). SETcc
;;;; writes only EAX ECX EDX EBX, which have a byte form (emit.lisp,
;;;; rec-temp-byte). EAX ECX EDX are what a cdecl call may clobber. The
;;;; SPU's map (spui386m.lisp) shares the temporaries.
;;;;
;;;; There is no membase: guest memory is one displacement, the host
;;;; address of guest address 0 (DOS: 0, the regions of
;;;; tools/ctil/resolute/dos at guest = host), added to the address register
;;;; (emit.lisp, rec-x86-mem).
;;;;
;;;; A PPU GPR is 64 bits; the plans hold it as two halves of 32 bits
;;;; (src/isel/ppci386.lisp): numbers 0-31 the low halves, 32-63 the high
;;;; ones, each a 32-bit word of the state's 64-bit element (:gprs 64,
;;;; :gpr-bits 32; ppci386.lisp's rec-gpr-off). The pc and npc are 64-bit
;;;; slots of which a block writes the low word: a PPU address on this host
;;;; is below 2^32 (the PS3's effective addresses are 32 bits in the HLE).
;;;;
;;;; :slot-bits 16: 65536 slots of the block table (1.3 MiB, block.lisp);
;;;; a DOS machine of 64 to 256 MiB. LEAST-BLOCKING CHOICE, to be confirmed
;;;; (the final report's options): the x86-64 map's 20 bits take 21 MiB.

(in-package :rec)

(define-regmap :ppu
    ((:host :i386)
     (:context ebp)
     (:gpr-alias esi edi)
     (:scratch eax ecx edx ebx esi edi)
     (:gpr-bits 32)
     (:gprs 64)
     (:slot-bits 16))
  :state isa.ppc::ppu)

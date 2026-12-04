;;;; exc.lisp - VAX exceptions and interrupts: the SCB, the stack frames, change mode, the emulation frame.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Exceptions and Interrupts" *(unverified: every fact of this
;;;; file is from memory)*. The system control block (SCB) is a page of
;;;; longword vectors at the physical address SCBB. A vector's bits 31-2 are
;;;; the handler's address (bits 1-0 cleared), bits 1-0 say where it runs:
;;;; 0 on the kernel stack (or the interrupt stack, when it is already
;;;; in use), 1 on the interrupt stack, 2 the writable control store, 3
;;;; UNPREDICTABLE (a halt on most models); 2 and 3 are refused
;;;; (+refused-vector+).
;;;;
;;;; An exception: the new PSL has CUR_MOD kernel, PRV_MOD the old CUR_MOD,
;;;; IS as the vector says (kept 1 when it was 1), IPL unchanged, and CM TP
;;;; FPD DV FU IV T N Z V C 0. The old PSL is pushed on the new stack, then
;;;; the PC (a fault's: the instruction's, which runs again; a trap's: the
;;;; next instruction's), then the parameters: an access control violation
;;;; or translation not valid pushes the virtual address and then the fault
;;;; parameter (mmu.lisp), an arithmetic exception its type code, a change
;;;; mode its code. The handler removes the parameters and leaves with REI
;;;; (sys.lisp), which pops the PC and the PSL.
;;;;
;;;; CHMK, CHME, CHMS, CHMU: the new mode is the more privileged of the
;;;; instruction's mode and the current one, the vector the instruction's
;;;; (#x40, #x44, #x48, #x4C), the stack the new mode's; the code is the
;;;; operand word sign-extended. IPL is kept, IS is 0 (CHMx on the
;;;; interrupt stack is UNPREDICTABLE: sys.lisp refuses it).
;;;;
;;;; The emulation frame (SCB #xC8, #xCC with PSL<FPD>): the instruction's
;;;; operands are evaluated (defvax.lisp), and on the kernel stack the
;;;; processor pushes the PSL, the next instruction's PC, the eight operand
;;;; longwords (the last first: an unused one is 0), the instruction's PC
;;;; and the opcode, which is then at the top [VAXARM], "Instruction
;;;; Emulation" *(unverified: the frame's order)*. The PSL pushed has FPD
;;;; as it was. With FPD set, the instruction's operands are not evaluated
;;;; and the frame is the PSL and the instruction's PC (#xCC).
;;;;
;;;; An interrupt of level L (1-15 software, the bits of SISR; 16-31 the
;;;; machine's, irq and ivec) above PSL<IPL> is taken before an
;;;; instruction: on the interrupt stack, CUR_MOD and PRV_MOD kernel, IPL
;;;; L, the PSL and the PC pushed; a software interrupt clears its SISR bit.
;;;;
;;;; A fault while the exception's frame is pushed (a kernel stack not
;;;; valid) is refused (+refused-nested+), not described yet.

(in-package :isa.vax)

;; the new PSL of an exception from OLD: kernel, PRV = old CUR, IS, IPL kept
(defmacro exc-psl (old is)
  `(logior (ash (bit-field ,old 24 2) 22) (ash ,is 26) (ash (bit-field ,old 16 5) 16)))

;; push a frame longword in the delivery; a fault there is a nested fault
(defmacro frame-push (v)
  `(progn (push32 ,v) (when (/= (vax-exc cpu) 0) (return-from vax-sem 0))))

;; deliver the pending CODE (vax-exc was cleared): the frame, the handler
(defvaxfn exception ((code (unsigned-byte 16)))
  (let* ((off (logand code #x3FC))
         (old (reg psl))
         (vec (phys-rd 32 (wrap 32 (+ (vax-scbb cpu) off))))
         (to (bit-field vec 0 2))
         (pc (if (or (= (bit-at code 12) 1) (= (bit-at code 15) 1)) (vax-npc cpu) (vax-pc cpu))))
    (if (>= to 2)
        (refuse +refused-vector+)
        (let ((new (if (and (>= off #x40) (<= off #x4C))
                       ;; change mode
                       (let ((m (min (bit-field off 2 2) (bit-field old 24 2))))
                         (logior (ash m 24) (ash (bit-field old 24 2) 22) (ash (bit-field old 16 5) 16)))
                       (exc-psl old (logior to (bit-at old 26))))))
          (mcall set-psl new)
          (if (= (bit-at code 15) 1)
              (if (= off #xCC)
                  (progn (frame-push old) (frame-push (vax-pc cpu)))
                  (progn
                    (frame-push old)
                    (frame-push (vax-npc cpu))
                    (let ((i 8))
                      (loop while (> i 0)
                            do (setq i (- i 1))
                               (frame-push (if (< i (vax-nemu cpu)) (aref (vax-emu cpu) i) 0))))
                    (frame-push (vax-pc cpu))
                    (frame-push (vax-opcode cpu))))
              (progn
                (frame-push old)
                (frame-push pc)
                (when (= (bit-at code 14) 1) (frame-push (vax-eva cpu)))
                (when (or (= (bit-at code 13) 1) (= (bit-at code 14) 1)) (frame-push (vax-eparam cpu)))))
          (let ((h (logand vec #xFFFFFFFC)))
            (setf (vax-pc cpu) h (vax-npc cpu) h))
          0))))

;; take the interrupt of level LVL through the SCB offset OFF
(defvaxfn interrupt ((lvl (unsigned-byte 5)) (off (unsigned-byte 16)))
  (let* ((old (reg psl))
         (vec (phys-rd 32 (wrap 32 (+ (vax-scbb cpu) (logand off #x3FC))))))
    (if (>= (bit-field vec 0 2) 2)
        (refuse +refused-vector+)
        (progn
          (mcall set-psl (logior (ash 1 26) (ash lvl 16)))
          (frame-push old)
          (frame-push (vax-pc cpu))
          (let ((h (logand vec #xFFFFFFFC)))
            (setf (vax-pc cpu) h (vax-npc cpu) h))
          0))))

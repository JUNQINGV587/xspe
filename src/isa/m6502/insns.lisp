;;;; insns.lisp - the 6502's documented instructions, every model: loads, stores, arithmetic, logic, shifts, branches, jumps, the stack, flags.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The operations and opcodes of [MCS6500] appendix A ("Instruction list")
;;;; and B, each with the modes of its opcodes (DEFOP, defop.lisp); the
;;;; 65C02's added modes of these operations are here too, marked :cmos
;;;; ([W65C02S] table 5-2). The cycles of each mode are cycle.lisp's and
;;;; defop.lisp's; the instructions that do their own cycles (:none) say
;;;; them here, from [64DOC] "Instruction timing" and, where the 65C02
;;;; differs, [W65C02S] table 5-7.

(in-package :isa.m6502)

;;; ---- loads and stores ([MCS6500] 2.1, 2.2, 7.x) --------------------------------------

(defop lda "Load Accumulator with Memory" :read
    ((:imm #xA9) (:zp #xA5) (:zpx #xB5) (:abs #xAD) (:absx #xBD) (:absy #xB9)
     (:indx #xA1) (:indy #xB1) (:zpi #xB2 :cmos))
  (load-r +ra+ v))

(defop ldx "Load Index Register X from Memory" :read
    ((:imm #xA2) (:zp #xA6) (:zpy #xB6) (:abs #xAE) (:absy #xBE))
  (load-r +rx+ v))

(defop ldy "Load Index Register Y from Memory" :read
    ((:imm #xA0) (:zp #xA4) (:zpx #xB4) (:abs #xAC) (:absx #xBC))
  (load-r +ry+ v))

(defop sta "Store Accumulator in Memory" :write
    ((:zp #x85) (:zpx #x95) (:abs #x8D) (:absx #x9D) (:absy #x99) (:indx #x81) (:indy #x91)
     (:zpi #x92 :cmos))
  (wrap 8 (reg-a)))

(defop stx "Store Index Register X in Memory" :write
    ((:zp #x86) (:zpy #x96) (:abs #x8E))
  (wrap 8 (reg-x)))

(defop sty "Store Index Register Y in Memory" :write
    ((:zp #x84) (:zpx #x94) (:abs #x8C))
  (wrap 8 (reg-y)))

;;; ---- arithmetic and logic ([MCS6500] chapter 2, 3, 7) --------------------------------

(defop adc "Add Memory to Accumulator with Carry" :read
    ((:imm #x69) (:zp #x65) (:zpx #x75) (:abs #x6D) (:absx #x7D) (:absy #x79)
     (:indx #x61) (:indy #x71) (:zpi #x72 :cmos))
  (decimal-cycle ea :adc this-mode)
  (adc-op v))

(defop sbc "Subtract Memory from Accumulator with Borrow" :read
    ((:imm #xE9) (:zp #xE5) (:zpx #xF5) (:abs #xED) (:absx #xFD) (:absy #xF9)
     (:indx #xE1) (:indy #xF1) (:zpi #xF2 :cmos))
  (decimal-cycle ea :sbc this-mode)
  (sbc-op v))

(defop and "AND Memory with Accumulator" :read
    ((:imm #x29) (:zp #x25) (:zpx #x35) (:abs #x2D) (:absx #x3D) (:absy #x39)
     (:indx #x21) (:indy #x31) (:zpi #x32 :cmos))
  (load-r +ra+ (logand (reg-a) v)))

(defop ora "OR Memory with Accumulator" :read
    ((:imm #x09) (:zp #x05) (:zpx #x15) (:abs #x0D) (:absx #x1D) (:absy #x19)
     (:indx #x01) (:indy #x11) (:zpi #x12 :cmos))
  (load-r +ra+ (logior (wrap 8 (reg-a)) v)))

(defop eor "Exclusive-OR Memory with Accumulator" :read
    ((:imm #x49) (:zp #x45) (:zpx #x55) (:abs #x4D) (:absx #x5D) (:absy #x59)
     (:indx #x41) (:indy #x51) (:zpi #x52 :cmos))
  (load-r +ra+ (logxor (wrap 8 (reg-a)) v)))

(defop cmp "Compare Memory and Accumulator" :read
    ((:imm #xC9) (:zp #xC5) (:zpx #xD5) (:abs #xCD) (:absx #xDD) (:absy #xD9)
     (:indx #xC1) (:indy #xD1) (:zpi #xD2 :cmos))
  (compare (reg-a) v))

(defop cpx "Compare Memory and Index X" :read
    ((:imm #xE0) (:zp #xE4) (:abs #xEC))
  (compare (reg-x) v))

(defop cpy "Compare Memory and Index Y" :read
    ((:imm #xC0) (:zp #xC4) (:abs #xCC))
  (compare (reg-y) v))

(defop bit "Test Bits in Memory with Accumulator" :read
    ((:zp #x24) (:abs #x2C) (:zpx #x34 :cmos) (:absx #x3C :cmos))
  (bit-test v))

;;; ---- read-modify-write ([MCS6500] chapter 10) ------------------------------------------

(defop asl "Arithmetic Shift Left" :rmws
    ((:acc #x0A) (:zp #x06) (:zpx #x16) (:abs #x0E) (:absx #x1E))
  (shift-op :asl v))

(defop lsr "Logical Shift Right" :rmws
    ((:acc #x4A) (:zp #x46) (:zpx #x56) (:abs #x4E) (:absx #x5E))
  (shift-op :lsr v))

(defop rol "Rotate Left" :rmws
    ((:acc #x2A) (:zp #x26) (:zpx #x36) (:abs #x2E) (:absx #x3E))
  (shift-op :rol v))

(defop ror "Rotate Right" :rmws
    ((:acc #x6A) (:zp #x66) (:zpx #x76) (:abs #x6E) (:absx #x7E))
  (shift-op :ror v))

(defop inc "Increment Memory by One" :rmw
    ((:zp #xE6) (:zpx #xF6) (:abs #xEE) (:absx #xFE) (:acc #x1A :cmos))
  (step-op 1 v))

(defop dec "Decrement Memory by One" :rmw
    ((:zp #xC6) (:zpx #xD6) (:abs #xCE) (:absx #xDE) (:acc #x3A :cmos))
  (step-op -1 v))

;;; ---- registers ([MCS6500] 7.x, 8.x) ----------------------------------------------------

(defop inx "Increment Index X by One" :imp ((:imp #xE8)) (load-r +rx+ (wrap 8 (+ (reg-x) 1))))
(defop iny "Increment Index Y by One" :imp ((:imp #xC8)) (load-r +ry+ (wrap 8 (+ (reg-y) 1))))
(defop dex "Decrement Index X by One" :imp ((:imp #xCA)) (load-r +rx+ (wrap 8 (- (reg-x) 1))))
(defop dey "Decrement Index Y by One" :imp ((:imp #x88)) (load-r +ry+ (wrap 8 (- (reg-y) 1))))
(defop tax "Transfer Accumulator to Index X" :imp ((:imp #xAA)) (load-r +rx+ (wrap 8 (reg-a))))
(defop tay "Transfer Accumulator to Index Y" :imp ((:imp #xA8)) (load-r +ry+ (wrap 8 (reg-a))))
(defop txa "Transfer Index X to Accumulator" :imp ((:imp #x8A)) (load-r +ra+ (wrap 8 (reg-x))))
(defop tya "Transfer Index Y to Accumulator" :imp ((:imp #x98)) (load-r +ra+ (wrap 8 (reg-y))))
(defop tsx "Transfer Stack Pointer to Index X" :imp ((:imp #xBA)) (load-r +rx+ (wrap 8 (reg s))))
(defop txs "Transfer Index X to Stack Pointer" :imp ((:imp #x9A)) (set-reg s (wrap 8 (reg-x))))

;;; ---- flags ([MCS6500] 3.x) -----------------------------------------------------------

(defop clc "Clear Carry Flag" :imp ((:imp #x18)) (set-reg-field p c 0))
(defop sec "Set Carry Flag" :imp ((:imp #x38)) (set-reg-field p c 1))
(defop cli "Clear Interrupt Disable" :imp ((:imp #x58)) (set-reg-field p i 0))
(defop sei "Set Interrupt Disable" :imp ((:imp #x78)) (set-reg-field p i 1))
(defop cld "Clear Decimal Mode" :imp ((:imp #xD8)) (set-reg-field p d 0))
(defop sed "Set Decimal Mode" :imp ((:imp #xF8)) (set-reg-field p d 1))
(defop clv "Clear Overflow Flag" :imp ((:imp #xB8)) (set-reg-field p v 0))

(defop nop "No Operation" :imp ((:imp #xEA)) nil)

;;; ---- branches ([MCS6500] 4.1, [64DOC] "Relative addressing") ---------------------------
;;;
;;; 2 cycles: the opcode, the offset. Taken: a third reads the next opcode
;;; while the offset is added to PCL, and a fourth reads again with PCH not
;;; yet fixed when the target is on another page. A taken branch that does
;;; not cross polls the interrupts before its second cycle, not its last
;;; [64DOC]: its third cycle latches no poll (BUS-RD-LATE).

(defmacro branch-if (test)
  `(progn
     (fetch 1)
     (when ,test
       (let* ((next (wrap 16 (+ (insn-pc) 2))) (target (wrap 16 (+ next (sext 8 rel)))))
         (if (crossed next target)
             (progn (bus-rd next) (branch-fix-cycle next target))
             (bus-rd-late next))
         (branch-to (pc-rel (sext 8 rel)))))))

;; the fourth cycle of a branch to another page: a read of the target on
;; the old page [64DOC], the 65C02's too [SST65X02]
(defmacro branch-fix-cycle (next target)
  `(bus-rd (logior (logand ,next #xFF00) (logand ,target #xFF))))

(defop bpl "Branch on Result Plus" :none ((:rel #x10)) (branch-if (= (flag n) 0)))
(defop bmi "Branch on Result Minus" :none ((:rel #x30)) (branch-if (= (flag n) 1)))
(defop bvc "Branch on Overflow Clear" :none ((:rel #x50)) (branch-if (= (flag v) 0)))
(defop bvs "Branch on Overflow Set" :none ((:rel #x70)) (branch-if (= (flag v) 1)))
(defop bcc "Branch on Carry Clear" :none ((:rel #x90)) (branch-if (= (flag c) 0)))
(defop bcs "Branch on Carry Set" :none ((:rel #xB0)) (branch-if (= (flag c) 1)))
(defop bne "Branch on Result not Zero" :none ((:rel #xD0)) (branch-if (= (flag z) 0)))
(defop beq "Branch on Result Zero" :none ((:rel #xF0)) (branch-if (= (flag z) 1)))

;;; ---- jumps and subroutines ([MCS6500] 4.0, 8.1; [64DOC]) -------------------------------

(defop jmp "Jump to New Location" :none ((:abs #x4C))
  (fetch 1) (fetch 2)
  (branch-to addr))

;; JMP (a): the NMOS core does not carry into the pointer's high byte, so
;; JMP ($xxFF) reads its high byte from $xx00 [MCS6500] appendix A, "JMP"
;; note; the 65C02 adds the carry and a cycle [W65C02S] table 5-7: it
;; reads the NMOS core's address first, then the carried one [SST65X02]
(defop jmp "Jump to New Location" :none ((:ind #x6C))
  (fetch 1) (fetch 2)
  (feature-case
    (:nmos (let* ((lo (bus-rd addr))
                  (hi (bus-rd (logior (logand addr #xFF00) (wrap 8 (+ addr 1))))))
             (branch-to (logior lo (ash hi 8)))))
    (t (let ((lo (bus-rd addr)))
         (bus-rd (logior (logand addr #xFF00) (wrap 8 (+ addr 1))))
         (let ((hi (bus-rd (+ addr 1))))
           (branch-to (logior lo (ash hi 8))))))))

;; JSR: the return address pushed is the JSR's last byte, the high byte
;; first; the operand's high byte is read last [64DOC]
(defop jsr "Jump to New Location Saving Return Address" :none ((:abs #x20))
  (fetch 1)
  (stack-rd)
  (let ((ret (wrap 16 (+ (insn-pc) 2))))
    (push-byte (ash ret -8))
    (push-byte (wrap 8 ret)))
  (fetch 2)
  (branch-to addr))

(defop rts "Return from Subroutine" :none ((:imp #x60))
  (fetch 1)
  (stack-rd)
  (let* ((lo (pull-byte)) (hi (pull-byte)) (ret (logior lo (ash hi 8))))
    (bus-rd ret)
    (branch-to (+ ret 1))))

(defop rti "Return from Interrupt" :none ((:imp #x40))
  (fetch 1)
  (stack-rd)
  (set-p-pulled (pull-byte))
  (let* ((lo (pull-byte)) (hi (pull-byte)))
    (branch-to (logior lo (ash hi 8)))))

;;; ---- the stack ([MCS6500] 8.x) --------------------------------------------------------

(defop pha "Push Accumulator on Stack" :imp ((:imp #x48)) (push-byte (wrap 8 (reg-a))))
(defop php "Push Processor Status on Stack" :imp ((:imp #x08)) (push-byte (p-pushed 1)))

(defop pla "Pull Accumulator from Stack" :imp ((:imp #x68))
  (stack-rd)
  (load-r +ra+ (pull-byte)))

(defop plp "Pull Processor Status from Stack" :imp ((:imp #x28))
  (stack-rd)
  (set-p-pulled (pull-byte)))

;;; ---- BRK and the interrupt sequence ([MCS6500] 9.x, [64DOC] "BRK") ----------------------
;;;
;;; BRK and an interrupt share their cycles: two reads, PCH, PCL and P
;;; pushed, I set, the vector read. BRK skips its padding byte (the
;;; address pushed is BRK's + 2) and pushes B = 1. Which vector is read is
;;; decided before P is pushed: an NMI edge seen by the PCL push sends the
;;; sequence to the NMI vector, a BRK or an IRQ included ([64DOC]
;;; "interrupt hijacking" *(unverified on the 65C02)*; [ACCURACYCOIN] "NMI
;;; Overlap BRK", "NMI Overlap IRQ"). The sequence polls no interrupt at
;;; its end, so the handler's first instruction runs before another one
;;; ([NESDEV] "CPU interrupts"). The 65C02 clears D [W65C02S] 7.x.

(defconstant +vector-nmi+ #xFFFA)
(defconstant +vector-reset+ #xFFFC)
(defconstant +vector-irq+ #xFFFE)

(defmacro interrupt-sequence (ret b)
  `(let ((ret ,ret))
     (push-byte (ash ret -8))
     (push-byte (wrap 8 ret))
     (let ((vec (if (/= (m6502-nmi cpu) 0)
                    (progn (setf (m6502-nmi cpu) 0) +vector-nmi+)
                    +vector-irq+)))
       (push-byte (p-pushed ,b))
       (set-reg-field p i 1)
       (feature-case (:cmos (set-reg-field p d 0)))
       (let* ((lo (bus-rd vec)) (hi (bus-rd (+ vec 1))))
         (branch-to (logior lo (ash hi 8))))
       ;; no poll at the sequence's end
       (set-reg ipoll 0))))

(defop brk "Force Break" :none ((:imp #x00))
  (fetch 1)
  (interrupt-sequence (wrap 16 (+ (insn-pc) 2)) 1))

;;;; cmos.lisp - the 65C02's own instructions: BRA, PHX..PLY, STZ, TSB, TRB, BIT #, JMP (a,X), the bit operations, WAI, STP, its NOPs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The operations the CMOS core adds to the NMOS one [W65C02S] table 5-2
;;;; (the new modes of the old operations are in insns.lisp, marked :cmos):
;;;; every 65C02 model has them. RMB, SMB, BBR and BBS are Rockwell's
;;;; [R65C02] and WDC's (:bitops); WAI and STP are WDC's (:wai-stp). The
;;;; 65C02 defines every opcode: what a model does not use is a NOP of a
;;;; fixed length and cycle count, which the parts do not share. The NOPs
;;;; and the bus cycles of the instructions below are [SST65X02]'s, which
;;;; the data sheets agree with in length and count, except one: the data
;;;; gives 5C, DC and FC 4 cycles, where [W65C02S] table 5-7 gives 5C 8.

(in-package :isa.m6502)

;;; ---- branch, stack, store zero ([W65C02S] table 5-2) --------------------------------

(defop (bra :cmos) "Branch Always" :none ((:rel #x80)) (branch-if t))

(defop (phx :cmos) "Push Index X on Stack" :imp ((:imp #xDA)) (push-byte (wrap 8 (reg-x))))
(defop (phy :cmos) "Push Index Y on Stack" :imp ((:imp #x5A)) (push-byte (wrap 8 (reg-y))))

(defop (plx :cmos) "Pull Index X from Stack" :imp ((:imp #xFA))
  (stack-rd)
  (load-r +rx+ (pull-byte)))

(defop (ply :cmos) "Pull Index Y from Stack" :imp ((:imp #x7A))
  (stack-rd)
  (load-r +ry+ (pull-byte)))

(defop (stz :cmos) "Store Zero in Memory" :write
    ((:zp #x64) (:zpx #x74) (:abs #x9C) (:absx #x9E))
  0)

;;; ---- test and set or reset bits: Z from A and the byte, before the write ----------------

(defop (tsb :cmos) "Test and Set Memory Bits with Accumulator" :rmw ((:zp #x04) (:abs #x0C))
  (set-reg-field p z (b2i (= (logand (reg-a) v) 0)))
  (logior v (wrap 8 (reg-a))))

(defop (trb :cmos) "Test and Reset Memory Bits with Accumulator" :rmw ((:zp #x14) (:abs #x1C))
  (set-reg-field p z (b2i (= (logand (reg-a) v) 0)))
  (logand v (wrap 8 (lognot (reg-a)))))

;; BIT #: Z only; N and V are not the immediate byte's [W65C02S] table 5-2 note
(defop (bit :cmos) "Test Bits in Memory with Accumulator" :read ((:imm #x89))
  (set-reg-field p z (b2i (= (logand (reg-a) v) 0))))

;; JMP (a,X): the pointer at a+X, with the carry; a third read of the
;; operand's first byte while X is added [SST65X02]
(defop (jmp :cmos) "Jump to New Location" :none ((:absxi #x7C))
  (fetch 1) (fetch 2) (fetch 1)
  (let* ((ptr (wrap 16 (+ addr (reg-x)))) (lo (bus-rd ptr)) (hi (bus-rd (+ ptr 1))))
    (branch-to (logior lo (ash hi 8)))))

;;; ---- the bit operations of [R65C02] (:bitops) -----------------------------------------
;;;
;;; RMBn, SMBn zp: a read-modify-write of the 65C02's (read, read, write).
;;; BBRn, BBSn zp,rel: the opcode, the address, the byte read twice, the
;;; offset; when taken, the next opcode read once, twice when the target is
;;; on another page [SST65X02].

(defmacro bit-branch (test)
  `(let ((v (bus-rd (zpa zp))))
     (bus-rd (zpa zp))
     (fetch 2)
     (when ,test
       (let* ((next (wrap 16 (+ (insn-pc) 3))) (target (wrap 16 (+ next (sext 8 rel)))))
         (bus-rd next)
         (when (crossed next target) (bus-rd next))
         (branch-to target)))))

(defmacro defbitops ()
  (flet ((sym (s n) (intern (format nil "~A~D" s n) :isa.m6502)))
    `(progn
       ,@(loop for n below 8 append
               `((defop (,(sym "RMB" n) :bitops) ,(format nil "Reset Memory Bit ~D" n) :rmw
                     ((:zp ,(+ #x07 (* 16 n))))
                   (logand v ,(logxor #xFF (ash 1 n))))
                 (defop (,(sym "SMB" n) :bitops) ,(format nil "Set Memory Bit ~D" n) :rmw
                     ((:zp ,(+ #x87 (* 16 n))))
                   (logior v ,(ash 1 n)))
                 (defop (,(sym "BBR" n) :bitops) ,(format nil "Branch on Bit ~D Reset" n) :none
                     ((:zprel ,(+ #x0F (* 16 n))))
                   (fetch 1)
                   (bit-branch (= (logand v ,(ash 1 n)) 0)))
                 (defop (,(sym "BBS" n) :bitops) ,(format nil "Branch on Bit ~D Set" n) :none
                     ((:zprel ,(+ #x8F (* 16 n))))
                   (fetch 1)
                   (bit-branch (/= (logand v ,(ash 1 n)) 0))))))))

(defbitops)

;;; ---- WAI and STP ([W65C02S] 7.x, :wai-stp) --------------------------------------------
;;;
;;; 3 cycles [W65C02S] table 5-7, then the CPU halts: WAI until an IRQ or an
;;; NMI (exec.lisp), STP until a reset. *(unverified: the third cycle's bus;
;;; [SST65X02] has no cases of CB and DB on the W65C02S)*

(defop (wai :wai-stp) "Wait for Interrupt" :none ((:imp #xCB))
  (fetch 1) (io)
  (setf (m6502-halt cpu) +halt-wai+))

(defop (stp :wai-stp) "Stop the Clock" :none ((:imp #xDB))
  (fetch 1) (io)
  (setf (m6502-halt cpu) +halt-stp+))

;;; ---- the unused opcodes: NOPs [SST65X02] ---------------------------------------------
;;;
;;; 1 byte, 1 cycle: every xxxx0011 and xxxx1011 but CB and DB of the
;;; W65C02S (WAI, STP). 2 bytes: x2 (2 cycles), 44 (3, a read of zp),
;;; 54 D4 F4 (4, as zp,X). 3 bytes, 4 cycles: 5C DC FC (a second read of
;;; the last byte). Without WAI and STP: CB is 1 byte and 2 cycles, DB 2
;;; bytes and 4 (as zp,X). Without the bit operations, as the columns 4
;;; and C: x7 is 2 bytes, read as zp (3 cycles) where x is even and as zp,X
;;; (4) where odd; xF is 3 bytes, 3 cycles where x is even and 4 (a second
;;; read of the last byte) where odd.

(defmacro defnops1 ()
  `(defop (nop :cmos) "No Operation (1 byte, 1 cycle)" :none
       ,(loop for hi below 16 append
              (loop for lo in '(#x03 #x0B)
                    for op = (+ (* 16 hi) lo)
                    unless (member op '(#xCB #xDB))
                      collect `(:imp ,op)))
     nil))

(defnops1)

(defop (nop :cmos (not :wai-stp)) "No Operation (1 byte, 2 cycles)" :imp ((:imp #xCB)) nil)

(defop (nop :cmos) "No Operation (reads its operand)" :read
    ((:imm #x02) (:imm #x22) (:imm #x42) (:imm #x62) (:imm #x82) (:imm #xC2) (:imm #xE2)
     (:zp #x44) (:zpx #x54) (:zpx #xD4) (:zpx #xF4) (:zpx #xDB (not :wai-stp)))
  nil)

(defop (nop :cmos) "No Operation (3 bytes, 4 cycles)" :none
    ((:abs #x5C) (:abs #xDC) (:abs #xFC))
  (fetch 1) (fetch 2) (fetch 2))

(defmacro defnops-bitops ()
  `(progn
     (defop (nop :cmos (not :bitops)) "No Operation (reads zero page)" :read
         ,(loop for n below 16
                collect `(,(if (evenp n) :zp :zpx) ,(+ #x07 (* 16 n))))
       nil)
     (defop (nop :cmos (not :bitops)) "No Operation (3 bytes, 3 cycles)" :none
         ,(loop for n below 16 by 2 collect `(:abs ,(+ #x0F (* 16 n))))
       (fetch 1) (fetch 2))
     (defop (nop :cmos (not :bitops)) "No Operation (3 bytes, 4 cycles)" :none
         ,(loop for n from 1 below 16 by 2 collect `(:abs ,(+ #x0F (* 16 n))))
       (fetch 1) (fetch 2) (fetch 2))))

(defnops-bitops)

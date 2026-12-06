;;;; cycle.lisp - the bus cycles of the 6502 family: reads, writes, the stack, and the addressing modes, cycle by cycle.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every cycle of an NMOS 6502 is a bus cycle, a read or a write ([64DOC]
;;;; "6510 Instruction Timing": "the processor does either a read or a write
;;;; on every clock cycle"), and software sees them: a read of an I/O
;;;; register acknowledges it, so the "dummy" reads and writes of the
;;;; indexed and read-modify-write modes are part of the behaviour (the C64's
;;;; INC $D019 acknowledges the VIC's interrupt with its dummy write). So the
;;;; description says each cycle, in order:
;;;;
;;;;   (bus-rd a)        a read cycle at logical address A -> the byte
;;;;   (bus-wr a v)      a write cycle
;;;;   (bus-rd-late a)   a read cycle that does not poll the interrupt lines
;;;;                     (a taken branch's third cycle, [64DOC] "branch")
;;;;   (fetch k)         the read of instruction byte K (at pc + K): without a
;;;;                     bus its value is the instruction word's (the step
;;;;                     read the word ahead: exec.lisp); on a machine's bus
;;;;                     the byte read goes into the operand field
;;;;                     (defop.lisp M6502-FETCH-FIELDS)
;;;;   (push-byte v)     a stack write at $0100 + S, then S - 1
;;;;   (pull-byte)       S + 1, then a stack read
;;;;   (stack-rd)        a read at $0100 + S that moves nothing
;;;;   (io)              an internal cycle with no access (none on the NMOS
;;;;                     core; the HuC6280's and the 65C816's have them)
;;;;
;;;; Each counts one cycle (cyc) and latches the interrupt poll (TICK): the
;;;; 6502 samples IRQ and NMI at the end of each cycle, and an instruction
;;;; takes the interrupt when the sample before its last cycle said so
;;;; [64DOC]. A logical address reaches the bus as the model's pins have it
;;;; (BUS-ADDRESS: the 6507's 13 lines; the HuC6280's MPR banking), and the
;;;; 6510's port answers at $0000 and $0001 (PORT-READ, PORT-WRITE).
;;;;
;;;; Without a machine's bus (bus.lisp) the cycles are accesses of the flat
;;;; memory: a read whose value nothing uses is no access at all, and isel
;;;; reads a body as its values. With a bus every cycle is a call of the
;;;; machine's functions, in the order the hardware makes them.
;;;;
;;;; The addressing modes ([MCS6500] chapter 5 and 6, [64DOC] "Addressing
;;;; modes") give an effective address from the operand fields of the
;;;; instruction word (imm, zp, addr, rel: defop.lisp) and the cycles that
;;;; form it; the access (read, write, read-modify-write) is defop.lisp's.

(in-package :isa.m6502)

;;; ---- one cycle -------------------------------------------------------------------

;; the condition the step takes an interrupt on: an NMI edge seen, or the
;; IRQ line asserted while I is clear; never on the 6507, whose IRQ and NMI
;; are not bonded out [MOS6507]
(defmacro int-wanted ()
  `(feature-case
     (:no-int 0)
     (t (b2i (or (/= (m6502-nmi cpu) 0)
                 (and (/= (m6502-irq cpu) 0) (= (flag i) 0)))))))

;; the bookkeeping of one cycle: the poll latched, the cycle counted
(defmacro tick ()
  `(progn (set-reg ipoll (int-wanted))
          (set-reg cyc (wrap 64 (+ (reg cyc) 1)))
          nil))

;; a cycle that leaves the poll as it was
(defmacro tick-late ()
  `(progn (set-reg cyc (wrap 64 (+ (reg cyc) 1))) nil))

;; logical address A (16 bits) on the bus
(defmacro bus-address (a)
  `(feature-case
     (:a13 (wrap 13 ,a))                          ; [MOS6507]: A0-A12
     (t ,a)))

;; the 6510's port [MOS6510]: $0000 reads the direction register, $0001 the
;; output latch on the output pins and the machine's input on the others
(defmacro port-read (a v)
  `(feature-case
     (:port (cond ((= ,a 0) (m6502-ddr cpu))
                  ((= ,a 1) (logior (logand (m6502-por cpu) (m6502-ddr cpu))
                                    (logand (m6502-pin cpu) (wrap 8 (lognot (m6502-ddr cpu))))))
                  (t ,v)))
     (t ,v)))

(defmacro port-write (a v)
  `(feature-case
     (:port (cond ((= ,a 0) (setf (m6502-ddr cpu) ,v))
                  ((= ,a 1) (setf (m6502-por cpu) ,v))))
     (t nil)))

;; on a machine's bus, a read cycle held while RDY is low: the machine's read of address G again each cycle, the
;; address held [MCS6500] "Ready"; HELD says whether it was (state.lisp). No bus, no RDY: nothing
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rdy-hold-forms (g)
    (when *m6502-bus*
      `((setf (m6502-held cpu) 0)
        (loop while (= (m6502-rdy cpu) 0) do
          (setf (m6502-held cpu) 1)
          (set-reg cyc (wrap 64 (+ (reg cyc) 1)))
          (mem 8 (bus-address ,g)))))))

(defmacro bus-rd (a)
  (let ((g (gensym "A")))
    `(let ((,g (wrap 16 ,a)))
       ,@(rdy-hold-forms g)
       (tick)
       (port-read ,g (mem 8 (bus-address ,g))))))

(defmacro bus-rd-late (a)
  (let ((g (gensym "A")))
    `(let ((,g (wrap 16 ,a)))
       ,@(rdy-hold-forms g)
       (tick-late)
       (port-read ,g (mem 8 (bus-address ,g))))))

(defmacro bus-wr (a v)
  (let ((g (gensym "A")) (gv (gensym "V")))
    `(let ((,g (wrap 16 ,a)) (,gv ,v))
       (tick)
       (set-mem 8 (bus-address ,g) ,gv)
       (port-write ,g ,gv)
       nil)))

(defmacro io ()
  `(progn (tick) ,@(and *m6502-bus* '((m6502-bus-idle))) nil))

;; instruction byte K's read cycle: its value is the word's (fields); on a bus DEFOP makes it set the field
(defmacro fetch (k)
  `(progn (bus-rd (+ (insn-pc) ,k)) nil))

;;; ---- the stack ([MCS6500] 8.1: page 1, S post-decremented by a push) ---------------

(defmacro stack-address (&optional (s '(reg s)))
  `(logior #x100 (wrap 8 ,s)))

(defmacro push-byte (v)
  `(progn (bus-wr (stack-address) ,v)
          (set-reg s (wrap 8 (- (reg s) 1)))
          nil))

(defmacro pull-byte ()
  `(progn (set-reg s (wrap 8 (+ (reg s) 1)))
          (bus-rd (stack-address))))

(defmacro stack-rd ()
  `(progn (bus-rd (stack-address)) nil))

;;; ---- the zero page ---------------------------------------------------------------

;; zero-page address N (an 8-bit offset)
(defmacro zpa (n) `(wrap 8 ,n))

;; the 16-bit pointer at zero-page address N: its high byte from N + 1, which
;; wraps within the page [MCS6500] 6.4 ("the second byte is in the next
;; location of page zero"): two read cycles
(defmacro zp-word (n)
  (let ((g (gensym "N")))
    `(let ((,g ,n))
       (let* ((lo (bus-rd (zpa ,g))) (hi (bus-rd (zpa (+ ,g 1)))))
         (logior lo (ash hi 8))))))

;;; ---- indexing ----------------------------------------------------------------------
;;;
;;; An absolute indexed address forms its low byte first: the cycle after
;;; the high byte reads the address with the old high byte (UNFIXED), and
;;; only then is the carry added [64DOC] "Absolute indexed addressing". A
;;; read takes that cycle's byte when no page was crossed; a write and a
;;; read-modify-write always spend it. The NMOS core reads the unfixed
;;; address; the 65C02 reads the last instruction byte instead [W65C02S]
;;; table 5-7 note 1 *(checked against [SST65X02])*.

(defmacro index-fix (base ea last)
  "the dummy cycle of an indexed address before its high byte is fixed;
   LAST: the offset of the instruction's last byte"
  `(feature-case
     (:nmos (bus-rd (logior (logand ,base #xFF00) (logand ,ea #xFF))))
     (t (bus-rd (+ (insn-pc) ,last)))))

(defmacro crossed (base ea)
  `(/= (logand ,base #xFF00) (logand ,ea #xFF00)))

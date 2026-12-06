;;;; timing3k.lisp - the R3000A's multiplier and the PS1's GTE as a timing model: what an instruction starts, what
;;;; it waits for.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PSXSPX] "CPU Specifications", "Multiply/divide": MULT, MULTU, DIV and DIVU start in a cycle, and MFHI or MFLO
;;;; before the operation ends holds the CPU until it does; a multiply takes 6, 9 or 13 cycles by rs's size, a divide
;;;; 36, and "one can insert up to six (cached) ALU opcodes ... between the "multu" and "mflo" opcodes without
;;;; additional slowdown", so the cycles count after the operation's own. "GTE": a command, an instruction that
;;;; reads a GTE register (MFC2, CFC2, SWC2) or another command, before the running command ends, waits for it; its
;;;; command list gives each command's cycles, counted here as a multiply's. A machine keeps when each unit is free
;;;; and charges the wait (the PS1's: src/sys/ps1/sched.lisp PS1-CPU-STEP); the word is the instruction fetched.

(in-package :isa.mips)

(defun r3k-muldiv-cycles (w rs)
  "the cycles after its own the multiply or divide W (an instruction word) keeps the multiplier, RS its rs register's
   value; 0 when W is none"
  (declare (type u32 w rs))
  (if (/= (ash w -26) 0)
      0
      (let ((f (logand w #x3F)))
        (declare (type u32 f))
        (cond ((or (= f #x1A) (= f #x1B)) 36)
              ((or (= f #x18) (= f #x19))
               ;; MULT by a negative rs: its size is that of its complement
               (let ((m (if (and (= f #x18) (logbitp 31 rs)) (logand (lognot rs) #xFFFFFFFF) rs)))
                 (declare (type u32 m))
                 (cond ((< m #x800) 6) ((< m #x100000) 9) (t 13))))
              (t 0)))))

(defun r3k-reads-hilo (w)
  "1 when the instruction word W is MFHI or MFLO"
  (declare (type u32 w))
  (if (and (= (ash w -26) 0) (or (= (logand w #x3F) #x10) (= (logand w #x3F) #x12))) 1 0))

(defun r3k-gte-cycles (w)
  "the cycles after its own the GTE command W (an instruction word) keeps the GTE, from [PSXSPX]'s command list; 0
   when W is none"
  (declare (type u32 w))
  (if (/= (ash w -25) #x25)
      0
      (let ((f (logand w #x3F)))
        (declare (type u32 f))
        (cond ((= f #x01) 15) ((= f #x06) 8) ((= f #x0C) 6) ((= f #x10) 8) ((= f #x11) 8) ((= f #x12) 8)
              ((= f #x13) 19) ((= f #x14) 13) ((= f #x16) 44) ((= f #x1B) 17) ((= f #x1C) 11) ((= f #x1E) 14)
              ((= f #x20) 30) ((= f #x28) 5) ((= f #x29) 8) ((= f #x2A) 17) ((= f #x2D) 5) ((= f #x2E) 6)
              ((= f #x30) 23) ((= f #x3D) 5) ((= f #x3E) 5) ((= f #x3F) 39)
              (t 0)))))

(defun r3k-waits-gte (w)
  "1 when the instruction word W waits for a running GTE command: a command, MFC2, CFC2 or SWC2"
  (declare (type u32 w))
  (let ((op (ash w -26)))
    (declare (type u32 op))
    (if (or (= (ash w -25) #x25)
            (and (= op #x12) (or (= (bit-field w 21 5) 0) (= (bit-field w 21 5) 2)))
            (= op #x3A))
        1 0)))

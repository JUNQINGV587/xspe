;;;; m68kdiff.lisp - differential test of the Mega Drive's m68000 -> x86-64 recompiler against its interpreter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Runs hand-crafted and pseudo-random 68000 programs on the Mega Drive
;;;; machine (src/sys/md) with *REC-ENABLED* = 0 (interpreter) and 1
;;;; (recompiler), from the same initial state, and verifies identical
;;;; D0-D7, A0-A7, USP, ISP, SR, PC, EXC, STOP, *NOW*, *INSNS* and Work RAM.
;;;; Includes all 9 native instructions (NOP, MOVEQ, EXT.W, EXT.L, SWAP,
;;;; EXG D/D, EXG A/A, EXG D/A, BRA.S), mixed native + fallback sequences
;;;; (ADD, SUB, MOVE, VDP/RAM accesses), and Work RAM self-modifying code.

(in-package :rec)

(defconstant +md-diff-nprogs+ 16)
(defconstant +md-diff-steps+ 800)

(declaim (type (simple-array u32 (8)) *ref-d* *ref-a*)
         (type u32 *ref-usp* *ref-isp* *ref-pc* *ref-ram-hash* *diff-fails*)
         (type u16 *ref-sr* *ref-exc*)
         (type u8 *ref-stop*)
         (type u64 *ref-now* *ref-insns* *diff-seed*))

(defparameter *ref-d* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *ref-a* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *ref-usp* 0)
(defparameter *ref-isp* 0)
(defparameter *ref-pc* 0)
(defparameter *ref-sr* 0)
(defparameter *ref-exc* 0)
(defparameter *ref-stop* 0)
(defparameter *ref-now* 0)
(defparameter *ref-insns* 0)
(defparameter *ref-ram-hash* 0)
(defparameter *diff-fails* 0)
(defparameter *diff-seed* 20261207)

(defun diff-rand (n)
  (declare (type u32 n))
  (setq *diff-seed* (wrap 64 (+ (* *diff-seed* 6364136223846793005) 1442695040888963407)))
  (mod (wrap 32 (ash *diff-seed* -24)) n))

(defun diff-wram-hash ()
  "FNV-1a hash of the first 4 KiB of 68000 Work RAM"
  (let ((h #x811C9DC5))
    (declare (type u32 h))
    (dotimes (i 4096)
      (setq h (wrap 32 (* (logxor h (mem-read 8 (+ sys.md::+ram+ i))) #x01000193))))
    h))

(defun diff-write-rom16 (addr w)
  (declare (type u32 addr) (type u16 w))
  (mem-write 16 (+ sys.md::+rom+ addr) w :be)
  nil)

(defun diff-setup-base ()
  (setq sys.md::*rom-size* #x10000 sys.md::*sram-kind* 0 sys.md::*sram-on* 0
        sys.md::*audio-on* 0 sys.md::*hash-every* 0)
  (dotimes (i #x400) (mem-write 16 (+ sys.md::+rom+ (* i 2)) #x4E71 :be))
  (mem-write 32 (+ sys.md::+rom+ 0) #x00FFFE00 :be)
  (mem-write 32 (+ sys.md::+rom+ 4) #x00000200 :be)
  nil)

(defun diff-init-regs (seed)
  (declare (type u32 seed))
  (setq *diff-seed* seed)
  (let ((cpu sys.md::*cpu*))
    (declare (type isa.m68k::m68k cpu))
    (dotimes (i 8)
      (setf (aref (isa.m68k::m68k-d cpu) i) (logior (ash (diff-rand 65536) 16) (diff-rand 65536))))
    (dotimes (i 7)
      (setf (aref (isa.m68k::m68k-a cpu) i) (logior #x00FF0000 (logand (diff-rand 2048) #xFFFE))))
    (setf (isa.m68k::m68k-sr cpu) (logior #x2700 (diff-rand 32))))
  nil)

(defun diff-run-prog (mode seed steps)
  (declare (type u8 mode) (type u32 seed steps))
  (sys.md::md-power-on)
  (rec-reset)
  (diff-init-regs seed)
  (setq *rec-enabled* mode
        sys.md::*frame-limit* 0
        sys.md::*insn-limit* steps
        sys.md::*md-stop* 0)
  (sys.md::md-run)
  nil)

(defun diff-save-ref ()
  (let ((cpu sys.md::*cpu*))
    (declare (type isa.m68k::m68k cpu))
    (dotimes (i 8)
      (setf (aref *ref-d* i) (aref (isa.m68k::m68k-d cpu) i)
            (aref *ref-a* i) (aref (isa.m68k::m68k-a cpu) i)))
    (setq *ref-usp* (isa.m68k::m68k-usp cpu)
          *ref-isp* (isa.m68k::m68k-isp cpu)
          *ref-pc* (isa.m68k::m68k-pc cpu)
          *ref-sr* (isa.m68k::m68k-sr cpu)
          *ref-exc* (isa.m68k::m68k-exc cpu)
          *ref-stop* (isa.m68k::m68k-stop cpu)
          *ref-now* sys.md::*now*
          *ref-insns* sys.md::*insns*
          *ref-ram-hash* (diff-wram-hash)))
  nil)

(defun diff-compare (tag)
  (declare (type u32 tag))
  (let ((cpu sys.md::*cpu*) (ok 1))
    (declare (type isa.m68k::m68k cpu) (type u8 ok))
    (dotimes (i 8)
      (when (/= (aref (isa.m68k::m68k-d cpu) i) (aref *ref-d* i)) (setq ok 0))
      (when (/= (aref (isa.m68k::m68k-a cpu) i) (aref *ref-a* i)) (setq ok 0)))
    (when (or (/= (isa.m68k::m68k-usp cpu) *ref-usp*)
              (/= (isa.m68k::m68k-isp cpu) *ref-isp*)
              (/= (isa.m68k::m68k-pc cpu) *ref-pc*)
              (/= (isa.m68k::m68k-sr cpu) *ref-sr*)
              (/= (isa.m68k::m68k-exc cpu) *ref-exc*)
              (/= (isa.m68k::m68k-stop cpu) *ref-stop*)
              (/= sys.md::*now* *ref-now*)
              (/= sys.md::*insns* *ref-insns*)
              (/= (diff-wram-hash) *ref-ram-hash*))
      (setq ok 0))
    (when (= ok 0)
      (setq *diff-fails* (+ *diff-fails* 1))
      (host-write-string "DIFFER prog ") (host-write-udec tag)
      (host-write-string " pc=") (host-write-hex (isa.m68k::m68k-pc cpu) 6)
      (host-write-string "/") (host-write-hex *ref-pc* 6)
      (host-write-string " sr=") (host-write-hex (isa.m68k::m68k-sr cpu) 4)
      (host-write-string "/") (host-write-hex *ref-sr* 4)
      (host-write-string " now=") (host-write-udec sys.md::*now*)
      (host-write-string "/") (host-write-udec *ref-now*)
      (host-newline)))
  nil)

(defun diff-emit-random-prog (seed)
  "fill ROM 0200h..027Eh with a mix of all 9 native 68000 instructions,
   fallback ALU/memory instructions, and a BRA.S loop back to 0200h"
  (declare (type u32 seed))
  (diff-setup-base)
  (setq *diff-seed* seed)
  (let ((a #x200))
    (declare (type u32 a))
    (dotimes (i 48)
      (let* ((k (diff-rand 12))
             (rx (diff-rand 8))
             (ry (diff-rand 8))
             (imm (diff-rand 256))
             (w (case k
                  (0 #x4E71)                                                    ; NOP
                  (1 (logior #x7000 (ash rx 9) imm))                            ; MOVEQ #imm, Dx
                  (2 (logior #x4880 ry))                                        ; EXT.W Dy
                  (3 (logior #x48C0 ry))                                        ; EXT.L Dy
                  (4 (logior #x4840 ry))                                        ; SWAP Dy
                  (5 (logior #xC140 (ash rx 9) ry))                             ; EXG Dx, Dy
                  (6 (logior #xC148 (ash (logand rx 6) 9) (logand ry 6)))       ; EXG Ax, Ay (even A0..A6)
                  (7 (logior #xC188 (ash rx 9) (logand ry 6)))                  ; EXG Dx, Ay (A0..A6)
                  (8 (logior #xD080 (ash rx 9) ry))                             ; ADD.L Dy, Dx (fallback)
                  (9 (logior #x9080 (ash rx 9) ry))                             ; SUB.L Dy, Dx (fallback)
                  (10 (logior #x5240 ry))                                       ; ADDQ.W #1, Dy (fallback)
                  (t (logior #x3080 (ash (logand rx 6) 9) ry)))))               ; MOVE.W Dy, (Ax) (fallback)
        (declare (type u32 k rx ry imm) (type u16 w))
        (diff-write-rom16 a w)
        (setq a (+ a 2))))
    ;; BRA.S back to 0200h (disp = 0200h - (a + 2))
    (diff-write-rom16 a (logior #x6000 (logand (- #x200 (+ a 2)) #xFF))))
  nil)

(declaim (type (simple-array u16 (17)) *selfmod-words*))
(defparameter *selfmod-words*
  (make-array 17 :element-type '(unsigned-byte 16)
              :initial-contents '(#x31FC #x7001 #x8400
                                  #x31FC #xD280 #x8402
                                  #x31FC #x5278 #x8404
                                  #x31FC #x8400 #x8406
                                  #x31FC #x60F6 #x8408
                                  #x4EF8 #x8400)))

(defun diff-test-selfmod ()
  "program in Work RAM (FF8400h) that rewrites its own MOVEQ immediate each
   iteration, verifying WRAM code-line invalidation"
  (diff-setup-base)
  ;; Boot stub at 0200h: copy 5 words to FF8400h (short abs $8400 sign-extends to FFFF8400h -> FF8400h)
  ;; FF8400: 7001        MOVEQ #1, D0        (native, rewritten by self-mod!)
  ;; FF8402: D280        ADD.L D0, D1        (fallback)
  ;; FF8404: 5278 8400   ADDQ.W #1, ($8400).W -> writes FF8400h (MOVEQ imm += 1)!
  ;; FF8408: 60F6        BRA.S -10 (to FF8400) (native)
  (dotimes (i 17)
    (diff-write-rom16 (+ #x200 (* i 2)) (aref *selfmod-words* i)))
  (diff-run-prog 0 999 400)
  (diff-save-ref)
  (diff-run-prog 1 999 400)
  (diff-compare 999)
  nil)

(define-entry main "main" ()
  (let ((total-native 0) (total-blocks 0))
    (declare (type u64 total-native total-blocks))
    (dotimes (p +md-diff-nprogs+)
      (let ((seed (+ 1000 (* p 7919))))
        (declare (type u32 seed))
        (diff-emit-random-prog seed)
        (diff-run-prog 0 (+ seed 1) +md-diff-steps+)
        (diff-save-ref)
        (diff-run-prog 1 (+ seed 1) +md-diff-steps+)
        (diff-compare p)
        (setq total-native (+ total-native (rec-ran-native))
              total-blocks (+ total-blocks *rec-entered*))))
    (diff-test-selfmod)
    (host-write-string "m68kdiff: ") (host-write-udec (+ +md-diff-nprogs+ 1))
    (host-write-string " programs, ") (host-write-udec *diff-fails*)
    (host-write-string " failures, wram resets ") (host-write-udec *rec-code-resets*)
    (host-newline)
    ;; the blocks link (src/rec/md.lisp): runs from the run loop, and those that went on through a link
    (host-write-string "m68kdiff: blocks entered ") (host-write-udec (rec-entered))
    (host-write-string " times, ") (host-write-udec (rec-linked)) (host-write-string " through links")
    (host-newline)
    (when (or (/= *diff-fails* 0) (= total-native 0) (= total-blocks 0) (= *rec-code-resets* 0) (= (rec-linked) 0))
      (host-write-string "FAIL") (host-newline)
      (return-from main 1))
    0))

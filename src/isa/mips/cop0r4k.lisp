;;;; cop0r4k.lisp - the VR4300's coprocessor 0: its registers and moves, the TLB instructions, ERET, exceptions, interrupts, Count/Compare, Random, reset.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Translated from [AETHER64] src/cpu/cop0.c (cop0_read, cop0_write,
;;;; random_now, tlb_write, tlb_read, tlb_probe, eret, cop0_execute),
;;;; r4300.c (r4300_reset, cpu_exception, r4300_set_irq), cpu_internal.h
;;;; (cpu_interrupt_pending, cpu_fetch_flush) and include/aether64/r4300.h;
;;;; [VR4300UM] ch. 5 and 6. Every DEFMIPS here is the VR4300's only.
;;;;
;;;; Registers: the 32-bit ones in mips-cop0 by number (0 Index, 2 EntryLo0,
;;;; 3 EntryLo1, 5 PageMask, 6 Wired, 11 Compare, 12 Status, 13 Cause, 15
;;;; PRId, 16 Config, 18 WatchLo, 19 WatchHi, 26 PErr, 27 CacheErr, 28
;;;; TagLo, 29 TagHi), the 64-bit ones in mips-cop0w (4 Context, 8
;;;; BadVAddr, 10 EntryHi, 14 EPC, 17 LLAddr, 20 XContext, 30 ErrorEPC).
;;;; Count and Random are not stored: Count is bits 32..1 of mips-cycles,
;;;; the PClock cycles the machine adds with VR4300-COUNT (Count ticks at
;;;; half the CPU clock), and Random follows mips-retired, the
;;;; instructions executed (the step adds one). MFC0 sign-extends a
;;;; register's low word, DMFC0 reads it whole (a 32-bit one zero-extended);
;;;; MTC0 and DMTC0 both write the whole GPR through the register's mask.
;;;;
;;;; What the machine calls (src/sys/n64/README.md):
;;;;   (vr4300-reset cpu)             the cold reset: pc BFC00000h, BEV ERL
;;;;   (vr4300-step cpu), (vr4300-run cpu stop max)    exec.lisp
;;;;   (vr4300-take-exception cpu)    after a step or run left mips-exc
;;;;   (vr4300-interrupt-p cpu)       before a step: an interrupt is taken now
;;;;   (vr4300-take-interrupt cpu)    then enter it (EPC the instruction at pc)
;;;;   (vr4300-set-ip cpu line on)    drive Cause.IP<line> (2: the MI's, the RCP)
;;;;   (vr4300-count cpu cycles)      advance Count by CYCLES PClocks (IP7 on a match)
;;;;   (vr4300-vtop cpu va)           a virtual address's physical one (mmu4k.lisp)
;;;;
;;;; LLE only (';; LLE:'):
;;;;   - an unimplemented register (7, 21-25, 31) reads the last value
;;;;     written to COP0 (an HLE build reads 0);
;;;;   - reverse endian's state (mips-re) kept up to date;
;;;;   - the XTLB refill vector (80h) of 64-bit addressing.
;;;; Not described: the watch exception (WatchLo/WatchHi are stored; a
;;;; WatchLo with R or W set is a counted gap, vrdefs.lisp), the NMI and
;;;; soft reset, the cycles of an exception and of COP0 writes. Status.KSU
;;;; 3 (undefined) is user mode, a counted gap. In an HLE build, ERET to an
;;;; EPC that is not a sign-extended 32-bit address is refused (its pc is 32
;;;; bits); an LLE build's pc is 64 bits (state.lisp VR-PC64).
;;;; VR4300-TAKE-EXCEPTION leaves +exc-unsupported+ (a refusal) pending.

(in-package :isa.mips)

;;; ---- Random ([AETHER64] cop0.c random_now) ---------------------------------------
;;; Random counts down from 31 to Wired once per instruction, then wraps to
;;; 31; above 31 the 6-bit counter runs through zero first (31..0, 63..
;;; Wired, 31). A write to Wired restarts it at 31 two instructions after
;;; the MTC0; a read before then sees the old count.

(defun vr4300-random (cpu)
  "the Random register now"
  (declare (type mips cpu))
  (let ((wired (logand (aref (mips-cop0 cpu) 6) 63)) (base (mips-rndbase cpu)))
    (when (< (mips-retired cpu) base)
      (setq wired (mips-rndpwired cpu) base (mips-rndprev cpu)))
    (let* ((period (if (<= wired 31) (- 32 wired) (- 96 wired)))
           (k (mod (- (mips-retired cpu) base) period)))
      (if (< k 32) (- 31 k) (- 95 k)))))

;;; ---- reading and writing the registers ([AETHER64] cop0.c) -----------------------

(defun vr4300-mode-changed (cpu)
  "after Status changed: KSU 3 counted; reverse endian's state"
  (declare (type mips cpu))
  (when (and (= (logand (vr-status) +vr-ksu+) +vr-ksu+)
             (= (logand (vr-status) (logior +vr-exl+ +vr-erl+)) 0))
    (vr4300-gap cpu +vr-gap-ksu3+))
  (build-case
    (:hle nil)
    ;; LLE: reverse endian (SR.RE) applies in user mode (no game runs in user mode)
    (t (let ((s (vr-status)))
         (setf (mips-re cpu)
               (if (and (/= (logand s +vr-re+) 0) (/= (logand s #x10) 0)
                        (= (logand s (logior +vr-exl+ +vr-erl+)) 0))
                   7 0))
         nil))))

(defun vr4300-cop0-read (cpu n)
  "COP0 register N as DMFC0 reads it"
  (declare (type mips cpu) (type (unsigned-byte 8) n))
  (case n
    (1 (vr4300-random cpu))
    (9 (wrap 32 (ash (mips-cycles cpu) -1)))
    ((4 8 10 14 17 20 30) (aref (mips-cop0w cpu) n))
    ((7 21 22 23 24 25 31)
     (build-case (:hle 0)
                 ;; LLE: an unimplemented register reads what COP0's bus last carried
                 (t (mips-c0latch cpu))))
    (t (aref (mips-cop0 cpu) n))))

(defun vr4300-cop0-write (cpu n value)
  "write VALUE (a GPR, 64 bits) to COP0 register N through its mask"
  (declare (type mips cpu) (type (unsigned-byte 8) n) (type (unsigned-byte 64) value))
  (let ((c (mips-cop0 cpu)) (w (mips-cop0w cpu)) (v (wrap 32 value)))
    (setf (mips-c0latch cpu) value)
    (case n
      (0 (setf (aref c 0) (logand v #x8000003F)))          ; Index, its P bit writable
      ((2 3) (setf (aref c n) (logand v #x3FFFFFFF)))      ; EntryLo0, EntryLo1
      (4 (setf (aref w 4) (logior (logand value (wrap 64 (lognot #x7FFFFF))) (logand (aref w 4) #x7FFFF0))))
      (5 (setf (aref c 5) (logand v #x01FFE000)))          ; PageMask
      (6 (when (>= (mips-retired cpu) (mips-rndbase cpu)) ; Wired: Random restarts
           (setf (mips-rndprev cpu) (mips-rndbase cpu)
                 (mips-rndpwired cpu) (logand (aref c 6) 63)))
         (setf (aref c 6) (logand v 63)
               (mips-rndbase cpu) (wrap 64 (+ (mips-retired cpu) 2))))
      (9 (setf (mips-cycles cpu) (ash v 1)))               ; Count
      (10 (setf (aref w 10) (logand value #xC00000FFFFFFE0FF)))
      (11 (setf (aref c 11) v                              ; Compare clears the timer interrupt
                (aref c 13) (logand (aref c 13) (wrap 32 (lognot +vr-ip7+)))))
      (12 (setf (aref c 12) (logand v #xFF57FFFF))
          (vr4300-mode-changed cpu))
      (13 (setf (aref c 13) (logior (logand (aref c 13) (wrap 32 (lognot #x300))) (logand v #x300))))
      ((14 30) (setf (aref w n) value))                    ; EPC, ErrorEPC
      (16 (setf (aref c 16) (logior (logand (aref c 16) (wrap 32 (lognot #x0F00800F))) (logand v #x0F00800F))))
      (17 (setf (aref w 17) (logior (logand (aref w 17) #xFFFFFFFF00000000) v)))
      (18 (setf (aref c 18) (logand v #xFFFFFFFB))       ; WatchLo: R (bit 1), W (bit 0)
          (unless (= (logand v 3) 0) (vr4300-gap cpu +vr-gap-watch+)))
      (19 (setf (aref c 19) (logand v #xF)))
      (20 (setf (aref w 20) (logior (logand value (wrap 64 (lognot #x1FFFFFFFF))) (logand (aref w 20) #x1FFFFFFF0))))
      (26 (setf (aref c 26) (logand v #xFF)))
      (28 (setf (aref c 28) v))
      (29 (setf (aref c 29) 0))
      (t nil))                                             ; Random, BadVAddr, PRId, CacheErr: read only
    nil))

;;; ---- the decoding ([AETHER64] cop0_execute) -----------------------------------------
;;; The VR4300 decodes COP0 by its rs field (bits 25..21) alone: the moves
;;; and CFC0/CTC0 do not decode bits 10..0, the branches on CpCond 0 (rs
;;; 8) not bits 20..18; with CO (bit 25) set, only the function field
;;; (bits 5..0) is decoded, so TLBR, TLBWI, TLBWR, TLBP and ERET execute
;;; whatever bits 24..6 hold, and function 10h (RFE) raises a reserved
;;; instruction ([N64SYSTEMTEST] reserved.rs "CO operand bits", measured
;;; on the console). binutils' entries require those bits zero; these
;;; replace them for the VR4300 (`.`: a bit not decoded).

(defmipsenc mfc0 "01000000000 rt:5 rd:5 ..........." :in (:vr4300) :args "t,G" :pinfo (:wr-1 :rd-c0 :lc))
(defmipsenc dmfc0 "01000000001 rt:5 rd:5 ..........." :in (:vr4300) :args "t,G" :pinfo (:wr-1 :rd-c0 :lc))
(defmipsenc cfc0 "01000000010 rt:5 rd:5 ..........." :in (:vr4300) :args "t,g" :pinfo (:wr-1 :rd-c0 :lc))
(defmipsenc mtc0 "01000000100 rt:5 rd:5 ..........." :in (:vr4300) :args "t,G" :pinfo (:rd-1 :wr-c0 :wr-cc :cm))
(defmipsenc dmtc0 "01000000101 rt:5 rd:5 ..........." :in (:vr4300) :args "t,G" :pinfo (:rd-1 :wr-c0 :wr-cc :cm))
(defmipsenc ctc0 "01000000110 rt:5 rd:5 ..........." :in (:vr4300) :args "t,g" :pinfo (:rd-1 :wr-cc :cm))
(defmipsenc bc0f "01000001000 ...00 offset:16" :in (:vr4300) :args "p" :pinfo (:rd-cc :cbd))
(defmipsenc bc0t "01000001000 ...01 offset:16" :in (:vr4300) :args "p" :pinfo (:rd-cc :cbd))
(defmipsenc bc0fl "01000001000 ...10 offset:16" :in (:vr4300) :args "p" :pinfo (:rd-cc :cbl))
(defmipsenc bc0tl "01000001000 ...11 offset:16" :in (:vr4300) :args "p" :pinfo (:rd-cc :cbl))
(defmipsenc tlbr "0100001 ................... 000001" :in (:vr4300) :args "" :pinfo (:insn-tlb))
(defmipsenc tlbwi "0100001 ................... 000010" :in (:vr4300) :args "" :pinfo (:insn-tlb))
(defmipsenc tlbwr "0100001 ................... 000110" :in (:vr4300) :args "" :pinfo (:insn-tlb))
(defmipsenc tlbp "0100001 ................... 001000" :in (:vr4300) :args "" :pinfo (:insn-tlb))
(defmipsenc eret "0100001 ................... 011000" :in (:vr4300) :args "" :pinfo (:nods))
(defmipsenc wait "0100001 ................... 100000" :in (:vr4300) :args "" :pinfo (:nods))

;;; ---- the moves ([AETHER64] cop0_execute) ---------------------------------------------

(defmips mfc0 (:only :vr4300) (:asm "mfc0" rt rd) (:doc "Move from System Control Coprocessor")
  (with-cop 0 (set-reg gpr rt (reg32 (vr4300-cop0-read cpu rd)))))
(defmips dmfc0 (:only :vr4300) (:asm "dmfc0" rt rd) (:doc "Doubleword Move from System Control Coprocessor")
  (with-cop 0 (set-reg gpr rt (vr4300-cop0-read cpu rd))))
(defmips mtc0 (:only :vr4300) (:asm "mtc0" rt rd) (:doc "Move to System Control Coprocessor")
  (with-cop 0 (vr4300-cop0-write cpu rd (reg gpr rt))))
(defmips dmtc0 (:only :vr4300) (:asm "dmtc0" rt rd) (:doc "Doubleword Move to System Control Coprocessor")
  (with-cop 0 (vr4300-cop0-write cpu rd (reg gpr rt))))

;; the control moves, the branches on CpCond 0, WAIT and every other
;; function code: decoded and ignored ("homebrew probes for emulator debug
;; extensions with such encodings and expects a console to carry on")
(defmips cfc0 (:only :vr4300) (:asm "cfc0" rt rd) (:doc "Move Control from Coprocessor 0 (no effect)")
  (with-cop 0 nil))
(defmips ctc0 (:only :vr4300) (:asm "ctc0" rt rd) (:doc "Move Control to Coprocessor 0 (no effect)")
  (with-cop 0 nil))
(defmips bc0f (:only :vr4300) (:asm "bc0f" (b-rel offset)) (:doc "Branch on Coprocessor 0 False (no effect)")
  (with-cop 0 nil))
(defmips bc0t (:only :vr4300) (:asm "bc0t" (b-rel offset)) (:doc "Branch on Coprocessor 0 True (no effect)")
  (with-cop 0 nil))
(defmips bc0fl (:only :vr4300) (:asm "bc0fl" (b-rel offset)) (:doc "Branch on Coprocessor 0 False Likely (no effect)")
  (with-cop 0 nil))
(defmips bc0tl (:only :vr4300) (:asm "bc0tl" (b-rel offset)) (:doc "Branch on Coprocessor 0 True Likely (no effect)")
  (with-cop 0 nil))
(defmips wait (:only :vr4300) (:asm "wait") (:doc "Wait (no effect)")
  (with-cop 0 nil))
(defmips c0 (:only :vr4300) (:asm "c0" cofun) (:doc "Coprocessor 0 Operation (no effect)")
  (with-cop 0 nil))

;; RFE, the R3000's: a reserved instruction on the VR4300 (binutils lists
;; it for MIPS I only; [AETHER64] cop0_execute)
(defmipsenc rfe "0100001 ................... 010000" :in (:vr4300) :args "" :pinfo nil)
(defmips rfe (:only :vr4300) (:asm "rfe") (:doc "Restore from Exception (reserved)")
  (with-cop 0 (raise :illegal)))

;;; ---- the TLB instructions ([AETHER64] tlb_write, tlb_read, tlb_probe) --------------

(defun vr4300-tlb-write (cpu i)
  "TLB entry I <- EntryHi, EntryLo0, EntryLo1, PageMask. The mask is kept
   as six bit pairs (13:14 ... 23:24) of which only the upper bit is
   stored and reads back in both; the entry's frame numbers are 20 bits;
   G is the AND of the two EntryLo's"
  (declare (type mips cpu) (type (unsigned-byte 8) i))
  (let ((c (mips-cop0 cpu)) (tlb (mips-tlbw cpu)) (k (* 4 (wrap 5 i))) (mask 0))
    (declare (type (unsigned-byte 32) mask))
    (dotimes (pair 6)
      (when (= (bit-at (aref c 5) (+ 14 (* 2 pair))) 1)
        (setq mask (logior mask (ash 3 (+ 13 (* 2 pair)))))))
    (setf (aref tlb k) (logand (aref (mips-cop0w cpu) 10) (wrap 64 (lognot mask)) #xC00000FFFFFFE0FF)
          (aref tlb (+ k 1)) (logand (aref c 2) #x03FFFFFE)
          (aref tlb (+ k 2)) (logand (aref c 3) #x03FFFFFE)
          (aref tlb (+ k 3)) (logior mask (logand (aref c 2) (aref c 3) 1)))
    nil))

(defmips tlbwi (:only :vr4300) (:asm "tlbwi") (:doc "Write Indexed TLB Entry")
  (with-cop 0 (vr4300-tlb-write cpu (wrap 5 (reg cop0 0)))))

(defmips tlbwr (:only :vr4300) (:asm "tlbwr") (:doc "Write Random TLB Entry")
  (with-cop 0 (vr4300-tlb-write cpu (vr4300-random cpu))))

(defmips tlbr (:only :vr4300) (:asm "tlbr") (:doc "Read Indexed TLB Entry")
  (with-cop 0
    (let* ((c (mips-cop0 cpu)) (tlb (mips-tlbw cpu)) (k (* 4 (wrap 5 (aref c 0))))
           (pm (aref tlb (+ k 3))) (g (bit-at pm 0)) (mask (logand pm #x1FFE000)))
      (setf (aref c 5) mask
            (aref (mips-cop0w cpu) 10) (logand (aref tlb k) (wrap 64 (lognot mask)))
            (aref c 2) (logior (wrap 32 (aref tlb (+ k 1))) g)
            (aref c 3) (logior (wrap 32 (aref tlb (+ k 2))) g)))))

;; TLBP: "Index <- the matching entry, or Index.P (bit 31) <- 1 when none"
(defmips tlbp (:only :vr4300) (:asm "tlbp") (:doc "Probe TLB for Matching Entry")
  (with-cop 0
    (let ((tlb (mips-tlbw cpu)) (hi (aref (mips-cop0w cpu) 10)) (found #x80000000))
      (declare (type (unsigned-byte 32) found))
      (dotimes (i 32)
        (let* ((k (* 4 i)) (pm (aref tlb (+ k 3)))
               (mask (logand (wrap 64 (lognot (logior (logand pm #x1FFE000) #x1FFF))) +vpn2-region+)))
          (when (and (= found #x80000000)
                     (= (logand (logxor hi (aref tlb k)) mask) 0)
                     (or (= (bit-at pm 0) 1) (= (wrap 8 (aref tlb k)) (wrap 8 hi))))
            (setq found i))))
      (setf (aref (mips-cop0 cpu) 0) found))))

;;; ---- ERET ([AETHER64] cop0.c eret) -------------------------------------------------

;; "if Status.ERL then PC <- ErrorEPC; ERL <- 0 else PC <- EPC; EXL <- 0";
;; no delay slot (the next instruction is the target's), and the LL link
;; is broken
(defmips eret (:only :vr4300) (:asm "eret") (:doc "Exception Return")
  (with-cop 0
    (let* ((c (mips-cop0 cpu)) (s (aref c 12))
           (erl (/= (logand s +vr-erl+) 0))
           (v (aref (mips-cop0w cpu) (if erl 30 14))))
      (if (build-case (:hle (vr-addr32-p v)) (t t))
          (let ((target (wrap 32 v)))
            (setf (aref c 12) (logand s (wrap 32 (lognot (if erl +vr-erl+ +vr-exl+))))
                  (mips-npc cpu) target
                  (mips-nnpc cpu) (wrap 32 (+ target 4))
                  (mips-llbit cpu) 0)
            ;; LLE: the 64-bit pc's x words (state.lisp VR-PC64)
            (build-case (:hle nil)
                        (t (setf (mips-npcx cpu) (vr-x v)
                                 (mips-nnpcx cpu) (vr-seq-x target (vr-x v)))))
            (vr4300-mode-changed cpu))
          ;; HLE: a 64-bit EPC: the pc is 32 bits
          (vr4300-refuse cpu +vr-gap-pc64+)))))

;;; ---- exceptions ([AETHER64] r4300.c cpu_exception) ---------------------------------

(defun vr4300-exc-code (exc)
  "the Cause.ExcCode of the kit's pending exception EXC (mips-exc)"
  (declare (type (unsigned-byte 8) exc))
  (case exc
    (1 10) (2 8) (3 9) (4 12) (5 4) (6 5) (7 13) (8 11) (10 6) (11 7)
    (12 1) ((13 15) 2) ((14 16) 3) (17 15)
    (t 0)))

(defun vr4300-take-exception (cpu)
  "enter the exception pending in mips-exc for the instruction at pc (in
   a delay slot when bd is 1): unless Status.EXL is already set, EPC (the
   branch's address for a delay slot, with Cause.BD); Cause.ExcCode and
   CE; Status.EXL; then pc at the vector, base 80000000h (BFC00200h with
   Status.BEV) plus 0 for a TLB refill (80h with 64-bit addressing), 180h
   for the rest and for any exception with EXL set. Clears mips-exc;
   nothing when none is pending."
  (declare (type mips cpu))
  (unless (or (= (mips-exc cpu) 0) (= (mips-exc cpu) +exc-unsupported+))
    (let* ((exc (mips-exc cpu)) (c (mips-cop0 cpu)) (w (mips-cop0w cpu))
           (s (aref c 12)) (cause (aref c 13))
           (exl (/= (logand s +vr-exl+) 0))
           (offset (cond (exl #x180)
                         ((or (= exc +exc-tlbl-miss+) (= exc +exc-tlbs-miss+))
                          (build-case (:hle 0)
                                      ;; LLE: the XTLB refill of 64-bit addressing (games run in 32-bit mode)
                                      (t (if (vr4300-wide-p s) #x80 0))))
                         (t #x180)))
           (ce (if (= exc +exc-cpu+) (ldb (byte 2 28) cause) (mips-ce cpu))))
      (unless exl
        (if (= (mips-bd cpu) 1)
            (setf (aref w 14) (wrap 64 (- (vr-pc64 (mips-pc cpu) (mips-pcx cpu)) 4))
                  cause (logior cause +vr-bd+))
            (setf (aref w 14) (vr-pc64 (mips-pc cpu) (mips-pcx cpu))
                  cause (logand cause (wrap 32 (lognot +vr-bd+))))))
      (setf (aref c 13) (logior (logand cause (wrap 32 (lognot #x3000007C)))
                                (ash (vr4300-exc-code exc) 2) (ash ce 28))
            (aref c 12) (logior s +vr-exl+)
            (mips-ce cpu) 0)
      (vr4300-mode-changed cpu)
      (mips-reset cpu (+ (if (/= (logand s +vr-bev+) 0) #xBFC00200 #x80000000) offset)))))

;;; ---- interrupts ([AETHER64] cpu_interrupt_pending, r4300_set_irq) ------------------

(defun vr4300-interrupt-p (cpu)
  "is an interrupt taken now: a Cause.IP line enabled by its Status.IM
   bit, Status.IE set, EXL and ERL clear"
  (declare (type mips cpu))
  (let ((s (aref (mips-cop0 cpu) 12)))
    (and (/= (logand s (aref (mips-cop0 cpu) 13) #xFF00) 0)
         (= (logand s (logior +vr-ie+ +vr-exl+ +vr-erl+)) +vr-ie+))))

(defun vr4300-take-interrupt (cpu)
  "enter the interrupt exception before the instruction at pc (EPC is it)"
  (declare (type mips cpu))
  (setf (mips-exc cpu) +exc-interrupt+)
  (vr4300-take-exception cpu))

(defun vr4300-set-ip (cpu line on)
  "drive the interrupt line LINE (0..7, Cause.IP<line>): 1 asserted, 0 not.
   The machine's: 2 the MI (the RCP), 3 the cartridge, 4 the reset button"
  (declare (type mips cpu) (type (unsigned-byte 8) line on))
  (let ((bit (ash 1 (+ 8 (wrap 3 line)))))
    (setf (aref (mips-cop0 cpu) 13)
          (if (= on 1)
              (logior (aref (mips-cop0 cpu) 13) bit)
              (logand (aref (mips-cop0 cpu) 13) (wrap 32 (lognot bit)))))
    nil))

;;; ---- Count and Compare ([AETHER64] cop0.c) -----------------------------------------
;;; Count increments every other PClock; when it becomes equal to Compare
;;; the timer interrupt (Cause.IP7) is raised, and stays until software
;;; writes Compare. A write to Count sets mips-cycles to twice the value
;;; (the cycles of the MTC0 itself are the machine's next VR4300-COUNT).

(defun vr4300-count (cpu cycles)
  "advance Count by CYCLES PClock cycles; IP7 when it passed Compare"
  (declare (type mips cpu) (type (unsigned-byte 32) cycles))
  (let* ((old (wrap 32 (ash (mips-cycles cpu) -1)))
         (now (wrap 64 (+ (mips-cycles cpu) cycles)))
         (ticks (wrap 32 (- (wrap 32 (ash now -1)) old)))
         (to (wrap 32 (- (aref (mips-cop0 cpu) 11) old))))
    (setf (mips-cycles cpu) now)
    (when (and (/= to 0) (<= to ticks))
      (setf (aref (mips-cop0 cpu) 13) (logior (aref (mips-cop0 cpu) 13) +vr-ip7+)))
    nil))

;;; ---- reset and the step ([AETHER64] r4300.c r4300_reset, r4300_step) ---------------

(defun vr4300-reset (cpu)
  "the cold reset: every register 0, then pc at the reset vector BFC00000h
   (the PIF ROM), Status BEV and ERL, Random 31, PRId 0B22h, Config
   7006E463h (EC 1:1.5, EP, BE, K0); the TLB and the caches 0 (undefined
   on the hardware)"
  (declare (type mips cpu))
  (dotimes (i 32)
    (setf (aref (mips-gpr cpu) i) 0 (aref (mips-cop0 cpu) i) 0 (aref (mips-cop0w cpu) i) 0
          (aref (mips-fpd cpu) i) 0))
  (dotimes (i 128) (setf (aref (mips-tlbw cpu) i) 0))
  (dotimes (i 512) (setf (aref (mips-ictag cpu) i) 0 (aref (mips-dctag cpu) i) 0))
  (setf (mips-hi cpu) 0 (mips-lo cpu) 0 (mips-fcr31 cpu) 0 (mips-llbit cpu) 0 (mips-c0latch cpu) 0
        (mips-cop2l cpu) 0 (mips-cycles cpu) 0 (mips-retired cpu) 0 (mips-rndbase cpu) 0
        (mips-rndprev cpu) 0 (mips-rndpwired cpu) 0 (mips-re cpu) 0 (mips-cached cpu) 0
        (mips-lastva cpu) 0 (mips-ce cpu) 0)
  (setf (aref (mips-cop0 cpu) 12) (logior +vr-bev+ +vr-erl+)
        (aref (mips-cop0 cpu) 15) #x0B22
        (aref (mips-cop0 cpu) 16) #x7006E463)
  (mips-reset cpu #xBFC00000))

;; the step (exec.lisp): the fetch translated, one more instruction for Random
(defmacro vr4300-fetch () '(vr4300-fetch-word cpu))
(defmacro vr4300-step-post () '(setf (mips-retired cpu) (wrap 64 (+ (mips-retired cpu) 1))))

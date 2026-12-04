;;;; bios.lisp - the HLE ARM9 BIOS: its interrupt entry and its software interrupts (SWI), done by the machine, no BIOS image read.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A port of [SCARLETNX-NDS] src/nds/bios/bios.c and the BIOS's part of
;;;; src/nds/cpu/cpu.c; the calls' numbers, arguments and results are
;;;; GBATEK's "BIOS Functions" *(unverified)*. The machine (cpu.lisp) takes
;;;; the exception as the CPU does, to the vectors at FFFF0000h, and gives
;;;; every pc in the BIOS's range to BIOS-CALL (sched.lisp's hook, defined
;;;; again here):
;;;;
;;;; - FFFF0018h, the IRQ vector (IRQ mode, its LR the interrupted
;;;;   instruction + 4): R0-R3, R12 and LR pushed on the IRQ stack, R0 the
;;;;   DTCM's end, LR FFFF0290h, then the handler the game left at the DTCM's
;;;;   last word (ARM or Thumb by its bit 0). With none there yet, the
;;;;   interrupt returns at once and 64 bus cycles pass.
;;;; - FFFF0290h, the handler's return: the registers popped, the CPSR from
;;;;   the SPSR, the pc LR - 4 (the BIOS's SUBS PC, LR, #4).
;;;; - FFFF0008h, the SWI vector (supervisor mode, its LR after the SWI): the
;;;;   call's number from the instruction (bits 16-23 of an ARM SWI, 0-7 of a
;;;;   Thumb one). A call that ends at once runs on R0-R3 and returns (the
;;;;   CPSR from the SPSR, the pc LR). Halt, IntrWait and VBlankIntrWait wait
;;;;   as the BIOS does: the caller's CPSR, R11, R12 and return on the
;;;;   supervisor's stack, system mode with the caller's I bit, R2 and LR on
;;;;   its stack, LR FFFF0310h, the pc FFFF02F0h (Halt) or FFFF02D0h
;;;;   (IntrWait's loop), the ARM9 halted.
;;;; - FFFF02D0h, IntrWait's loop, reached when the ARM9 woke and no
;;;;   interrupt it may take came, or after a handler: the flags R1 names out
;;;;   of those the handler keeps at the DTCM's end - 8, IME on; any of them
;;;;   ends the wait, else the ARM9 halts again.
;;;; - FFFF02F0h (Halt's wake) and FFFF0310h: the waiting call's return.
;;;;
;;;; LZ77UnCompReadByCallback, RLUnCompReadByCallback and HuffUnCompReadBy-
;;;; Callback read through functions the game gives (R3); every one the SDK
;;;; gives reads memory from R0 on, so memory is read here and the functions
;;;; are not called, as [SCARLETNX-NDS] does (said once). SoftReset and the
;;;; numbers the BIOS does not have are counted and said once each: the call
;;;; returns with the registers as they were.

(in-package :sys.nds)

(defconstant +bios-irq-return+ #xFFFF0290)
(defconstant +bios-intr-wait+ #xFFFF02D0)
(defconstant +bios-halt+ #xFFFF02F0)
(defconstant +bios-swi-return+ #xFFFF0310)

(declaim (type u64 *bios-calls* *bios-unknown* *bios-irqs*) (type u32 *bios-unknown-last*))
(defparameter *bios-calls* 0)
(defparameter *bios-unknown* 0)
(defparameter *bios-unknown-last* 0)
(defparameter *bios-irqs* 0)

(defmacro cr8 (a) `(cpu-read 8 ,a))
(defmacro cr16 (a) `(cpu-read 16 ,a))
(defmacro cr32 (a) `(cpu-read 32 ,a))
(defmacro cw8 (a v) `(cpu-write 8 ,a ,v))
(defmacro cw16 (a v) `(cpu-write 16 ,a ,v))
(defmacro cw32 (a v) `(cpu-write 32 ,a ,v))

(defun dtcm-end () (+ (logand *cp15-dtcm* #xFFFFF000) #x4000))

;;; ---- the interrupt's entry and return -------------------------------------------------------------------

(defun bios-irq-enter ()
  (let ((handler (cr32 (- (dtcm-end) 4))))
    (if (= handler 0)
        (progn (cpu-cpsr-set (cpu-spsr))
               (setf (arm-pc *cpu*) (wrap 32 (- (gr 14) 4)))
               (setq *cycles* (+ *cycles* 64)))
        (let ((sp (wrap 32 (- (gr 13) 24))))
          (setq *bios-irqs* (+ *bios-irqs* 1))
          (dotimes (i 4) (cw32 (+ sp (* 4 i)) (gr i)))
          (cw32 (+ sp 16) (gr 12))
          (cw32 (+ sp 20) (gr 14))
          (setf (gr 13) sp (gr 0) (dtcm-end) (gr 14) +bios-irq-return+)
          (cpu-jump handler))))
  nil)

(defun bios-irq-return ()
  (let ((sp (gr 13)))
    (dotimes (i 4) (setf (gr i) (cr32 (+ sp (* 4 i)))))
    (setf (gr 12) (cr32 (+ sp 16)) (gr 14) (cr32 (+ sp 20)) (gr 13) (wrap 32 (+ sp 24)))
    (let ((back (gr 14)))
      (cpu-cpsr-set (cpu-spsr))
      (setf (arm-pc *cpu*) (logand (wrap 32 (- back 4)) (if (logbitp 5 (arm-cpsr *cpu*)) #xFFFFFFFE #xFFFFFFFC)))))
  nil)

;;; ---- the calls that wait ----------------------------------------------------------------------------------

(defun bios-wait-enter (at)
  "in supervisor mode from the SWI's vector: the waiting call's frames, then the pc AT, the ARM9 halted"
  (declare (type u32 at))
  (let ((caller (cpu-spsr)) (back (gr 14)))
    (let ((sp (wrap 32 (- (gr 13) 16))))
      (cw32 sp caller) (cw32 (+ sp 4) (gr 11)) (cw32 (+ sp 8) (gr 12)) (cw32 (+ sp 12) back)
      (setf (gr 13) sp))
    (cpu-mode-set #x1F)
    (setf (arm-cpsr *cpu*) (logior (logand (arm-cpsr *cpu*) (lognot #xA0)) (logand caller #x80)))
    (let ((sp (wrap 32 (- (gr 13) 8))))
      (cw32 sp (gr 2)) (cw32 (+ sp 4) (gr 14))
      (setf (gr 13) sp (gr 14) +bios-swi-return+)))
  (setf (arm-pc *cpu*) at)
  (setq *halted* 1)
  nil)

(defun bios-wait-return ()
  (let ((sp (gr 13)))
    (setf (gr 2) (cr32 sp) (gr 14) (cr32 (+ sp 4)) (gr 13) (wrap 32 (+ sp 8))))
  (cpu-mode-set #x13)
  (let* ((sp (gr 13)) (caller (cr32 sp)) (back (cr32 (+ sp 12))))
    (setf (gr 11) (cr32 (+ sp 4)) (gr 12) (cr32 (+ sp 8)) (gr 13) (wrap 32 (+ sp 16)) (gr 14) back)
    (cpu-cpsr-set caller)
    (setf (arm-pc *cpu*) back))
  nil)

(defun intr-check ()
  "the flags R1 names, out of those the handler keeps at the DTCM's end - 8; IME on -> the ones found"
  (let* ((at (- (dtcm-end) 8)) (flags (cr32 at)) (found (logand flags (gr 1))))
    (unless (= found 0) (cw32 at (logxor flags found)))
    (setq *ime* 1)
    found))

;;; ---- the calls that end at once -----------------------------------------------------------------------------

(defun isqrt32 (v)
  (declare (type u32 v))
  (let ((value v) (root 0) (bit (ash 1 30)))
    (declare (type u32 value root bit))
    (loop while (> bit value) do (setq bit (ash bit -2)))
    (loop while (/= bit 0)
          do (if (>= value (+ root bit))
                 (setq value (- value (+ root bit)) root (+ (ash root -1) bit))
                 (setq root (ash root -1)))
             (setq bit (ash bit -2)))
    root))

(defun cpu-set (src dst control fast)
  "CpuSet and CpuFastSet: COUNT units of 16 or 32 bits from SRC to DST, or SRC's first COUNT times"
  (declare (type u32 src dst control) (type u8 fast))
  (let ((count (logand control #x1FFFFF)) (fill (logbitp 24 control)) (s src) (d dst))
    (declare (type u32 count s d))
    (when (= fast 1) (setq count (logand (+ count 7) (lognot 7))))
    (if (or (= fast 1) (logbitp 26 control))
        (let ((v (if fill (cr32 s) 0)))
          (declare (type u32 v))
          (dotimes (i count)
            (unless fill (setq v (cr32 s) s (wrap 32 (+ s 4))))
            (cw32 d v)
            (setq d (wrap 32 (+ d 4)))))
        (let ((v (if fill (cr16 s) 0)))
          (declare (type u32 v))
          (dotimes (i count)
            (unless fill (setq v (cr16 s) s (wrap 32 (+ s 2))))
            (cw16 d v)
            (setq d (wrap 32 (+ d 2)))))))
  nil)

(defun bit-unpack (src dst info)
  (declare (type u32 src dst info))
  (let ((len (cr16 info)) (in-w (cr8 (+ info 2))) (out-w (cr8 (+ info 3))) (offset (cr32 (+ info 4))))
    (declare (type u32 len in-w out-w offset))
    (when (and (>= in-w 1) (<= in-w 8) (>= out-w 1) (<= out-w 32))
      (let ((zeros (logbitp 31 offset)) (off (logand offset #x7FFFFFFF)) (word 0) (filled 0) (d dst))
        (declare (type u32 off word filled d))
        (dotimes (i len)
          (let ((byte (cr8 (+ src i))) (bit 0))
            (declare (type u32 byte bit))
            (loop while (< bit 8)
                  do (let ((v (logand (ash byte (- bit)) (1- (ash 1 in-w)))))
                       (declare (type u32 v))
                       (when (or (/= v 0) zeros) (setq v (wrap 32 (+ v off))))
                       (when (< filled 32) (setq word (logior word (wrap 32 (ash v filled)))))
                       (setq filled (+ filled out-w))
                       (when (>= filled 32) (cw32 d word) (setq d (wrap 32 (+ d 4)) word 0 filled 0)))
                     (setq bit (+ bit in-w))))))))
  nil)

;; the writer of decompressed bytes: one at a time, or two at a time as a halfword (the "Vram" calls)
(declaim (type u32 *out-at*) (type u8 *out-half* *out-held* *out-low*))
(defparameter *out-at* 0)
(defparameter *out-half* 0)
(defparameter *out-held* 0)
(defparameter *out-low* 0)

(defun out-start (at half) (declare (type u32 at) (type u8 half)) (setq *out-at* at *out-half* half *out-held* 0) nil)

(defun out-put (byte)
  (declare (type u8 byte))
  (cond ((= *out-half* 0) (cw8 *out-at* byte) (setq *out-at* (wrap 32 (+ *out-at* 1))))
        ((= *out-held* 0) (setq *out-low* byte *out-held* 1))
        (t (cw16 *out-at* (logior *out-low* (ash byte 8))) (setq *out-at* (wrap 32 (+ *out-at* 2)) *out-held* 0)))
  nil)

(defun lz77 (source dst half)
  (declare (type u32 source dst) (type u8 half))
  (let ((size (ash (cr32 source) -8)) (made 0) (src (wrap 32 (+ source 4))))
    (declare (type u32 size made src))
    (out-start dst half)
    (loop while (< made size)
          do (let ((flags (cr8 src)) (bit 0))
               (declare (type u32 flags bit))
               (setq src (wrap 32 (+ src 1)))
               (loop while (and (< bit 8) (< made size))
                     do (if (not (logbitp 7 flags))
                            (progn (out-put (cr8 src)) (setq src (wrap 32 (+ src 1)) made (+ made 1)))
                            (let* ((high (cr8 src)) (low (cr8 (+ src 1))) (len (+ (ash high -4) 3))
                                   (dist (+ (logior (ash (logand high 15) 8) low) 1)) (i 0))
                              (declare (type u32 len dist i))
                              (setq src (wrap 32 (+ src 2)))
                              (loop while (and (< i len) (< made size))
                                    do (out-put (if (and (= half 1) (= *out-held* 1) (= dist 1))
                                                    *out-low*
                                                    (cr8 (wrap 32 (- (+ dst made) dist)))))
                                       (setq i (+ i 1) made (+ made 1)))))
                        (setq flags (wrap 8 (ash flags 1)) bit (+ bit 1))))))
  nil)

(defun run-length (source dst half)
  (declare (type u32 source dst) (type u8 half))
  (let ((size (ash (cr32 source) -8)) (made 0) (src (wrap 32 (+ source 4))))
    (declare (type u32 size made src))
    (out-start dst half)
    (loop while (< made size)
          do (let ((flag (cr8 src)))
               (setq src (wrap 32 (+ src 1)))
               (if (logbitp 7 flag)
                   (let ((byte (cr8 src)) (n (+ (logand flag #x7F) 3)))
                     (declare (type u32 n))
                     (setq src (wrap 32 (+ src 1)))
                     (loop while (and (> n 0) (< made size)) do (out-put byte) (setq n (- n 1) made (+ made 1))))
                   (let ((n (+ (logand flag #x7F) 1)))
                     (declare (type u32 n))
                     (loop while (and (> n 0) (< made size))
                           do (out-put (cr8 src)) (setq src (wrap 32 (+ src 1)) n (- n 1) made (+ made 1))))))))
  nil)

(defun huffman (source dst)
  (declare (type u32 source dst))
  (let* ((header (cr32 source)) (size (ash header -8)) (bits (logand header 15)))
    (declare (type u32 header size bits))
    (when (or (= bits 4) (= bits 8))
      (let* ((tree (wrap 32 (+ source 4))) (stream (wrap 32 (+ tree (* 2 (+ (cr8 tree) 1))))) (node (+ tree 1))
             (word 0) (filled 0) (made 0) (d dst))
        (declare (type u32 tree stream node word filled made d))
        (loop while (< made size)
              do (let ((data (cr32 stream)) (bit 32))
                   (declare (type u32 data bit))
                   (setq stream (wrap 32 (+ stream 4)))
                   (loop while (and (> bit 0) (< made size))
                         do (setq bit (- bit 1))
                            (let* ((entry (cr8 node)) (right (logand (ash data (- bit)) 1))
                                   (next (+ (logand node (lognot 1)) (* 2 (logand entry #x3F)) 2 right)))
                              (declare (type u32 entry right next))
                              (if (logbitp (if (= right 1) 6 7) entry)
                                  (progn
                                    (setq word (logior word (wrap 32 (ash (cr8 next) filled))) filled (+ filled bits))
                                    (when (= bits 8) (setq made (+ made 1)))
                                    (when (and (= bits 4) (= (logand filled 7) 0)) (setq made (+ made 1)))
                                    (when (or (= filled 32) (= made size))
                                      (cw32 d word) (setq d (wrap 32 (+ d 4)) word 0 filled 0))
                                    (setq node (+ tree 1)))
                                  (setq node next)))))))))
  nil)

(defun unfilter (source dst width)
  (declare (type u32 source dst) (type u8 width))
  (let ((size (ash (cr32 source) -8)) (src (wrap 32 (+ source 4))) (v 0) (i 0))
    (declare (type u32 size src v i))
    (loop while (< i size)
          do (if (= width 1)
                 (progn (setq v (wrap 8 (+ v (cr8 (+ src i))))) (cw8 (+ dst i) v) (setq i (+ i 1)))
                 (progn (setq v (wrap 16 (+ v (cr16 (+ src i))))) (cw16 (+ dst i) v) (setq i (+ i 2))))))
  nil)

(defun bios-div ()
  (let ((n (sext 32 (gr 0))) (d (sext 32 (gr 1))))
    (cond ((= d 0) (setf (gr 1) (gr 0) (gr 0) (if (< n 0) #xFFFFFFFF 1) (gr 3) 1))
          ((and (= n -2147483648) (= d -1)) (setf (gr 0) #x80000000 (gr 1) 0 (gr 3) #x80000000))
          (t (let ((q (truncate n d)))
               (setf (gr 0) (wrap 32 q) (gr 1) (wrap 32 (rem n d)) (gr 3) (wrap 32 (abs q)))))))
  nil)

(defun bios-say-callback ()
  (when (once 41)
    (say 1 "bios: the game decompresses through the BIOS with its own reader: taken as one that reads memory"))
  nil)

(defun bios-swi (number)
  "the call NUMBER, on the registers -> 1 when it waits (its frames made), else 0"
  (declare (type u32 number))
  (setq *bios-calls* (+ *bios-calls* 1))
  (case number
    (#x03 (setq *cycles* (+ *cycles* (* 2 (gr 0)))) 0)
    ((#x04 #x05)
     (when (= number 5) (setf (gr 0) 1 (gr 1) 1))
     (let ((discard (/= (gr 0) 0)))
       (bios-wait-enter +bios-intr-wait+)
       (when discard (intr-check))
       (setq *ime* 1))
     1)
    (#x06 (bios-wait-enter +bios-halt+) 1)
    (#x09 (bios-div) 0)
    (#x0B (cpu-set (gr 0) (gr 1) (gr 2) 0) 0)
    (#x0C (cpu-set (gr 0) (gr 1) (gr 2) 1) 0)
    (#x0D (setf (gr 0) (isqrt32 (gr 0))) 0)
    (#x0E (unless (= (ash (gr 1) -24) 4)
            (let ((c (logand (gr 0) #xFFFF)))
              (declare (type u16 c))
              (dotimes (i (gr 2))
                (setq c (logxor c (cr8 (wrap 32 (+ (gr 1) i)))))
                (dotimes (b 8) (setq c (if (logbitp 0 c) (logxor (ash c -1) #xA001) (ash c -1)))))
              (setf (gr 0) c)))
          0)
    (#x0F (setf (gr 0) 0) 0)
    (#x10 (bit-unpack (gr 0) (gr 1) (gr 2)) 0)
    (#x11 (lz77 (gr 0) (gr 1) 0) 0)
    (#x12 (bios-say-callback) (lz77 (gr 0) (gr 1) 1) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x13 (bios-say-callback) (huffman (gr 0) (gr 1)) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x14 (run-length (gr 0) (gr 1) 0) 0)
    (#x15 (bios-say-callback) (run-length (gr 0) (gr 1) 1) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x16 (unfilter (gr 0) (gr 1) 1) 0)
    (#x18 (unfilter (gr 0) (gr 1) 2) 0)
    (#x1F (setq *postflg* (logior (logand (gr 0) 3) (logand *postflg* 1))) 0)
    (t (setq *bios-unknown* (+ *bios-unknown* 1) *bios-unknown-last* number)
       (when (once (+ 42 (logand number 15)))
         (say 0 "bios: SWI " (hex number 2) " is not described (SoftReset, or no such call): it returns at once"))
       0)))

;;; ---- the hooks ------------------------------------------------------------------------------------------------

(defun bios-call (pc)
  (declare (type u32 pc))
  (case pc
    (#xFFFF0018 (bios-irq-enter) t)
    (#xFFFF0290 (bios-irq-return) t)
    (#xFFFF0008
     (let* ((back (gr 14)) (thumb (logbitp 5 (cpu-spsr)))
            (number (if thumb (logand (cr16 (- back 2)) #xFF) (ldb (byte 8 16) (cr32 (- back 4))))))
       (declare (type u32 back number))
       (when (= (bios-swi number) 0)
         (cpu-cpsr-set (cpu-spsr))
         (setf (arm-pc *cpu*) back)))
     t)
    (#xFFFF02D0
     (if (/= (intr-check) 0) (bios-wait-return) (setq *halted* 1))
     t)
    ((#xFFFF02F0 #xFFFF0310) (bios-wait-return) t)
    (t nil)))

(defun bios-reset ()
  (setq *bios-calls* 0 *bios-unknown* 0 *bios-irqs* 0)
  nil)

(defun bios-say-summary ()
  (say 1 "bios: calls " (udec *bios-calls*) ", interrupts entered " (udec *bios-irqs*) ", calls not described "
       (udec *bios-unknown*) " (the last " (hex *bios-unknown-last* 2) ")")
  nil)

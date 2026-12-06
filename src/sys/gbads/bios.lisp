;;;; bios.lisp - what the GBA's and the DS's BIOSes both do: the IRQ stub, the waits' frames, Div, Sqrt, CpuSet, the decompressors.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each call reads and writes memory through the CPU's bus (CPU-READ,
;;;; CPU-WRITE, the machine's bus.lisp), as the BIOS's code does; the
;;;; machine's dispatch (bios/ of each) takes its number and arguments from
;;;; the registers and gives the results back. The numbers and arguments are
;;;; GBATEK's "BIOS Functions" *(unverified)*. The behaviours where a game can
;;;; tell are those the GBA shows in mGBA's test suite, as [SCARLETNX-AGB]
;;;; bios/bios.c gives them (read for facts: that file is MPL-2.0); the DS's
;;;; BIOS is taken to do the same, which no test on a DS has checked:
;;;;
;;;; - Div: the quotient, the remainder, the quotient's magnitude in R0, R1,
;;;;   R3; a zero denominator gives R0 1 (-1 for a negative numerator), R1
;;;;   the numerator, R3 1 (the BIOS would loop for ever); 80000000h by -1
;;;;   gives 80000000h, 0, 80000000h.
;;;; - Sqrt: the integer square root, rounded down.
;;;; - CpuSet: the count (bits 0-20), fill (24), words (26); CpuFastSet:
;;;;   words, the count rounded up to 8. A fill reads its unit once.
;;;;   Halfwords from an odd address are the CPU's LDRH's: on the ARM7TDMI
;;;;   (the model's :half-rotate) the high byte alone, else the halfword.
;;;; - BitUnPack: input widths 1, 2, 4, 8; output 1-32 no narrower; the
;;;;   offset added to units not zero (to all with its bit 31); a last
;;;;   partial word written as a byte, halfword or word.
;;;; - LZ77, Huffman, RL, the difference unfilters: their streams. The calls
;;;;   that write halfwords (the GBA's "Vram" ones, the DS's "Write16bit")
;;;;   hold a byte until its pair: a back reference to it reads what memory
;;;;   holds. A header read as an LDR rotates for an unaligned source;
;;;;   Huffman's width 0 is 8, and one that does not divide 32 (or 1) decodes
;;;;   nothing. Huffman and the unfilters leave where their streams ended in
;;;;   *BIOS-SRC-END* and *BIOS-DST-END* (the GBA's BIOS leaves them in R0 and
;;;;   R1).

(in-package :sys.gbads)

(defmacro cr8 (a) `(cpu-read 8 ,a))
(defmacro cr16 (a) `(cpu-read 16 ,a))
(defmacro cr32 (a) `(cpu-read 32 ,a))
(defmacro cw8 (a v) `(cpu-write 8 ,a ,v))
(defmacro cw16 (a v) `(cpu-write 16 ,a ,v))
(defmacro cw32 (a v) `(cpu-write 32 ,a ,v))
(defmacro s32 (v) "V's 32 bits as a signed integer" `(sext 32 (wrap 32 ,v)))

;; the BIOS's LDRH of a halfword at S, as the CPU's model gives it (src/isa/a32/ldst.lisp's load-value)
(defmacro bios-half (s)
  (if (a32-has :half-rotate) `(ash (cr16 ,s) (if (logbitp 0 ,s) -8 0)) `(cr16 ,s)))

(declaim (type u32 *bios-src-end* *bios-dst-end*))
(defparameter *bios-src-end* 0)
(defparameter *bios-dst-end* 0)

;;; ---- arithmetic ------------------------------------------------------------------------------------------

(defun bios-div (n d)
  (declare (type s64 n d))
  (cond ((= d 0) (setf (gr 0) (if (< n 0) #xFFFFFFFF 1) (gr 1) (wrap 32 n) (gr 3) 1))
        ((and (= n -2147483648) (= d -1)) (setf (gr 0) #x80000000 (gr 1) 0 (gr 3) #x80000000))
        (t (let ((q (truncate n d)))
             (declare (type s64 q))
             (setf (gr 0) (wrap 32 q) (gr 1) (wrap 32 (rem n d)) (gr 3) (wrap 32 (abs q))))))
  nil)

(defun bios-sqrt (v)
  "the integer square root of V, rounded down"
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

;;; ---- copies ------------------------------------------------------------------------------------------------

(defun bios-cpu-set (src dst control fast)
  "CpuSet (FAST 0) and CpuFastSet (1): a fill reads its unit once"
  (declare (type u32 src dst control) (type u8 fast))
  (let ((count (logand control #x1FFFFF)) (fill (logbitp 24 control)) (s src) (d dst) (v 0))
    (declare (type u32 count s d v))
    (when (= fast 1) (setq count (logand (+ count 7) (lognot 7))))
    (if (or (= fast 1) (logbitp 26 control))
        (progn
          (when fill (setq v (cr32 s)))
          (dotimes (i count)
            (unless fill (setq v (cr32 s)))
            (cw32 d v)
            (setq s (wrap 32 (+ s 4)) d (wrap 32 (+ d 4)))))
        (progn
          (when fill (setq v (bios-half s)))
          (dotimes (i count)
            (unless fill (setq v (bios-half s)))
            (cw16 d v)
            (setq s (wrap 32 (+ s 2)) d (wrap 32 (+ d 2)))))))
  nil)

;;; ---- unpacking and decompression -------------------------------------------------------------------------

(defun bios-bit-unpack (src dst info)
  (declare (type u32 src dst info))
  (let ((len (cr16 info)) (in-w (cr8 (+ info 2))) (out-w (cr8 (+ info 3))) (offset (cr32 (+ info 4))))
    (declare (type u32 len in-w out-w offset))
    (when (and (or (= in-w 1) (= in-w 2) (= in-w 4) (= in-w 8))
               (or (= out-w 1) (= out-w 2) (= out-w 4) (= out-w 8) (= out-w 16) (= out-w 32))
               (>= out-w in-w))
      (let ((zeros (logbitp 31 offset)) (off (logand offset #x7FFFFFFF)) (word 0) (held 0) (d dst)
            (in-mask (- (ash 1 in-w) 1)) (out-mask (if (= out-w 32) #xFFFFFFFF (- (ash 1 out-w) 1))))
        (declare (type u32 off word held d in-mask out-mask))
        (dotimes (i len)
          (let ((byte (cr8 (wrap 32 (+ src i)))) (bit 0))
            (declare (type u32 byte bit))
            (loop while (< bit 8)
                  do (let ((v (logand (ash byte (- bit)) in-mask)))
                       (declare (type u32 v))
                       (when (or (/= v 0) zeros) (setq v (logand (+ v off) out-mask)))
                       (setq word (logior word (wrap 32 (ash v held))) held (+ held out-w))
                       (when (= held 32) (cw32 d word) (setq d (wrap 32 (+ d 4)) word 0 held 0)))
                     (setq bit (+ bit in-w)))))
        (cond ((= held 0) nil)
              ((<= held 8) (cw8 d word))
              ((<= held 16) (cw16 d word))
              (t (cw32 d word))))))
  nil)

;; the writer of decompressed bytes: one at a time, or two at a time as a halfword (the calls that write halfwords)
(declaim (type u32 *out-at*) (type u8 *out-half* *out-held*) (type u32 *out-low*))
(defparameter *out-at* 0)
(defparameter *out-half* 0)
(defparameter *out-held* 0)
(defparameter *out-low* 0)

(defun out-start (at half) (declare (type u32 at) (type u8 half)) (setq *out-at* at *out-half* half *out-held* 0) nil)

(defun out-put (byte)
  (declare (type u32 byte))
  (cond ((= *out-half* 0) (cw8 *out-at* byte))
        ((= *out-held* 0) (setq *out-low* byte *out-held* 1))
        (t (cw16 (logand *out-at* (lognot 1)) (logior *out-low* (ash byte 8))) (setq *out-held* 0)))
  (setq *out-at* (wrap 32 (+ *out-at* 1)))
  nil)

(defun out-end ()
  "a byte the halfwords' writer still holds, written alone in its halfword"
  (when (and (= *out-half* 1) (= *out-held* 1)) (cw16 (logand *out-at* (lognot 1)) *out-low*) (setq *out-held* 0))
  nil)

(defun bios-lz77 (source dst half)
  (declare (type u32 source dst) (type u8 half))
  (let* ((turn (* 8 (logand source 3))) (header (rotr 32 (cr32 source) turn))
         (size (ash header -8)) (made 0) (src (wrap 32 (+ source 4))))
    (declare (type u32 turn header size made src))
    (out-start dst half)
    (loop while (< made size)
          do (let ((flags (cr8 src)) (bit 0))
               (declare (type u32 flags bit))
               (setq src (wrap 32 (+ src 1)))
               (loop while (and (< bit 8) (< made size))
                     do (if (not (logbitp 7 flags))
                            (progn (out-put (cr8 src)) (setq src (wrap 32 (+ src 1)) made (+ made 1)))
                            (let* ((first (cr8 src)) (second (cr8 (wrap 32 (+ src 1)))) (len (+ (ash first -4) 3))
                                   (dist (+ (logior (ash (logand first 15) 8) second) 1)) (i 0))
                              (declare (type u32 first second len dist i))
                              (setq src (wrap 32 (+ src 2)))
                              (loop while (and (< i len) (< made size))
                                    do (out-put (cr8 (wrap 32 (- *out-at* dist))))
                                       (setq i (+ i 1) made (+ made 1)))))
                        (setq flags (wrap 8 (ash flags 1)) bit (+ bit 1)))))
    (out-end))
  nil)

(defun bios-huffman (source dst)
  (declare (type u32 source dst))
  (let* ((src (logand source (lognot 3))) (header (cr32 src)) (bits (if (= (logand header 15) 0) 8 (logand header 15)))
         (remaining (ash header -8)) (tree (wrap 32 (+ src 5))) (at tree) (node 0) (block 0) (seen 0) (d dst))
    (declare (type u32 src header bits remaining tree at node block seen d))
    ;; a width it refuses leaves the ends where they were given
    (setq *bios-src-end* source *bios-dst-end* dst)
    (unless (or (/= (mod 32 bits) 0) (= bits 1))
      (setq src (wrap 32 (+ src 5 (* 2 (cr8 (+ src 4))) 1)) node (cr8 at))
      (loop while (> remaining 0)
            do (let ((stream (cr32 src)) (left 32))
                 (declare (type u32 stream left))
                 (setq src (wrap 32 (+ src 4)))
                 (loop while (and (> left 0) (> remaining 0))
                       do (let ((next (+ (logand at (lognot 1)) (* 2 (logand node #x3F)) 2)) (right (logbitp 31 stream)))
                            (declare (type u32 next))
                            (if (not (logbitp (if right 6 7) node))
                                (setq at (if right (+ next 1) next) node (cr8 at))
                                (let ((symbol (cr8 (if right (+ next 1) next))))
                                  (declare (type u32 symbol))
                                  (setq block (logior block (wrap 32 (ash (logand symbol (- (ash 1 bits) 1)) seen)))
                                        seen (+ seen bits) at tree node (cr8 tree))
                                  (when (= seen 32)
                                    (cw32 d block)
                                    (setq d (wrap 32 (+ d 4)) remaining (if (> remaining 4) (- remaining 4) 0)
                                          block 0 seen 0)))))
                          (setq left (- left 1) stream (wrap 32 (ash stream 1))))))
      (setq *bios-src-end* src *bios-dst-end* d)))
  nil)

(defun bios-run-length (source dst half)
  (declare (type u32 source dst) (type u8 half))
  (let ((size (ash (cr32 source) -8)) (made 0) (src (wrap 32 (+ source 4))))
    (declare (type u32 size made src))
    (out-start dst half)
    (loop while (< made size)
          do (let ((flag (cr8 src)))
               (declare (type u32 flag))
               (setq src (wrap 32 (+ src 1)))
               (if (logbitp 7 flag)
                   (let ((byte (cr8 src)) (n (+ (logand flag #x7F) 3)))
                     (declare (type u32 byte n))
                     (setq src (wrap 32 (+ src 1)))
                     (loop while (and (> n 0) (< made size)) do (out-put byte) (setq n (- n 1) made (+ made 1))))
                   (let ((n (+ (logand flag #x7F) 1)))
                     (declare (type u32 n))
                     (loop while (and (> n 0) (< made size))
                           do (out-put (cr8 src)) (setq src (wrap 32 (+ src 1)) n (- n 1) made (+ made 1)))))))
    (out-end))
  nil)

(defun bios-unfilter (source dst in-w out-w)
  "the difference unfilters: IN-W bytes a unit in, OUT-W out (8-bit units paired into halfwords for 1 and 2)"
  (declare (type u32 source dst) (type u8 in-w out-w))
  (let* ((src (logand source (lognot 3))) (remaining (s32 (ash (cr32 src) -8))) (prev 0) (d dst) (held 0) (pair 0))
    (declare (type u32 src prev d held pair) (type s64 remaining))
    (setq src (wrap 32 (+ src 4)))
    (loop while (> remaining 0)
          do (let ((v (if (= in-w 2) (wrap 16 (+ (cr16 src) prev)) (wrap 8 (+ (cr8 src) prev)))))
               (declare (type u32 v))
               (setq prev v src (wrap 32 (+ src in-w)))
               (cond ((and (= out-w 2) (= in-w 1))
                      (setq held (logior held (ash v (* 8 pair))) pair (+ pair 1))
                      (when (= pair 2)
                        (cw16 d held)
                        (setq d (wrap 32 (+ d 2)) remaining (- remaining 2) pair 0 held 0)))
                     ((= out-w 1) (cw8 d v) (setq d (wrap 32 (+ d 1)) remaining (- remaining 1)))
                     (t (cw16 d v) (setq d (wrap 32 (+ d 2)) remaining (- remaining 2))))))
    (setq *bios-src-end* src *bios-dst-end* d))
  nil)

;;; ---- the interrupt's entry and return, the waits' frames ---------------------------------------------------
;;; Both BIOSes' IRQ stub and their calls that wait are one routine ([SCARLETNX-AGB] src/agb/cpu/cpu.c,
;;; [SCARLETNX-NDS] src/nds/bios/bios.c): at the IRQ vector R0-R3, R12 and LR pushed on the IRQ stack, R0 a
;;; value of the machine's, LR the stub's return, then the handler the game left in the machine's slot (ARM or
;;; Thumb by its bit 0); with none there the interrupt returns at once, +BIOS-IDLE-IRQ-CYCLES+ later. The
;;; return pops them, the CPSR from the SPSR, the pc LR - 4. A call that waits keeps the caller's CPSR, R11, R12
;;; and return on the supervisor's stack, goes to system mode in ARM state with the caller's I bit, R2 and LR
;;; on its stack, LR the waits' return; that return undoes it. IntrWait's check takes the flags R1 names out of
;;; those the game's handler keeps (the machine's place, +BIOS-FLAGS-WIDTH+ bits), IME on. With +BIOS-WAIT-REGS+
;;; the registers the GBA's BIOS leaves, as mGBA's tests saw them: R11 the system mode and the caller's I bit at
;;; a wait, R0 the flags found and R2 the rest after the check. The machine's hooks give the places and the
;;; addresses (the machine's bios/ defines them again); BIOS-LEFT tells it where control leaves the BIOS
;;; (the GBA's last fetched opcode).

(declaim (type u64 *bios-calls* *bios-unknown* *bios-irqs*) (type u32 *bios-unknown-last*))
(defparameter *bios-calls* 0)
(defparameter *bios-unknown* 0)
(defparameter *bios-unknown-last* 0)
(defparameter *bios-irqs* 0)

(defconstant +bios-left-irq+ 1)          ; into the game's IRQ handler
(defconstant +bios-left-irq-return+ 2)   ; back from it through the BIOS
(defconstant +bios-left-swi+ 3)          ; back from a call

(declaim (notinline bios-handler-slot bios-irq-r0 bios-irq-return-at bios-swi-return-at bios-flags-at bios-left))
(defun bios-handler-slot () "the address of the word the game leaves its IRQ handler in" 0)
(defun bios-irq-r0 () "R0 when the BIOS calls the handler" 0)
(defun bios-irq-return-at () "the stub's return the handler returns to" 0)
(defun bios-swi-return-at () "the waits' return" 0)
(defun bios-flags-at () "the address of the flags the game's handler sets for IntrWait" 0)
(defun bios-left (where) "control leaves the BIOS at WHERE (+BIOS-LEFT-...+)" (declare (type u8 where) (ignore where)) nil)

(defun bios-irq-enter ()
  (let ((handler (cr32 (bios-handler-slot))))
    (declare (type u32 handler))
    (if (= handler 0)
        (progn (cpu-cpsr-set (cpu-spsr))
               (setf (arm-pc (running-arm)) (logand (wrap 32 (- (gr 14) 4))
                                            (if (logbitp 5 (arm-cpsr (running-arm))) #xFFFFFFFE #xFFFFFFFC)))
               (setq *cycles* (+ *cycles* +bios-idle-irq-cycles+)))
        (let ((sp (wrap 32 (- (gr 13) 24))))
          (declare (type u32 sp))
          (setq *bios-irqs* (+ *bios-irqs* 1))
          (dotimes (i 4) (cw32 (+ sp (* 4 i)) (gr i)))
          (cw32 (+ sp 16) (gr 12))
          (cw32 (+ sp 20) (gr 14))
          (setf (gr 13) sp (gr 0) (bios-irq-r0) (gr 14) (bios-irq-return-at))
          (bios-left +bios-left-irq+)
          (cpu-jump handler))))
  nil)

(defun bios-irq-return ()
  (let ((sp (gr 13)))
    (declare (type u32 sp))
    (dotimes (i 4) (setf (gr i) (cr32 (+ sp (* 4 i)))))
    (setf (gr 12) (cr32 (+ sp 16)) (gr 14) (cr32 (+ sp 20)) (gr 13) (wrap 32 (+ sp 24)))
    (let ((back (gr 14)))
      (declare (type u32 back))
      (cpu-cpsr-set (cpu-spsr))
      (setf (arm-pc (running-arm)) (logand (wrap 32 (- back 4)) (if (logbitp 5 (arm-cpsr (running-arm))) #xFFFFFFFE #xFFFFFFFC)))))
  (bios-left +bios-left-irq-return+)
  nil)

(defun bios-wait-enter ()
  "in supervisor mode from the SWI's vector: the caller's frame on the supervisor stack, system mode in ARM
   state with the caller's I bit, R2 and LR on its stack, LR the waits' return"
  (let ((caller (cpu-spsr)) (back (gr 14)))
    (declare (type u32 caller back))
    (let ((sp (wrap 32 (- (gr 13) 16))))
      (declare (type u32 sp))
      (cw32 sp caller) (cw32 (+ sp 4) (gr 11)) (cw32 (+ sp 8) (gr 12)) (cw32 (+ sp 12) back)
      (setf (gr 13) sp))
    (cpu-mode-set #x1F)
    (setf (arm-cpsr (running-arm)) (logior (logand (arm-cpsr (running-arm)) (lognot #xA0)) (logand caller #x80)))
    (let ((sp (wrap 32 (- (gr 13) 8))))
      (declare (type u32 sp))
      (cw32 sp (gr 2)) (cw32 (+ sp 4) (gr 14))
      (setf (gr 13) sp (gr 14) (bios-swi-return-at))
      (when (= +bios-wait-regs+ 1) (setf (gr 11) (logior (logand caller #x80) #x1F)))))
  nil)

(defun bios-wait-return ()
  "R2 and LR back from the system stack, then the caller's frame from the supervisor's"
  (let ((sp (gr 13)))
    (declare (type u32 sp))
    (setf (gr 2) (cr32 sp) (gr 14) (cr32 (+ sp 4)) (gr 13) (wrap 32 (+ sp 8))))
  (cpu-mode-set #x13)
  (let* ((sp (gr 13)) (caller (cr32 sp)) (back (cr32 (+ sp 12))))
    (declare (type u32 sp caller back))
    (setf (gr 11) (cr32 (+ sp 4)) (gr 12) (cr32 (+ sp 8)) (gr 13) (wrap 32 (+ sp 16)) (gr 14) back)
    (arm-set-spsr-of (running-arm) caller)
    (cpu-cpsr-set caller)
    (setf (arm-pc (running-arm)) (logand back (if (logbitp 5 caller) #xFFFFFFFE #xFFFFFFFC))))
  (bios-left +bios-left-swi+)
  nil)

(defmacro bios-flags-read (a) (if (= +bios-flags-width+ 16) `(cr16 ,a) `(cr32 ,a)))
(defmacro bios-flags-write (a v) (if (= +bios-flags-width+ 16) `(cw16 ,a ,v) `(cw32 ,a ,v)))

(defun intr-check ()
  "the interrupts R1 names that the game's handler flagged, taken out of its flags; IME on -> the ones found"
  (let* ((at (bios-flags-at)) (flags (bios-flags-read at)) (found (logand flags (gr 1))))
    (declare (type u32 at flags found))
    (unless (= found 0) (bios-flags-write at (logxor flags found)))
    (when (= +bios-wait-regs+ 1) (setf (gr 0) found (gr 2) (logxor flags found)))
    (setq *ime* 1)
    found))

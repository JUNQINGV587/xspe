;;;; flipvsync.lisp - VSYNC flips on the deterministic scheduler: each shows at a vblank, and a full command
;;;; buffer waits for the FIFO.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A PPU program in the default flip mode (VSYNC) queues 6 flips back to back, faster than the vblank,
;;;; then waits for its flip handler's 6 calls. The handler records cellGcmGetLastFlipTime and
;;;; cellGcmGetVBlankCount: one flip a vblank, each at its vblank's time. Then a seventh flip waits in the
;;;; first segment of the command buffer while the program fills both segments with commands, as a game's
;;;; inline commands do, calling context->callback at each segment's end: the callback that wraps back into
;;;; the segment the FIFO waits in returns only once that flip showed and the RSX left it, and every
;;;; command written runs (REF is the last one's).
(in-package :sys.ps3.lv2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun gcall (name)
    "call cellGcmSys's NAME through its HLE thunk (clobbers r0, ctr, lr)"
    (let ((a (hle-thunk-address (hfn-index (find-hle-fn "cellGcmSys" name)))))
      `((lis 0 ,(ash a -16)) (ori 0 0 ,(logand a #xFFFF)) (mtctr 0) (bctrl))))

  ;; data at prog-data (r30): +0 handler calls, +#x40 the time the 6 flips were queued, +#x48.. the time
  ;; after each wrap, +#x60 wraps, +#x80 the handler's OPD, +#x100.. 16 bytes a handler call (flip time,
  ;; vblank count), +#x700 the context pointer
  (defparameter *fv-asm*
    `(main-v
      (lis 30 4)
      (addi 3 30 #x700) (lis 4 1) (lis 5 #x10) (lis 6 #x3010) ,@(gcall "_cellGcmInitBody")
      (li 3 0) (li 4 0) (li 5 256) (li 6 64) (li 7 32) ,@(gcall "cellGcmSetDisplayBuffer")
      (li 3 1) (lis 4 0) (ori 4 4 #x8000) (li 5 256) (li 6 64) (li 7 32) ,@(gcall "cellGcmSetDisplayBuffer")
      (addi 3 30 #x80) ,@(gcall "cellGcmSetFlipHandler")
      ;; 6 flips, back to back
      (li 29 0)
      v-flip
      (lwz 3 #x700 30) (andi. 4 29 1) ,@(gcall "cellGcmSetFlip")
      (addi 29 29 1) (cmpwi 29 6) (bne v-flip)
      ,@(hcall "sys_time_get_system_time") (std 3 #x40 30)
      v-wait
      (lwz 5 0 30) (cmpwi 5 6) (beq v-shown)
      (li 3 1000) ,@(syscall 141)
      (b v-wait)
      v-shown
      ;; a seventh flip waits in the first segment; fill the buffer past it
      (lwz 3 #x700 30) (li 4 0) ,@(gcall "cellGcmSetFlip")
      (li 29 1)
      v-fill
      (lwz 9 #x700 30) (lwz 10 8 9) (lwz 11 4 9)
      (addi 12 10 8192) (cmplw 12 11) (bgt v-wrap)      ; the word at end stays free for the jump
      (lis 5 #x5FFC) (ori 5 5 #x0050)        ; NV406E_SET_REFERENCE, 2047 arguments, not incrementing
      (stw 5 0 10)
      (li 6 2047) (mtctr 6) (addi 7 10 4)
      v-args
      (stw 29 0 7) (addi 7 7 4) (bdnz v-args)
      (stw 7 8 9)
      (addi 29 29 1)
      (b v-fill)
      v-wrap
      (lwz 8 #x60 30) (cmpwi 8 3) (beq v-done)
      (mr 3 9) (li 4 2048) (lwz 12 12 9) (lwz 0 0 12) (lwz 2 4 12) (mtctr 0) (bctrl)
      ,@(hcall "sys_time_get_system_time")
      (lwz 8 #x60 30) (slwi 7 8 3) (add 7 7 30) (std 3 #x48 7)
      (addi 8 8 1) (stw 8 #x60 30)
      (b v-fill)
      v-done
      (stw 29 #x64 30)
      (li 3 0) ,@(syscall 41)

      handler
      (mflr 31) (lis 30 4)
      ,@(gcall "cellGcmGetLastFlipTime") (mr 26 3)
      ,@(gcall "cellGcmGetVBlankCount")
      (lwz 28 0 30) (slwi 27 28 4) (add 27 27 30) (std 26 #x100 27) (std 3 #x108 27)
      (addi 28 28 1) (stw 28 0 30)
      (mtlr 31) (blr))))

(defconstant fv-org #x30000)

(defmacro define-fv-program (name)
  `(define-words ,name ,(ppu-assemble *fv-asm* fv-org)))

(define-fv-program *fv-prog*)

(defmacro fv-label (label) (asm-label *fv-asm* label fv-org))

(defvar *cpu* (make-ppu))
(declaim (type ppu *cpu*))

(defun fv-word (offset) (mem-read 64 (+ prog-data offset)))

(defun fv-line (label value)
  (declare (type (unsigned-byte 64) value))
  (host-write-string label)
  (host-write-udec value)
  (host-newline))

(define-entry main "main" ()
  (sched-program *cpu* (fv-label main-v))
  (dotimes (i (length *fv-prog*))
    (mem-write 32 (+ fv-org (* 4 i)) (aref *fv-prog* i)))
  (mem-write 32 (+ prog-data #x80) (fv-label handler))
  (sched-run *cpu* 100000000)
  (host-write-string "stop ") (host-write-dec *sched-stop*) (host-newline)
  (fv-line "6 flips queued at us " (fv-word #x40))
  (fv-line "  before the first vblank (us) " (vblank-time 1))
  (dotimes (k 7)
    (let ((at (fv-word (+ #x100 (* 16 k)))) (v (fv-word (+ #x108 (* 16 k)))))
      (host-write-string "flip ") (host-write-udec (+ k 1))
      (host-write-string ": at us ") (host-write-udec at)
      (host-write-string ", vblank ") (host-write-udec v)
      (host-write-string ", at its vblank's time ") (host-write-udec (if (= at (vblank-time v)) 1 0))
      (host-newline)))
  (fv-line "handler calls " (mem-read 32 prog-data))
  (dotimes (k 3)
    (host-write-string "wrap ") (host-write-udec (+ k 1))
    (host-write-string " returned at us ") (host-write-udec (fv-word (+ #x48 (* 8 k))))
    (host-write-string ", after the seventh flip showed ")
    (host-write-udec (if (>= (fv-word (+ #x48 (* 8 k))) (fv-word (+ #x100 (* 16 6)))) 1 0))
    (host-newline))
  ;; what was written after the last wrap runs too: every command reached the RSX
  (gcm-flush (mem-read 32 (+ prog-data #x700)))
  (fv-line "rsx status " (rsx-status *gcm-rsx*))
  (fv-line "ref " (guest-ref cell-gcm-control ref *gcm-control*))
  (fv-line "  the last filler's " (- (mem-read 32 (+ prog-data #x64)) 1)))

#-ctil (main)

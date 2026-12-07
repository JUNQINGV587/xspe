;;;; mmio.lisp - the NV2A's MMIO BAR: each block's reads and writes, interrupts, the vblank, reset.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The effects are [XEMU]'s (pmc.c, pbus.c, pfifo.c, ptimer.c, pfb.c, pgraph.c,
;;;; pcrtc.c, pramdac.c, user.c, nv2a.c). A register without an effect keeps the
;;;; value last written. Each block's write function takes the word's offset in
;;;; the block, the value and the byte mask of the lanes written (an access of 1
;;;; or 2 bytes), so that a write-1-to-clear register clears only the written
;;;; bits. A block the area does not describe (*NV2A-OTHER-BLOCKS*) reads 0, drops
;;;; writes, and its name is said one time.

(in-package :isa.nv2a)

(defmacro merge-lanes (old v mask) `(logior (logand ,old (logxor ,mask #xFFFFFFFF)) (logand ,v ,mask)))

;;; ---- interrupts ([XEMU] nv2a.c nv2a_update_irq) -------------------------------------------------

;; PMC_INTR_0's bits for the units ([XEMU] nv2a_regs.h)
(defconstant +pmc-intr-pfifo+ (ash 1 8))
(defconstant +pmc-intr-pgraph+ (ash 1 12))
(defconstant +pmc-intr-ptimer+ (ash 1 20))
(defconstant +pmc-intr-pcrtc+ (ash 1 24))

(defmacro unit-bit (p bit pending enabled)
  "P with BIT set when PENDING and ENABLED share a bit, else cleared"
  `(if (/= (logand ,pending ,enabled) 0) (logior ,p ,bit) (logand ,p (logxor ,bit #xFFFFFFFF))))

(defun nv2a-update-irq (nv2a)
  "PMC_INTR_0's unit bits: a unit's bit is set while one of its pending interrupts is enabled"
  (declare (type nv2a nv2a))
  (let ((p (nreg pmc-intr-0)))
    (declare (type u32 p))
    (setq p (unit-bit p +pmc-intr-pfifo+ (nreg pfifo-intr-0) (nreg pfifo-intr-en-0))
          p (unit-bit p +pmc-intr-pcrtc+ (nreg pcrtc-intr-0) (nreg pcrtc-intr-en-0))
          p (unit-bit p +pmc-intr-pgraph+ (nreg pgraph-intr) (nreg pgraph-intr-en))
          p (unit-bit p +pmc-intr-ptimer+ (nreg ptimer-intr-0) (nreg ptimer-intr-en-0)))
    (setf (nreg pmc-intr-0) p))
  nil)

(defun nv2a-irq (nv2a)
  "the interrupt line: 1 while PMC_INTR_0 and PMC_INTR_EN_0 are both nonzero ([XEMU] nv2a.c)"
  (declare (type nv2a nv2a))
  (b2i (and (/= (nreg pmc-intr-0) 0) (/= (nreg pmc-intr-en-0) 0))))

(defun nv2a-vblank (nv2a)
  "the display's vertical blank: PCRTC_INTR_0 VBLANK ([XEMU] nv2a.c)"
  (declare (type nv2a nv2a))
  (setf (nreg pcrtc-intr-0) (logior (nreg pcrtc-intr-0) 1))
  (nv2a-update-irq nv2a))

;;; ---- the blocks --------------------------------------------------------------------------------

(defmacro block-slot (block offset) `(+ ,(fourth (nv2a-block block)) (ash ,offset -2)))
(defmacro reg-at (block offset) `(aref (nv2a-regs nv2a) (block-slot ,block ,offset)))
(defmacro roff (name) (nv2a-register-offset name))

(defun pmc-read (nv2a a)
  (declare (type nv2a nv2a) (type u32 a))
  (if (= a (roff pmc-boot-0)) #x02A000A3 (reg-at pmc a)))

(defun pmc-write (nv2a a v mask)
  (declare (type nv2a nv2a) (type u32 a v mask))
  (cond ((= a (roff pmc-intr-0))
         (setf (nreg pmc-intr-0) (logand (nreg pmc-intr-0) (logxor (logand v mask) #xFFFFFFFF)))
         (nv2a-update-irq nv2a))
        (t (setf (reg-at pmc a) (merge-lanes (reg-at pmc a) v mask))
           (nv2a-update-irq nv2a)))
  nil)

(defun pbus-read (nv2a a)
  "the PCI configuration's first words: NVIDIA's vendor #x10DE, device #x02A0, class VGA, revision #xA1"
  (declare (type nv2a nv2a) (type u32 a))
  (cond ((= a (roff pbus-pci-nv-0)) #x02A010DE)
        ((= a (roff pbus-pci-nv-2)) #x030000A1)
        (t (reg-at pbus a))))

(defun pbus-write (nv2a a v mask)
  (declare (type nv2a nv2a) (type u32 a v mask))
  (setf (reg-at pbus a) (merge-lanes (reg-at pbus a) v mask))
  nil)

(defun pfifo-read (nv2a a)
  (declare (type nv2a nv2a) (type u32 a))
  (cond ((= a (roff pfifo-runout-status)) #x10)                  ; LOW_MARK: empty
        ;; CACHE1_STATUS: LOW_MARK, the cache empty: the pusher runs its methods through (pfifo.lisp), none
        ;; stays in CACHE1 between runs ([XEMU] nv2a.c sets it at reset, pfifo.c after the puller's methods)
        ((= a (roff pfifo-status)) (logior (reg-at pfifo a) #x10))
        ((= a (roff pfifo-dma-ctl)) (logior (reg-at pfifo a) #x80000000))   ; VALID
        (t (reg-at pfifo a))))

(defun pfifo-write (nv2a a v mask)
  (declare (type nv2a nv2a) (type u32 a v mask))
  (if (= a (roff pfifo-intr-0))
      (setf (nreg pfifo-intr-0) (logand (nreg pfifo-intr-0) (logxor (logand v mask) #xFFFFFFFF)))
      (setf (reg-at pfifo a) (merge-lanes (reg-at pfifo a) v mask)))
  (nv2a-update-irq nv2a))

;; PTIMER ([XEMU] ptimer.c): the time is the core clock's ticks scaled by DENOMINATOR / NUMERATOR,
;; in units of 32 (the low 5 bits read 0), 61 bits
(defun ptimer-now (nv2a)
  (declare (type nv2a nv2a))
  (let* ((ns (nv2a-clock-ns)) (clk (nv2a-core-clock nv2a))
         (ticks (wrap 64 (+ (* (floor ns 1000000000) clk) (floor (* (mod ns 1000000000) clk) 1000000000))))
         (scaled (floor (wrap 64 (* ticks (nreg ptimer-denominator))) (max 1 (nreg ptimer-numerator)))))
    (declare (type u64 ns ticks scaled) (type u32 clk))
    (logand (wrap 64 (ash scaled 5)) #x1FFFFFFFFFFFFFE0)))

(defun ptimer-read (nv2a a)
  (declare (type nv2a nv2a) (type u32 a))
  (cond ((= a (roff ptimer-time-0)) (logand (ptimer-now nv2a) #xFFFFFFFF))
        ((= a (roff ptimer-time-1)) (logand (ash (ptimer-now nv2a) -32) #x1FFFFFFF))
        (t (reg-at ptimer a))))

(defun ptimer-write (nv2a a v mask)
  (declare (type nv2a nv2a) (type u32 a v mask))
  (if (= a (roff ptimer-intr-0))
      (setf (nreg ptimer-intr-0) (logand (nreg ptimer-intr-0) (logxor (logand v mask) #xFFFFFFFF)))
      (setf (reg-at ptimer a) (merge-lanes (reg-at ptimer a) v mask)))
  (nv2a-update-irq nv2a))

(defun pfb-read (nv2a a)
  (declare (type nv2a nv2a) (type u32 a))
  (cond ((= a (roff pfb-cstatus)) (nv2a-ram-size))   ; the RAM's size
        ((= a (roff pfb-wbc)) 0)                     ; no flush pending
        (t (reg-at pfb a))))

(defun pfb-write (nv2a a v mask)
  (declare (type nv2a nv2a) (type u32 a v mask))
  (setf (reg-at pfb a) (merge-lanes (reg-at pfb a) v mask))
  nil)

(defun pgraph-read (nv2a a)
  (declare (type nv2a nv2a) (type u32 a))
  (when (= a (roff pgraph-rdi-data))
    (nv2a-refuse-block nv2a 15 "PGRAPH RDI (the internal RAMs: the read reads 0)"))
  (reg-at pgraph a))

(defun pgraph-write (nv2a a v mask)
  (declare (type nv2a nv2a) (type u32 a v mask))
  (cond ((= a (roff pgraph-intr))
         (setf (nreg pgraph-intr) (logand (nreg pgraph-intr) (logxor (logand v mask) #xFFFFFFFF)))
         ;; a stall ends with its interrupt ([XEMU] pgraph.c)
         (when (= (logand (nreg pgraph-intr) (ash 1 20)) 0) (setf (nv2a-wait-nop nv2a) 0))
         (when (= (logand (nreg pgraph-intr) (ash 1 12)) 0) (setf (nv2a-wait-switch nv2a) 0)))
        ((= a (roff pgraph-increment))
         ;; READ_3D: the display read the surface; READ := (READ + 1) mod MODULO
         (when (/= (logand v 2) 0) (pgraph-surface-step nv2a 24)))
        ((= a (roff pgraph-rdi-data))
         (nv2a-refuse-block nv2a 15 "PGRAPH RDI (the internal RAMs: the write is dropped)"))
        ((= a (roff pgraph-channel-ctx-trigger))
         ;; READ_IN: CTX_USER from the channel's context in RAMIN
         (when (/= (logand v 1) 0)
           (setf (nreg pgraph-ctx-user)
                 (ramin-read nv2a (ash (logand (nreg pgraph-channel-ctx-pointer) #xFFFF) 4)))))
        (t (setf (reg-at pgraph a) (merge-lanes (reg-at pgraph a) v mask))))
  (nv2a-update-irq nv2a))

(defun pgraph-surface-step (nv2a pos)
  "PGRAPH_SURFACE's 3-bit field at POS (20 WRITE_3D, 24 READ_3D) plus 1, modulo MODULO_3D (bits 28-30)"
  (declare (type nv2a nv2a) (type u8 pos))
  (let* ((s (nreg pgraph-surface)) (m (bit-field s 28 3)))
    (declare (type u32 s))
    (setf (nreg pgraph-surface)
          (dpb (if (= m 0) 0 (mod (+ (bit-field s pos 3) 1) m)) (byte 3 pos) s)))
  nil)

(defun pcrtc-read (nv2a a)
  (declare (type nv2a nv2a) (type u32 a))
  (if (= a (roff pcrtc-raster))
      (let ((r (nv2a-raster nv2a)))                  ; [XEMU] counts a line a read
        (setf (nv2a-raster nv2a) (wrap 32 (+ r 1)))
        r)
      (reg-at pcrtc a)))

(defun pcrtc-write (nv2a a v mask)
  (declare (type nv2a nv2a) (type u32 a v mask))
  (cond ((= a (roff pcrtc-intr-0))
         (setf (nreg pcrtc-intr-0) (logand (nreg pcrtc-intr-0) (logxor (logand v mask) #xFFFFFFFF))))
        ((= a (roff pcrtc-start))
         (setf (nreg pcrtc-start) (logand (merge-lanes (nreg pcrtc-start) v mask) #x07FFFFFF))
         (nv2a-display-start nv2a))
        (t (setf (reg-at pcrtc a) (merge-lanes (reg-at pcrtc a) v mask))))
  (nv2a-update-irq nv2a))

(defun pramdac-read (nv2a a)
  (declare (type nv2a nv2a) (type u32 a))
  (if (= a (roff pramdac-pll-test-counter))
      #xF8000000                                     ; the four PLLs locked (bits 27, 29-31)
      (reg-at pramdac a)))

(defun pramdac-write (nv2a a v mask)
  (declare (type nv2a nv2a) (type u32 a v mask))
  (setf (reg-at pramdac a) (merge-lanes (reg-at pramdac a) v mask))
  (when (= a (roff pramdac-nvpll-coeff))
    ;; the core clock: crystal 16666666 Hz times N / 2^P / M
    (let* ((c (nreg pramdac-nvpll-coeff))
           (m (bit-field c 0 8)) (n (bit-field c 8 8)) (p (bit-field c 16 3)))
      (setf (nv2a-core-clock nv2a) (if (= m 0) 0 (floor (floor (* 16666666 n) (ash 1 p)) m)))))
  nil)

;;; ---- the display ------------------------------------------------------------------------------

(defun nv2a-display-start (nv2a)
  "PCRTC_START was written: the image at START is shown. Its size, pitch and format are the colour
   surface's (the Kelvin state: the pass's size, attachment 0's pitch, colour target 0's format), as the
   CRTC's own mode registers (PRMCIO) are not described: *unverified* for a display that differs"
  (declare (type nv2a nv2a))
  (let ((gfx (nv2a-gfx nv2a)))
    (gfx-flip gfx 0 (nreg pcrtc-start) (gs pass width) (gs pass height) (gs attachment 0 pitch)
              (gs color-target 0 format)))
  (setf (nv2a-flips nv2a) (wrap 64 (+ (nv2a-flips nv2a) 1)))
  (nv2a-event nv2a +nv2a-event-flip+))

;;; ---- PRAMIN and the channel windows ------------------------------------------------------------

(defun ramin-read (nv2a a)
  "the word at byte offset A of PRAMIN"
  (declare (type nv2a nv2a) (type u32 a))
  (aref (nv2a-ramin nv2a) (logand (ash a -2) 262143)))

(defun nv2a-user-reg (a)
  "the PFIFO CACHE1 register that USER offset A (in a channel's window) stands for: 0 none"
  (declare (type u32 a))
  (case (logand a #xFFFF)
    (#x40 (block-slot pfifo (roff pfifo-dma-put)))
    (#x44 (block-slot pfifo (roff pfifo-dma-get)))
    (#x48 (block-slot pfifo (roff pfifo-ref)))
    (otherwise 0)))

(defun nv2a-user-ok (nv2a a)
  "is the channel of USER offset A the current one, in DMA mode? ([XEMU] user.c)"
  (declare (type nv2a nv2a) (type u32 a))
  (let ((ch (ash a -16)))
    (and (< ch 32) (/= (logand (nreg pfifo-mode) (ash 1 ch)) 0)
         (= ch (logand (nreg pfifo-push1) #x1F))
         (/= (nv2a-user-reg a) 0))))

;;; ---- refusals ----------------------------------------------------------------------------------

(defun nv2a-refuse-block (nv2a k what)
  "an access to a part of the BAR that is not described: counted, WHAT said the first time (K its number)"
  (declare (type nv2a nv2a) (type u8 k) (type string what))
  (setf (nv2a-refused nv2a) (wrap 64 (+ (nv2a-refused nv2a) 1)))
  (when (= (aref (nv2a-said-block nv2a) k) 0)
    (setf (aref (nv2a-said-block nv2a) k) 1)
    (host-write-string "nv2a: ") (host-write-string what)
    (host-write-string " is not described: counted") (host-newline))
  nil)

(defmacro define-nv2a-bar ()
  "NV2A-MMIO-READ and NV2A-MMIO-WRITE: a dispatch on the BAR's blocks, from the tables"
  (flet ((tests (fn args)
           (mapcar (lambda (b)
                     `((and (>= offset ,(second b)) (< offset ,(+ (second b) (third b))))
                       (,(intern (format nil "~A-~A" (symbol-name (first b)) fn) :isa.nv2a)
                        nv2a (logand (- offset ,(second b)) #xFFFFFFFC) ,@args)))
                   *nv2a-blocks*))
         (others (verb)
           (let ((k -1))
             (mapcar (lambda (b)
                       (incf k)
                       `((and (>= offset ,(second b)) (< offset ,(+ (second b) (third b))))
                         (nv2a-refuse-block nv2a ,k ,(format nil "MMIO block ~A (~A)" (symbol-name (first b)) verb))
                         0))
                     *nv2a-other-blocks*))))
    `(progn
       (defun nv2a-mmio-read (nv2a offset size)
         "a read of SIZE bytes (1, 2, 4) at OFFSET in the BAR: the value in the low bytes"
         (declare (type nv2a nv2a) (type u32 offset) (type u8 size))
         (let ((w (cond ,@(tests "READ" nil)
                        ((and (>= offset +nv2a-pramin+) (< offset +nv2a-user+))
                         (ramin-read nv2a (- offset +nv2a-pramin+)))
                        ((and (>= offset +nv2a-user+) (< offset #x1000000))
                         (if (nv2a-user-ok nv2a (- offset +nv2a-user+))
                             (aref (nv2a-regs nv2a) (nv2a-user-reg (- offset +nv2a-user+)))
                             (progn (nv2a-refuse-block nv2a 14 "USER: a channel not current or not in DMA mode, or a register other than DMA_PUT, DMA_GET, REF (the read reads 0)")
                                    0)))
                        ,@(others "reads read 0")
                        (t 0))))
           (declare (type u32 w))
           (logand (ash w (- (* 8 (logand offset 3))))
                   (case size (1 #xFF) (2 #xFFFF) (otherwise #xFFFFFFFF)))))

       (defun nv2a-mmio-write (nv2a offset size value)
         "a write of SIZE bytes (1, 2, 4) of VALUE (in its low bytes) at OFFSET in the BAR"
         (declare (type nv2a nv2a) (type u32 offset value) (type u8 size))
         (let* ((sh (* 8 (logand offset 3)))
                (mask (logand (ash (case size (1 #xFF) (2 #xFFFF) (otherwise #xFFFFFFFF)) sh) #xFFFFFFFF))
                (v (logand (ash value sh) #xFFFFFFFF)))
           (declare (type u32 mask v))
           (cond ,@(tests "WRITE" '(v mask))
                 ((and (>= offset +nv2a-pramin+) (< offset +nv2a-user+))
                  (let ((i (logand (ash (- offset +nv2a-pramin+) -2) 262143)))
                    (setf (aref (nv2a-ramin nv2a) i) (merge-lanes (aref (nv2a-ramin nv2a) i) v mask))))
                 ((and (>= offset +nv2a-user+) (< offset #x1000000))
                  (if (nv2a-user-ok nv2a (- offset +nv2a-user+))
                      (let ((i (nv2a-user-reg (- offset +nv2a-user+))))
                        (setf (aref (nv2a-regs nv2a) i) (merge-lanes (aref (nv2a-regs nv2a) i) v mask)))
                      (nv2a-refuse-block nv2a 14 "USER: a channel not current or not in DMA mode, or a register other than DMA_PUT, DMA_GET, REF (the write is dropped)")))
                 ,@(others "writes are dropped")))
         nil))))

(defmacro define-nv2a-reset ()
  `(defun nv2a-reset (nv2a)
     "the GPU at reset: every register 0, the abstract state's defaults, the counts 0"
     (declare (type nv2a nv2a))
     (let ((gfx (nv2a-gfx nv2a)))
       ,@(mapcar (lambda (f)
                   (let* ((acc (gfx-sym 'gfx (gff-slot f)))
                          (elt (gfx-lisp-type (gff-type f)))
                          (init (or (gff-default f) (if (eq elt 'single-float) 0.0 0))))
                     (if (and (gff-index f) (not (gff-count f)))
                         `(let ((a (,acc gfx))) (dotimes (i ,(gff-index f)) (setf (aref a i) ,init)))
                         `(setf (,acc gfx) ,init))))
                 *gfx-fields*))
     (nv2a-fill (nv2a-regs nv2a) 10240 0)
     (nv2a-fill (nv2a-ramin nv2a) 262144 0)
     (nv2a-fill (nv2a-kelvin nv2a) 2048 0)
     (nv2a-fill (nv2a-program nv2a) 544 0)
     (nv2a-fill (nv2a-constants nv2a) 768 0)
     (nv2a-fill (nv2a-inline nv2a) 65536 0)
     (nv2a-fill (nv2a-attr nv2a) 64 0)
     (setf (nv2a-begin nv2a) 0)
     (nv2a-fill8 (nv2a-said nv2a) 2048)
     (nv2a-fill8 (nv2a-said-block nv2a) 32)
     (nv2a-fill8 (nv2a-said-class nv2a) 256)
     (setf (nv2a-inline-count nv2a) 0 (nv2a-elements nv2a) 0 (nv2a-element-mode nv2a) 0
           (nv2a-array-first nv2a) 0 (nv2a-array-count nv2a) 0
           (nv2a-wait-flip nv2a) 0 (nv2a-wait-nop nv2a) 0 (nv2a-wait-switch nv2a) 0
           (nv2a-core-clock nv2a) 233333324
           (nv2a-words nv2a) 0 (nv2a-methods nv2a) 0 (nv2a-draws nv2a) 0 (nv2a-clears nv2a) 0
           (nv2a-flips nv2a) 0 (nv2a-refused nv2a) 0 (nv2a-raster nv2a) 0)
     ;; [XEMU] nv2a.c, ptimer.c: the NVPLL at 233 MHz, the timer's ratio 1
     (setf (nreg pramdac-nvpll-coeff) #x00011C01 (nreg ptimer-numerator) 1 (nreg ptimer-denominator) 1)
     nil))

(define-nv2a-bar)
(define-nv2a-reset)

;;;; pfifo.lisp - the PFIFO DMA pusher and puller: push buffer words to methods, RAMHT, objects.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pusher reads the current channel's push buffer through the DMA object
;;;; at CACHE1_DMA_INSTANCE, from DMA_GET to DMA_PUT ([XEMU] pfifo.c). A word
;;;; with no method pending is a header:
;;;;
;;;;   (w & #xE0000003) = #x20000000   old jump: GET := w & #x1FFFFFFF
;;;;   (w & 3) = 1                     jump: GET := w & ~3
;;;;   (w & 3) = 2                     call: SUBROUTINE := GET (the next word), GET := w & ~3;
;;;;                                   a call within a call is error CALL
;;;;   w = #x00020000                  return: GET := SUBROUTINE; without a call, error RETURN
;;;;   (w & #xE0030003) = 0            COUNT words to METHOD (w & #x1FFC), SUBCHANNEL (w >> 13) & 7,
;;;;                                   COUNT (w >> 18) & #x7FF; the method goes up by 4 a word
;;;;   (w & #xE0030003) = #x40000000   the same, every word to one method (non-increasing)
;;;;   anything else                   error RESERVED_CMD
;;;;
;;;; An error is kept in DMA_STATE bits 29-31 and suspends the pusher
;;;; (DMA_PUSH STATUS, bit 12) until the CPU clears it. The puller gives each
;;;; data word to the engine of its subchannel: method 0 binds an object (its
;;;; handle through RAMHT to its instance in PRAMIN, whose first word has the
;;;; class); methods #x180-#x1FC take handles, translated through RAMHT to
;;;; instances; the others go to the bound object's class. Kelvin (#x97) is
;;;; described (kelvin.lisp); another class's methods are refused by class.
;;;;
;;;; The pusher stalls, without taking the word, while PGRAPH_FIFO ACCESS is 0,
;;;; after FLIP_STALL until the display read the frame (READ_3D /= WRITE_3D),
;;;; after a trapping NO_OPERATION, or for a channel PGRAPH has not switched to.

(in-package :isa.nv2a)

(defun ramht-hash (nv2a handle)
  "HANDLE's entry in RAMHT for the current channel ([XEMU] pfifo.c ramht_hash): with BITS = log2(the
   table's bytes) - 1, the handle's BITS-bit pieces XORed, XOR the channel << (BITS - 4)"
  (declare (type nv2a nv2a) (type u32 handle))
  (let ((bits (+ 11 (bit-field (nreg pfifo-ramht) 16 2))) (h handle) (hash 0))
    (declare (type u32 h hash))
    (dotimes (k 3)
      (setq hash (logxor hash (logand h (- (ash 1 bits) 1))) h (ash h (- bits))))
    (logxor hash (ash (logand (nreg pfifo-push1) #x1F) (- bits 4)))))

(defun ramht-context (nv2a handle)
  "the context word of HANDLE's RAMHT entry (8 bytes: the handle, the context) at RAMHT_BASE << 12:
   instance bits 0-15, engine 16-17, channel 24-28, valid 31; an entry of another handle or not
   valid is refused by name and reads 0"
  (declare (type nv2a nv2a) (type u32 handle))
  (let* ((e (+ (ash (bit-field (nreg pfifo-ramht) 4 5) 12) (* (ramht-hash nv2a handle) 8)))
         (ctx (ramin-read nv2a (+ e 4))))
    (if (or (/= (ramin-read nv2a e) handle) (= (bit-at ctx 31) 0))
        (progn
          (setf (nv2a-refused nv2a) (wrap 64 (+ (nv2a-refused nv2a) 1)))
          (when (= (aref (nv2a-said-block nv2a) 30) 0)
            (setf (aref (nv2a-said-block nv2a) 30) 1)
            (nv2a-say-hex "nv2a: handle 0x" handle 8 " has no valid RAMHT entry (a chained search is not described): counted"))
          0)
        ctx)))

;; DMA_STATE's fields
(defmacro dma-state-count (s) `(bit-field ,s 18 11))
(defconstant +dma-error-call+ 1)
(defconstant +dma-error-return+ 3)
(defconstant +dma-error-reserved+ 4)
(defconstant +dma-error-protection+ 6)

(defun nv2a-stalled (nv2a)
  "1 when the puller must wait (the word stays in the push buffer)"
  (declare (type nv2a nv2a))
  (when (and (/= (nv2a-wait-flip nv2a) 0)
             (/= (bit-field (nreg pgraph-surface) 24 3) (bit-field (nreg pgraph-surface) 20 3)))
    (setf (nv2a-wait-flip nv2a) 0))
  (b2i (or (/= (nv2a-wait-flip nv2a) 0) (/= (nv2a-wait-nop nv2a) 0) (/= (nv2a-wait-switch nv2a) 0)
           (= (logand (nreg pgraph-fifo) 1) 0) (= (logand (nreg pfifo-pull0) 1) 0))))

(defun nv2a-bind-context (nv2a sub)
  "PGRAPH's current object: CTX_SWITCH1-5 from subchannel SUB's cache; its class"
  (declare (type nv2a nv2a) (type u8 sub))
  (setf (nreg pgraph-ctx-switch1) (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache1) sub))
        (nreg pgraph-ctx-switch2) (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache2) sub))
        (nreg pgraph-ctx-switch3) (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache3) sub))
        (nreg pgraph-ctx-switch4) (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache4) sub))
        (nreg pgraph-ctx-switch5) (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache5) sub)))
  (logand (nreg pgraph-ctx-switch1) #xFF))

(defun nv2a-class-method (nv2a class method value)
  (declare (type nv2a nv2a) (type u32 class method value))
  (if (= class #x97)
      (kelvin-method nv2a method value)
      (progn
        (setf (nv2a-refused nv2a) (wrap 64 (+ (nv2a-refused nv2a) 1)))
        (when (= (aref (nv2a-said-class nv2a) class) 0)
          (setf (aref (nv2a-said-class nv2a) class) 1)
          (nv2a-say-hex "nv2a: the methods of class 0x" class 2 " are not described: counted"))))
  nil)

(defun nv2a-pull (nv2a method sub value)
  "one data word for METHOD of subchannel SUB: 1 when taken, 0 when the puller waits"
  (declare (type nv2a nv2a) (type u32 method value) (type u8 sub))
  (cond
    ((= (nv2a-stalled nv2a) 1) 0)
    ((= method 0)
     (let* ((ctx (ramht-context nv2a value))
            (instance (ash (logand ctx #xFFFF) 4))
            (chid (bit-field ctx 24 5)))
       (setf (nreg pfifo-engine) (dpb (bit-field ctx 16 2) (byte 2 (* 4 sub)) (nreg pfifo-engine))
             (nreg pfifo-pull1) (dpb (bit-field ctx 16 2) (byte 2 0) (nreg pfifo-pull1)))
       (if (or (= (bit-at (nreg pgraph-ctx-control) 16) 0) (/= (bit-field (nreg pgraph-ctx-user) 24 5) chid))
           ;; PGRAPH works for another channel: the CPU must switch it ([XEMU] pgraph_context_switch)
           (progn
             (setf (nreg pgraph-trapped-addr) (dpb chid (byte 5 20) (nreg pgraph-trapped-addr))
                   (nreg pgraph-intr) (logior (nreg pgraph-intr) (ash 1 12))
                   (nv2a-wait-switch nv2a) 1)
             (nv2a-update-irq nv2a)
             0)
           (progn
             (setf (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache1) sub)) (ramin-read nv2a instance)
                   (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache2) sub)) (ramin-read nv2a (+ instance 4))
                   (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache3) sub)) (ramin-read nv2a (+ instance 8))
                   (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache4) sub)) (ramin-read nv2a (+ instance 12))
                   (aref (nv2a-regs nv2a) (+ (nv2a-register-slot* pgraph-ctx-cache5) sub)) instance)
             (nv2a-class-method nv2a (nv2a-bind-context nv2a sub) 0 instance)
             1))))
    ((>= method #x100)
     (let ((v (if (and (>= method #x180) (< method #x200))
                  (ash (logand (ramht-context nv2a value) #xFFFF) 4)
                  value)))
       (setf (nreg pfifo-pull1) (dpb (bit-field (nreg pfifo-engine) (* 4 sub) 2) (byte 2 0) (nreg pfifo-pull1)))
       (nv2a-class-method nv2a (nv2a-bind-context nv2a sub) method v)
       1))
    (t
     (setf (nv2a-refused nv2a) (wrap 64 (+ (nv2a-refused nv2a) 1)))
     (when (= (aref (nv2a-said-block nv2a) 31) 0)
       (setf (aref (nv2a-said-block nv2a) 31) 1)
       (nv2a-say-hex "nv2a: PFIFO method 0x" method 3 " (below 0x100, not SET_OBJECT) is not described: counted"))
     1)))

(defun nv2a-dma-error (nv2a e)
  (declare (type nv2a nv2a) (type u8 e))
  (setf (nreg pfifo-dma-state) (dpb e (byte 3 29) (nreg pfifo-dma-state))
        (nreg pfifo-dma-push) (logior (nreg pfifo-dma-push) #x1000))
  nil)

(defun nv2a-pusher-step (nv2a budget)
  "run the DMA pusher for at most BUDGET push buffer words: the words it took"
  (declare (type nv2a nv2a) (type u32 budget))
  (let ((used 0))
    (declare (type u32 used))
    (when (and (/= (logand (nreg pfifo-push0) 1) 0) (/= (logand (nreg pfifo-dma-push) 1) 0)
               (= (logand (nreg pfifo-dma-push) #x1000) 0))
      (let* ((instance (ash (logand (nreg pfifo-dma-instance) #xFFFF) 4))
             (base (nv2a-dma-address nv2a instance))
             (limit (nv2a-dma-limit nv2a instance))
             (go 1))
        (declare (type u8 go))
        (loop while (and (= go 1) (< used budget)
                         (/= (nreg pfifo-dma-get) (nreg pfifo-dma-put)))
              do (let* ((get (nreg pfifo-dma-get))
                        (state (nreg pfifo-dma-state))
                        (count (dma-state-count state)))
                   (declare (type u32 get state count))
                   (cond
                     ((>= get limit) (nv2a-dma-error nv2a +dma-error-protection+) (setq go 0))
                     ((> count 0)
                      (let ((word (nv2a-ram-read32 (logand (+ base get) #x07FFFFFF)))
                            (method (logand state #x1FFC)) (sub (bit-field state 13 3)))
                        (setf (nreg pfifo-data-shadow) word)
                        (if (= (nv2a-pull nv2a method sub word) 0)
                            (setq go 0)
                            (let ((m (if (= (logand state 1) 0) (logand (+ method 4) #x1FFC) method)))
                              (setf (nreg pfifo-dma-state) (logior (logand state (logxor #x1FFFFFFC #xFFFFFFFF))
                                                                   m (ash (- count 1) 18))
                                    (nreg pfifo-dma-dcount) (wrap 32 (+ (nreg pfifo-dma-dcount) 1))
                                    (nreg pfifo-dma-get) (wrap 32 (+ get 4)))
                              (setq used (+ used 1))
                              (setf (nv2a-words nv2a) (wrap 64 (+ (nv2a-words nv2a) 1)))))))
                     (t
                      (let ((w (nv2a-ram-read32 (logand (+ base get) #x07FFFFFF)))
                            (next (wrap 32 (+ get 4))))
                        (declare (type u32 w next))
                        (setf (nreg pfifo-rsvd-shadow) w)
                        (cond
                          ((= (logand w #xE0000003) #x20000000)
                           (setf (nreg pfifo-get-jmp-shadow) next (nreg pfifo-dma-get) (logand w #x1FFFFFFF)))
                          ((= (logand w 3) 1)
                           (setf (nreg pfifo-get-jmp-shadow) next (nreg pfifo-dma-get) (logand w #xFFFFFFFC)))
                          ((= (logand w 3) 2)
                           (if (/= (logand (nreg pfifo-dma-subroutine) 1) 0)
                               (progn (nv2a-dma-error nv2a +dma-error-call+) (setq go 0))
                               (setf (nreg pfifo-dma-subroutine) (logior next 1)
                                     (nreg pfifo-dma-get) (logand w #xFFFFFFFC))))
                          ((= w #x00020000)
                           (if (= (logand (nreg pfifo-dma-subroutine) 1) 0)
                               (progn (setf (nreg pfifo-dma-get) next)
                                      (nv2a-dma-error nv2a +dma-error-return+) (setq go 0))
                               (setf (nreg pfifo-dma-get) (logand (nreg pfifo-dma-subroutine) #xFFFFFFFC)
                                     (nreg pfifo-dma-subroutine) (logand (nreg pfifo-dma-subroutine) #xFFFFFFFE))))
                          ((or (= (logand w #xE0030003) 0) (= (logand w #xE0030003) #x40000000))
                           (setf (nreg pfifo-dma-state)
                                 (logior (logand w #x1FFC) (ash (bit-field w 13 3) 13) (ash (bit-field w 18 11) 18)
                                         (if (= (logand w #x40000000) 0) 0 1))
                                 (nreg pfifo-dma-dcount) 0
                                 (nreg pfifo-dma-get) next))
                          (t (setf (nreg pfifo-dma-get) next)
                             (nv2a-dma-error nv2a +dma-error-reserved+) (setq go 0)))
                        (when (= go 1)
                          (setq used (+ used 1))
                          (setf (nv2a-words nv2a) (wrap 64 (+ (nv2a-words nv2a) 1)))))))))))
    used))

;;; ---- push buffers at compile time (the tests') ---------------------------------------------------------

;; (nv2a-assemble origin items) -> a list of words; ORIGIN is the DMA offset of the first word. Items:
;;   (NAME arg...)                 increasing method writes on subchannel 0, from element 0 of NAME
;;   ((NAME i) arg...)             the same from element I
;;   (:sub s NAME-or-(NAME i) arg...)   on subchannel S
;;   (:ni NAME-or-(NAME i) arg...) non-increasing: every arg to the same method
;;   (:method address arg...)      by address (a method of no name)
;;   (:jump target) (:call target) (:return) (:word w)
;;   label                         a symbol: the offset of the next word
;; Arguments are integers or single-floats (their bits).
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun nv2a-item-address (spec)
    (if (integerp spec)
        spec
        (let ((m (kel-find-method (if (consp spec) (first spec) spec))))
          (+ (kmi-base m) (if (consp spec) (* (second spec) (kmi-stride m)) 0)))))

  (defun nv2a-item-arg (a) (if (floatp a) (f32-bits a) (ldb (byte 32 0) a)))

  (defun nv2a-item-parts (item)
    "(sub address args non-increasing) of a method item"
    (case (car item)
      (:sub (list (second item) (nv2a-item-address (third item)) (cdddr item) nil))
      (:ni (list 0 (nv2a-item-address (second item)) (cddr item) t))
      (:method (list 0 (second item) (cddr item) nil))
      (t (list 0 (nv2a-item-address (first item)) (cdr item) nil))))

  (defun nv2a-item-size (item)
    (cond ((symbolp item) 0)
          ((member (car item) '(:jump :call :return :word)) 1)
          (t (+ 1 (length (third (nv2a-item-parts item)))))))

  (defun nv2a-assemble-labels (origin items)
    (let ((labels nil) (pc origin))
      (dolist (item items (nreverse labels))
        (if (symbolp item) (push (cons item pc) labels) (incf pc (* 4 (nv2a-item-size item)))))))

  (defun nv2a-assemble (origin items)
    (let ((labels (nv2a-assemble-labels origin items)) (out nil))
      (flet ((target (x) (if (symbolp x) (or (cdr (assoc x labels)) (error "no label ~A" x)) x)))
        (dolist (item items (nreverse out))
          (unless (symbolp item)
            (case (car item)
              (:jump (push (logior (target (second item)) 1) out))
              (:call (push (logior (target (second item)) 2) out))
              (:return (push #x00020000 out))
              (:word (push (second item) out))
              (t (destructuring-bind (sub address args ni) (nv2a-item-parts item)
                   (push (logior (if ni #x40000000 0) (ash (length args) 18) (ash sub 13) address) out)
                   (dolist (a args) (push (nv2a-item-arg a) out)))))))))))

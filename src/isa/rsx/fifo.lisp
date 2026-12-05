;;;; fifo.lisp - the command processor: GET chases PUT through the command buffer.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PPU writes commands into the command buffer (IO memory) and moves
;;;; PUT; the RSX reads from GET up to PUT and moves GET. Both are IO offsets
;;;; in the control registers (state.lisp). A command is a header word and
;;;; its arguments:
;;;;
;;;;   method      0 n:11 0 0 sub:3 method:11 0 0   N arguments to METHOD, METHOD+4, ...
;;;;   method, non-increment     bit 30 set          N arguments to METHOD
;;;;   (headers with N = 0 are no-ops)
;;;;   jump        001 offset:27 00                  GET = offset (the old form, 29-bit)
;;;;   jump        offset:30 01                      GET = offset (the new form)
;;;;   call        offset:30 10                      return = GET + 4, GET = offset
;;;;   return      0x00020000                        GET = return
;;;;
;;;; The method field is the byte address in the 64 KiB method space; its
;;;; top three bits are the subchannel, and the RSX's classes sit one per
;;;; subchannel (NV4097 at 0, NV0039 at #x2000, ...), so the address alone
;;;; names the method. One level of call is supported, as on the RSX.
;;;;
;;;; RSX-RUN processes whole commands. A command whose arguments are not
;;;; all before PUT yet waits. A semaphore acquire that does not hold stops
;;;; the run (+RSX-BLOCKED+) with GET at its command, which runs again next
;;;; time. A jump to itself (the idle loop libgcm leaves at the end of the
;;;; buffer) stops the run (+RSX-SPIN+).

(in-package :isa.rsx)

(defun rsx-fail (rsx)
  (declare (type rsx rsx))
  (setf (rsx-status rsx) +rsx-error+)
  nil)

(defun rsx-command (rsx get put)
  "run the command at GET (an IO offset, PUT the end of the commands) -> the next GET"
  (declare (type rsx rsx) (type u32 get put))
  (let ((cmd (mem-read 32 (rsx-io rsx get))))
    (cond
      ((or (= (logand cmd #xE0000003) #x20000000) (= (logand cmd #xE0000003) 1))
       (let ((target (if (= (logand cmd 3) 1) (logand cmd #xFFFFFFFC) (logand cmd #x1FFFFFFC))))
         (when (= target get)
           (setf (rsx-status rsx) +rsx-spin+))
         target))
      ((= (logand cmd 3) 2)
       (if (= (rsx-call-return rsx) 3)
           (progn (setf (rsx-call-return rsx) (wrap 32 (+ get 4)))
                  (logand cmd #x1FFFFFFC))
           (progn (rsx-fail rsx) get)))
      ((= (logand cmd #xFFFF0003) #x00020000)
       (if (= (rsx-call-return rsx) 3)
           (progn (rsx-fail rsx) get)
           (let ((target (rsx-call-return rsx)))
             (setf (rsx-call-return rsx) 3)
             target)))
      ((/= (logand cmd #xA0030003) 0)
       (rsx-fail rsx)
       get)
      (t
       (let ((count (ldb (byte 11 18) cmd))
             (method (logand cmd #xFFFC))
             (step (if (logbitp 30 cmd) 0 4)))
         (cond
           ((and (>= put get) (> (+ get 4 (* 4 count)) put))
            (setf (rsx-status rsx) +rsx-idle+)       ; the arguments are not all there yet
            get)
           (t
            (dotimes (i count)
              (rsx-method rsx (ldb (byte 16 0) (+ method (* step i))) (mem-read 32 (rsx-io rsx (+ get 4 (* 4 i)))))
              (unless (= (rsx-status rsx) +rsx-running+)
                (return-from rsx-command get)))
            (wrap 32 (+ get 4 (* 4 count))))))))))

(defun rsx-run (rsx limit)
  "process commands until GET reaches PUT, the FIFO stalls, or LIMIT commands ran -> the count;
   RSX-STATUS tells why it stopped"
  (declare (type rsx rsx) (type u32 limit))
  (let ((n 0) (control (rsx-control rsx)))
    (setf (rsx-status rsx) +rsx-running+
          (rsx-runs rsx) (wrap 32 (+ (rsx-runs rsx) 1)))
    (loop
      (let ((get (mem-read 32 (+ control 4)))
            (put (logand (mem-read 32 control) #xFFFFFFFC)))
        (when (= get put)
          (setf (rsx-status rsx) +rsx-idle+)
          (return))
        (when (>= n limit)
          (setf (rsx-status rsx) +rsx-limit+)
          (return))
        (let ((next (rsx-command rsx get put)))
          (unless (= (rsx-status rsx) +rsx-running+)
            (return))
          (mem-write 32 (+ control 4) next)
          (setq n (+ n 1))
          (setf (rsx-commands rsx) (wrap 32 (+ (rsx-commands rsx) 1))))))
    n))

;;; ---- an assembler for command buffers (compile time: tests, the HLE's fixed sequences) -------------

;; (rsx-assemble origin items) -> a list of words. ORIGIN is the IO offset
;; of the first word. Items:
;;   (NAME arg...)          an incrementing method write, from element 0 of NAME
;;   ((NAME i) arg...)      the same from element I
;;   (:ni NAME-or-(NAME i) arg...)  non-incrementing: every arg to the same method
;;   (:jump target) (:call target) (:return) (:nop)
;;   label                  a symbol: the offset of the next word; targets may name labels
;; Arguments are integers or single-floats (their bits).
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rsx-item-address (spec)
    (if (consp spec)
        (let ((m (rsx-find-method (first spec)))) (+ (rmi-base m) (* (second spec) (rmi-stride m))))
        (rmi-base (rsx-find-method spec))))

  (defun rsx-item-arg (a)
    (if (floatp a) (f32-bits a) (ldb (byte 32 0) a)))

  (defun rsx-item-size (item)
    (cond ((symbolp item) 0)
          ((keywordp (car item)) (if (eq (car item) :ni) (+ 1 (length (cddr item))) 1))
          (t (length item))))

  (defun rsx-header (address count non-increment)
    (logior (if non-increment #x40000000 0) (ash count 18) address))

  (defun rsx-assemble-labels (origin items)
    "the labels of ITEMS assembled at ORIGIN: ((label . offset) ...)"
    (let ((labels nil) (pc origin))
      (dolist (item items (nreverse labels))
        (if (symbolp item)
            (push (cons item pc) labels)
            (incf pc (* 4 (rsx-item-size item)))))))

  (defun rsx-assemble (origin items)
    (let ((labels (rsx-assemble-labels origin items)) (out nil))
      (flet ((target (x) (if (symbolp x)
                             (or (cdr (assoc x labels)) (error "no label ~A" x))
                             x)))
        (dolist (item items (nreverse out))
          (unless (symbolp item)
            (case (car item)
              (:jump (push (logior (target (second item)) 1) out))
              (:call (push (logior (target (second item)) 2) out))
              (:return (push #x00020000 out))
              (:nop (push 0 out))
              (:ni (push (rsx-header (rsx-item-address (second item)) (length (cddr item)) t) out)
               (dolist (a (cddr item)) (push (rsx-item-arg a) out)))
              (t (push (rsx-header (rsx-item-address (first item)) (length (cdr item)) nil) out)
               (dolist (a (cdr item)) (push (rsx-item-arg a) out))))))))))

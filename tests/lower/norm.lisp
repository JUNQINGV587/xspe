;; the normalized vocabulary lowered: nisa.lisp's program run as C, its
;; output the same as tests/core/norm.lisp's run (core_norm)

(in-package :core)

(defparameter *nrm-code*
  (make-array (length *nrm-prog*) :element-type '(unsigned-byte 16) :initial-contents *nrm-prog*))
(macrolet ((decl () `(declaim (type (simple-array (unsigned-byte 16) (,(length *nrm-prog*))) *nrm-code*))))
  (decl))
(defvar *nrm* (make-nrm))
(declaim (type nrm *nrm*))

(defun nrm-print (cpu)
  (declare (type nrm cpu))
  (host-write-string "gpr")
  (dotimes (i 8) (host-write-string " ") (host-write-hex (aref (nrm-gpr cpu) i) 8))
  (host-newline)
  (host-write-string "wide")
  (dotimes (i 4) (host-write-string " ") (host-write-hex (aref (nrm-wide cpu) i) 16))
  (host-newline)
  (host-write-string "vi")
  (dotimes (i 4) (host-write-string " ") (host-write-hex (aref (nrm-vi cpu) i) 4))
  (host-write-string " acc ")
  (host-write-hex (nrm-acc cpu) 8)
  (host-newline)
  (host-write-string "flags ")
  (host-write-hex (nrm-flags cpu) 8)
  (host-newline))

(define-entry main "main" ()
  (let ((cpu *nrm*))
    (dotimes (i (length *nrm-code*))
      (nrm-execute cpu (aref *nrm-code* i)))
    (nrm-print cpu)))

#-ctil (main)

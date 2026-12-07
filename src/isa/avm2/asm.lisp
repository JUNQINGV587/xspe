;;;; asm.lisp - compile-time AVM2 assembler, ABC v46.16 builder, and SWF builder for tests.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun avm2-u16le (v) (list (ldb (byte 8 0) v) (ldb (byte 8 8) v)))
  (defun avm2-u32le (v) (loop for s from 0 to 24 by 8 collect (ldb (byte 8 s) v)))
  (defun avm2-s24le (v)
    (let ((u (ldb (byte 24 0) v)))
      (list (ldb (byte 8 0) u) (ldb (byte 8 8) u) (ldb (byte 8 16) u))))
  (defun avm2-u30-bytes (v)
    (let ((x (ldb (byte 32 0) v)) (out nil))
      (loop
        (let ((b (logand x #x7F)))
          (setq x (ash x -7))
          (if (= x 0)
              (progn (push b out) (return (nreverse out)))
              (push (logior b #x80) out))))))
  (defun avm2-str-bytes (s)
    (append (avm2-u30-bytes (length s)) (loop for ch across s collect (char-code ch))))

  (defun avm2-assemble (forms)
    "assemble FORMS (labels or (mnemonic operand...)) into a list of bytes"
    (let ((entries nil) (labels nil) (pc 0))
      (dolist (f forms)
        (if (symbolp f)
            (push (cons f pc) labels)
            (let* ((r (avm2-op (first f)))
                   (op (avm2-op-opcode r))
                   (shape (avm2-op-ops r))
                   (ops (cdr f))
                   (entry
                     (ecase shape
                       (:none (list op))
                       (:u8 (list op (ldb (byte 8 0) (first ops))))
                       (:s8 (list op (ldb (byte 8 0) (first ops))))
                       (:u30 (cons op (avm2-u30-bytes (first ops))))
                       (:u30x2 (append (list op) (avm2-u30-bytes (first ops)) (avm2-u30-bytes (second ops))))
                       (:s24 (list :s24 op (first ops) pc))
                       (:switch
                        (destructuring-bind (def-lbl targets) ops
                          (list :switch op def-lbl targets pc
                                (+ 1 3 (length (avm2-u30-bytes (max 0 (1- (length targets)))))
                                   (* 3 (length targets))))))
                       (:debug
                        (append (list op (ldb (byte 8 0) (first ops)))
                                (avm2-u30-bytes (second ops))
                                (list (ldb (byte 8 0) (third ops)))
                                (avm2-u30-bytes (fourth ops)))))))
              (let ((len (cond ((and (consp entry) (eq (car entry) :s24)) 4)
                               ((and (consp entry) (eq (car entry) :switch)) (sixth entry))
                               (t (length entry)))))
                (push entry entries)
                (incf pc len)))))
      (let ((out nil))
        (dolist (e (nreverse entries))
          (cond ((and (consp e) (eq (car e) :s24))
                 (destructuring-bind (tag op lbl at) e
                   (declare (ignore tag))
                   (let* ((target (if (symbolp lbl)
                                      (or (cdr (assoc lbl labels)) (error "avm2-assemble: missing label ~S" lbl))
                                      (+ at 4 lbl)))
                          (off (- target (+ at 4))))
                     (setq out (nconc out (list op) (avm2-s24le off))))))
                ((and (consp e) (eq (car e) :switch))
                 (destructuring-bind (tag op def-lbl targets at total) e
                   (declare (ignore tag total))
                   (flet ((lbl-off (l)
                            (let ((tpc (if (symbolp l)
                                           (or (cdr (assoc l labels)) (error "avm2-assemble: missing label ~S" l))
                                           (+ at l))))
                              (- tpc at))))
                     (setq out (nconc out (list op)
                                      (avm2-s24le (lbl-off def-lbl))
                                      (avm2-u30-bytes (max 0 (1- (length targets))))
                                      (loop for l in targets append (avm2-s24le (lbl-off l))))))))
                (t (setq out (nconc out (copy-list e))))))
        out)))

  (defun avm2-abc-bytes (&key ints uints doubles strings namespaces multinames methods)
    "build a minimal valid ABC v46.16 binary; METHODS is a list of (:nparams N :locals L :maxstack S :code FORMS)"
    (let ((out (append (avm2-u16le 16) (avm2-u16le 46))))
      ;; ints
      (setq out (nconc out (avm2-u30-bytes (if ints (1+ (length ints)) 0))
                       (loop for x in ints append (avm2-u30-bytes (ldb (byte 32 0) x)))))
      ;; uints
      (setq out (nconc out (avm2-u30-bytes (if uints (1+ (length uints)) 0))
                       (loop for x in uints append (avm2-u30-bytes (ldb (byte 32 0) x)))))
      ;; doubles
      (setq out (nconc out (avm2-u30-bytes (if doubles (1+ (length doubles)) 0))
                       (loop for d in doubles
                             for bits = (f64-bits d)
                             append (loop for s from 0 to 56 by 8 collect (ldb (byte 8 s) bits)))))
      ;; strings (entry 0 implicit empty)
      (setq out (nconc out (avm2-u30-bytes (if strings (1+ (length strings)) 0))
                       (loop for s in strings append (avm2-str-bytes s))))
      ;; namespaces: list of (kind name-idx)
      (setq out (nconc out (avm2-u30-bytes (if namespaces (1+ (length namespaces)) 0))
                       (loop for (k n) in namespaces append (cons k (avm2-u30-bytes n)))))
      ;; ns_sets (none)
      (setq out (nconc out (avm2-u30-bytes 0)))
      ;; multinames: list of (kind d1 d2) for QName/Multiname
      (setq out (nconc out (avm2-u30-bytes (if multinames (1+ (length multinames)) 0))
                       (loop for (k d1 d2) in multinames
                             append (cons k (append (avm2-u30-bytes d1) (avm2-u30-bytes d2))))))
      ;; methods
      (let ((nm (length methods)))
        (setq out (nconc out (avm2-u30-bytes nm)))
        (dolist (m methods)
          (let ((np (getf m :nparams 0)))
            (setq out (nconc out (avm2-u30-bytes np) (avm2-u30-bytes 0)
                             (loop repeat np append (avm2-u30-bytes 0))
                             (avm2-u30-bytes 0) (list 0)))))
        ;; metadata (0), classes (0)
        (setq out (nconc out (avm2-u30-bytes 0) (avm2-u30-bytes 0)))
        ;; scripts (1 script running method 0)
        (setq out (nconc out (avm2-u30-bytes 1) (avm2-u30-bytes 0) (avm2-u30-bytes 0)))
        ;; method_body_info
        (setq out (nconc out (avm2-u30-bytes nm)))
        (loop for m in methods for i from 0
              for code = (avm2-assemble (getf m :code))
              do (setq out (nconc out
                                  (avm2-u30-bytes i)
                                  (avm2-u30-bytes (getf m :maxstack 8))
                                  (avm2-u30-bytes (getf m :locals 4))
                                  (avm2-u30-bytes 0)
                                  (avm2-u30-bytes 4)
                                  (avm2-u30-bytes (length code))
                                  code
                                  (avm2-u30-bytes 0)
                                  (avm2-u30-bytes 0)))))
      out))

  (defun avm2-swf-bytes (abc-bytes &key (ver 9) (fps 25))
    "wrap ABC-BYTES in a minimal uncompressed FWS SWF with FileAttributes (AS3) and DoABCDefine"
    (let* ((fa-tag (append (avm2-u16le (logior (ash 69 6) 4)) (avm2-u32le #x00000008)))
           (abc-pay (append (avm2-u32le 1) (list 0) abc-bytes))
           (abc-tag (let ((n (length abc-pay)))
                      (if (< n #x3F)
                          (append (avm2-u16le (logior (ash 82 6) n)) abc-pay)
                          (append (avm2-u16le (logior (ash 82 6) #x3F)) (avm2-u32le n) abc-pay))))
           (rect (list #x00))
           (hdr2 (append rect (list 0 (ldb (byte 8 0) fps)) (avm2-u16le 1)))
           (show-frame (avm2-u16le (logior (ash 1 6) 0)))
           (end-tag (avm2-u16le 0))
           (payload (append hdr2 fa-tag abc-tag show-frame end-tag))
           (flen (+ 8 (length payload))))
      (append (list 70 87 83 (ldb (byte 8 0) ver))
              (avm2-u32le flen)
              payload))))

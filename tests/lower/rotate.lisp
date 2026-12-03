;; lowering: rotl and rotr (core/bits.lisp) by counts known only at run time, at every width the rotates take,
;; lowered as one rotate (lower.c's lw_rot) and against two references: the same rotate written with + so that it
;; is not matched, and ctil's evaluator while this program is lowered (rotate-tables). Two forms that look like a
;; rotate but are not one (a count that may pass the width, a value wider than it) must keep their exact value.
(in-package :core)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *rot-width-list* '(8 16 32 64 128))
  (defparameter *rot-count-list* '(-1000 -129 -65 -64 -33 -1 0 1 3 7 8 9 15 16 17 31 32 33 63 64 65 100 127 128 129 255
                                   256 1000))
  (defun rot-mix (x)
    (let ((z (ldb (byte 64 0) (* (logxor x (ash x -31)) #x94D049BB133111EB))))
      (logxor z (ash z -29))))
  (defparameter *rot-value-list*
    (append (list 0 (1- (ash 1 128)) (logior (ash 1 127) 1) #x0123456789ABCDEFFEDCBA9876543210
                  #x80000000000000000000000000000000 #x00000000000000000000000000000001)
            (loop for k below 6 collect (logior (ash (rot-mix (* 2 k)) 64) (rot-mix (1+ (* 2 k)))))))
  (defparameter *rot-near-list* '(0 1 8 63 64 65 72 127 128 129 200 255))
  (defun rot-want (fn w x k)
    "the evaluator's rotl or rotr of X's low W bits by K"
    (let ((v (ldb (byte w 0) x)))
      (ecase fn
        (:l (ecase w (8 (rotl 8 v k)) (16 (rotl 16 v k)) (32 (rotl 32 v k)) (64 (rotl 64 v k)) (128 (rotl 128 v k))))
        (:r (ecase w (8 (rotr 8 v k)) (16 (rotr 16 v k)) (32 (rotr 32 v k)) (64 (rotr 64 v k)) (128 (rotr 128 v k))))))))

(defmacro rotate-tables ()
  "every width, value and count's rotl then rotr, the evaluator's, as one table in that order"
  (let ((want nil))
    (dolist (w *rot-width-list*)
      (dolist (x *rot-value-list*)
        (dolist (k *rot-count-list*)
          (push (rot-want :l w x k) want)
          (push (rot-want :r w x k) want))))
    `(progn
       (declaim (type (simple-array (unsigned-byte 128) (,(length want))) *rot-want*)
                (type (simple-array (unsigned-byte 128) (,(length *rot-value-list*))) *rot-values*)
                (type (simple-array (signed-byte 16) (,(length *rot-count-list*))) *rot-counts*))
       (defparameter *rot-want* (make-array ,(length want) :element-type '(unsigned-byte 128)
                                                          :initial-contents ',(reverse want)))
       (defparameter *rot-values* (make-array ,(length *rot-value-list*) :element-type '(unsigned-byte 128)
                                                                    :initial-contents ',*rot-value-list*))
       (defparameter *rot-counts* (make-array ,(length *rot-count-list*) :element-type '(signed-byte 16)
                                                                    :initial-contents ',*rot-count-list*))
       ;; the two forms that are not rotates, by the counts in +rot-near-counts+
       (defparameter *rot-near-want*
         (make-array ,(* 2 (length *rot-near-list*)) :element-type '(unsigned-byte 128)
                     :initial-contents
                     ',(loop for s in *rot-near-list*
                             for v = #x0123456789ABCDEFFEDCBA9876543210
                             collect (ldb (byte 128 0) (logior (ash v s) (ash v (- s 128))))
                             collect (ldb (byte 64 0) (logior (ash v (mod s 64)) (ash v (- (mod s 64) 64)))))))
       (declaim (type (simple-array (unsigned-byte 128) (,(* 2 (length *rot-near-list*)))) *rot-near-want*))
       (defparameter *rot-near* (make-array ,(length *rot-near-list*) :element-type '(unsigned-byte 8)
                                                                     :initial-contents ',*rot-near-list*))
       (declaim (type (simple-array (unsigned-byte 8) (,(length *rot-near-list*))) *rot-near*)))))
(rotate-tables)

(defmacro define-rotates ()
  "for each width W: ROTL-W and ROTR-W (matched) and ROTL-REF-W (rotl's expansion with + for logior: not matched)"
  `(progn
     ,@(loop for w in *rot-width-list*
             collect `(defun ,(intern (format nil "ROTL-~D" w)) (x k)
                        (declare (type (unsigned-byte 128) x) (type (signed-byte 16) k))
                        (rotl ,w x k))
             collect `(defun ,(intern (format nil "ROTR-~D" w)) (x k)
                        (declare (type (unsigned-byte 128) x) (type (signed-byte 16) k))
                        (rotr ,w x k))
             collect `(defun ,(intern (format nil "ROTL-REF-~D" w)) (x k)
                        (declare (type (unsigned-byte 128) x) (type (signed-byte 16) k))
                        (let ((v (ldb (byte ,w 0) x)) (s (mod k ,w)))
                          (ldb (byte ,w 0) (+ (ash v s) (ash v (- s ,w)))))))))
(define-rotates)

(defun rotl-w (w x k)
  (declare (type (unsigned-byte 8) w) (type (unsigned-byte 128) x) (type (signed-byte 16) k))
  (case w (8 (rotl-8 x k)) (16 (rotl-16 x k)) (32 (rotl-32 x k)) (64 (rotl-64 x k)) (t (rotl-128 x k))))
(defun rotr-w (w x k)
  (declare (type (unsigned-byte 8) w) (type (unsigned-byte 128) x) (type (signed-byte 16) k))
  (case w (8 (rotr-8 x k)) (16 (rotr-16 x k)) (32 (rotr-32 x k)) (64 (rotr-64 x k)) (t (rotr-128 x k))))
(defun rotl-ref-w (w x k)
  (declare (type (unsigned-byte 8) w) (type (unsigned-byte 128) x) (type (signed-byte 16) k))
  (case w (8 (rotl-ref-8 x k)) (16 (rotl-ref-16 x k)) (32 (rotl-ref-32 x k)) (64 (rotl-ref-64 x k))
          (t (rotl-ref-128 x k))))

;; not rotates: the count may pass the width (8 bits for a 128-bit value), or the value is wider than the width
(defun wide-count (x s)
  (declare (type (unsigned-byte 128) x) (type (unsigned-byte 8) s))
  (let ((v x))
    (ldb (byte 128 0) (logior (ash v s) (ash v (- s 128))))))
(defun wide-value (x s)
  (declare (type (unsigned-byte 128) x) (type (unsigned-byte 6) s))
  (ldb (byte 64 0) (logior (ash x s) (ash x (- s 64)))))

(defun put-128 (x)
  (declare (type (unsigned-byte 128) x))
  (host-write-hex (ldb (byte 64 64) x) 16) (host-write-hex (ldb (byte 64 0) x) 16))

(define-entry main "main" ()
  (let ((i 0) (ok 0) (bad 0) (nv (length *rot-values*)) (nk (length *rot-counts*)))
    (declare (type (unsigned-byte 32) i ok bad nv nk))
    (dotimes (j 5)
      (let ((w (case j (0 8) (1 16) (2 32) (3 64) (t 128))))
        (declare (type (unsigned-byte 8) w))
        (dotimes (a nv)
          (dotimes (b nk)
            (let* ((x (aref *rot-values* a)) (k (aref *rot-counts* b))
                   (l (rotl-w w x k)) (r (rotr-w w x k)))
              (if (and (= l (aref *rot-want* i)) (= r (aref *rot-want* (+ i 1))) (= l (rotl-ref-w w x k)))
                  (setq ok (+ ok 1))
                  (progn (setq bad (+ bad 1))
                         (host-write-string "DIFFER width ") (host-write-udec w) (host-write-string " count ")
                         (host-write-dec k) (host-write-string " of ") (put-128 x) (host-write-string ": rotl ")
                         (put-128 l) (host-write-string " rotr ") (put-128 r) (host-write-string ", want ")
                         (put-128 (aref *rot-want* i)) (host-write-string " ") (put-128 (aref *rot-want* (+ i 1)))
                         (host-newline)))
              (setq i (+ i 2)))))))
    (host-write-string "rotates same ") (host-write-udec ok) (host-write-string ", different ")
    (host-write-udec bad) (host-newline))
  (let ((ok 0) (x #x0123456789ABCDEFFEDCBA9876543210))
    (declare (type (unsigned-byte 32) ok))
    (dotimes (j (length *rot-near*))
      (let ((s (aref *rot-near* j)))
        (if (and (= (wide-count x s) (aref *rot-near-want* (* 2 j)))
                 (= (wide-value x (mod s 64)) (aref *rot-near-want* (+ 1 (* 2 j)))))
            (setq ok (+ ok 1))
            (progn (host-write-string "DIFFER near rotate by ") (host-write-udec s) (host-write-string ": ")
                   (put-128 (wide-count x s)) (host-write-string " ") (put-128 (wide-value x (mod s 64)))
                   (host-newline)))))
    (host-write-string "not rotates, same as the evaluator ") (host-write-udec ok) (host-write-string " of ")
    (host-write-udec (length *rot-near*)) (host-newline)
    (host-write-string "a count of 200 on 128 bits: ") (put-128 (wide-count x 200)) (host-newline)
    (host-write-string "a 128-bit value rotated as 64 bits by 8: ") (put-128 (wide-value x 8)) (host-newline))
  nil)

;;;; exec.lisp - instantiate every binary production from the WebAssembly grammar [WASM3] [WASMTH].
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.wasm)

(defmacro define-wasm ()
  `(progn
     ,@(loop for (name byte sub fields key) in (reverse *productions*)
             for mnemonic = (intern (string-upcase name))
             collect `(definsn wasm ,mnemonic ,(format nil "~40,'0B" (wasm-key byte sub))
                        ,(wasm-body key)))))

(define-wasm)
(defun wasm-illegal (cpu word)
  (declare (type wasm cpu) (type (unsigned-byte 40) word) (ignore word))
  (with-isa (wasm) (raise :illegal)))

(define-decoder wasm-decode wasm)
(define-executor wasm-execute wasm :illegal wasm-illegal)

;; Reference execution of a validated expression. Resolve byte boundaries
;; and block exits once. Only the normalised executor goes into a kit.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun wasm-link (bytes)
    (let ((code (make-array (length bytes))) (open nil) (pc 0))
      (loop while (< pc (length bytes)) do
        (multiple-value-bind (name args next word) (wasm-read bytes pc)
          (let* ((row (gethash word *by-code*)) (op (car (fifth row)))
                 (entry (list op args next word nil nil)))
            (setf (aref code pc) entry)
            (case op
              ((:block :loop :if :try_table) (push entry open))
              (:else (unless (eq (caar open) :if) (error "unexpected ~A" name))
                     (setf (fifth (car open)) next))
              (:end (when open (setf (sixth (pop open)) next))))
            (setq pc next))))
      (when open (error "unterminated WebAssembly block"))
      code))

  (defun wasm-bind (cpu row args)
    (let* ((fields (fourth row)) (key (fifth row)) (a (first args)) (b (second args)))
      (loop for k in fields for v in args do
        (when (and (member k '(:memidx :tableidx :dataidx :elemidx)) (/= v 0))
          (setf (wasm-exc cpu) 16))
        (when (eq k :laneidx)
          (let ((n (if (eq (second key) :v128) (floor 128 (parse-integer (symbol-name (third key))))
                       (parse-integer (symbol-name (fourth key))))))
            (when (>= v n) (error "invalid lane ~D" v))
            (setf (wasm-lane cpu) v))))
      (setf (wasm-imm cpu)
            (case (car fields)
              (:memarg (second a))
              (:lanes (loop for x in a for i from 0 sum (ash x (* 8 i))))
              (:i64 (wrap 64 a))
              ((:i32 :heaptype) (wrap 32 a))
              (t (if (and (integerp a) (>= a 0)) a 0)))
            (wasm-index cpu)
            (case (car fields)
              (:memarg (third a))
              (:castop (wrap 32 (fourth args)))
              (t (if (integerp b) b 0))))))

  (defun wasm-run (cpu bytes &optional (budget 10000))
    (let ((code (wasm-link bytes)) (frames nil))
      (loop while (and (< (wasm-pc cpu) (length bytes)) (= (wasm-exc cpu) 0)) do
        (when (< (decf budget) 0) (error "WebAssembly step limit"))
        (let ((entry (aref code (wasm-pc cpu))) (branch nil))
          (destructuring-bind (op args next word alternate exit) entry
            (setf (wasm-npc cpu) next (wasm-taken cpu) 0)
            (wasm-bind cpu (gethash word *by-code*) args)
            (case op
              ((:block :loop :if :try_table)
               (when (or (and (integerp (car args)) (>= (car args) 0)) (second args))
                 (setf (wasm-exc cpu) 16))
               (push (list entry (- (wasm-sp cpu) (if (eq op :if) 1 0))) frames)
               (setf (wasm-target cpu) (or alternate (1- exit))))
              (:end (pop frames))
              ((:else :br :br_if :br_table :br_on_null :br_on_non_null :br_on_cast :br_on_cast_fail)
               (let* ((depth (case op
                               (:else 0)
                               ((:br_on_cast :br_on_cast_fail) (second args))
                               (:br_table (let ((i (if (plusp (wasm-sp cpu))
                                                       (aref (wasm-stack cpu) (1- (wasm-sp cpu))) 0)))
                                            (or (nth i (first args)) (second args))))
                               (t (first args))))
                      (tail (nthcdr depth frames)) (block (caar tail))
                      (again (eq (car block) :loop)))
                 (when (> depth (length frames)) (error "unknown label"))
                 (setf branch tail (wasm-target cpu)
                       (cond (again (third block)) (block (sixth block)) (t (length bytes)))))))
            (when (= (wasm-exc cpu) 0) (wasm-execute cpu word))
            (when (= (wasm-exc cpu) 0)
              (when (and branch (= (wasm-taken cpu) 1))
                (let* ((block (caar branch)) (base (second (car branch)))
                       (again (eq (car block) :loop))
                       (result (and (not again) (not (eql (first (second block)) -64)))))
                  (when result
                    (setf (aref (wasm-stack cpu) base) (aref (wasm-stack cpu) (1- (wasm-sp cpu)))))
                  (setf (wasm-sp cpu) (+ base (if result 1 0)) frames (if again branch (cdr branch)))))
              (setf (wasm-pc cpu) (wasm-npc cpu))))))
      cpu)))

;;; ---- the fetch: one instruction from guest memory, its immediates bound, for a runner in a kit ---------------
;;;
;;; WASM-FETCH reads the instruction at a guest address as WASM-READ does and binds its immediates as WASM-BIND
;;; does: the static form of the two, from the same productions (*PRODUCTIONS*), for a runner whose code is a
;;; module in guest memory (src/sys/wasm/run.lisp). Block labels are the runner's: a block type that is a type
;;; index, a catch list, a reserved opcode, a LEB too long, a lane past its vector or a non-zero reserved byte
;;; are left to it or set *WASM-BAD*.

(declaim (type u32 *wasm-at*) (type u8 *wasm-bad*))
(defparameter *wasm-at* 0 "the fetch's next byte, a guest address")
(defparameter *wasm-bad* 0 "1 once the fetch read a reserved opcode, a LEB too long or a field out of range")

(defun wasm-fetch-u8 ()
  "the byte at the fetch's position, the position after it"
  (let ((b (mem-read 8 *wasm-at*)))
    (setq *wasm-at* (wrap 32 (+ *wasm-at* 1)))
    b))

(defun wasm-fetch-leb (bits signed)
  "an LEB128 of at most BITS bits at the fetch's position (SIGNED 1: sign-extended to 64) -> its 64 bits; longer
   than BITS allows: *WASM-BAD* 1"
  (declare (type u32 bits signed))
  (let ((v 0) (shift 0) (n 0) (most (floor (+ bits 6) 7)))
    (declare (type u64 v) (type u32 shift n most))
    (loop
      (let ((b (wasm-fetch-u8)))
        (declare (type u32 b))
        (setq v (logior v (wrap 64 (ash (logand b 127) shift))) n (+ n 1) shift (+ shift 7))
        (when (< b 128)
          (when (and (= signed 1) (< shift 64) (logbitp 6 b))
            (setq v (logior v (wrap 64 (lognot (- (ash 1 shift) 1))))))
          (return v))
        (when (>= n most) (setq *wasm-bad* 1) (return 0))))))

(defun wasm-fetch-fixed (bytes)
  "BYTES bytes at the fetch's position, little-endian"
  (declare (type u32 bytes))
  (let ((v 0))
    (declare (type u64 v))
    (dotimes (k bytes) (setq v (logior v (wrap 64 (ash (wasm-fetch-u8) (* 8 k))))))
    v))

(defun wasm-fetch-blocktype ()
  "a block type or value type ([WASM3] 5.4.1): a type index -> it; a value type or none -> 0"
  (let ((b (mem-read 8 *wasm-at*)))
    (if (or (= b #x63) (= b #x64))
        (progn (wasm-fetch-u8) (wasm-fetch-leb 33 1) 0)
        (let ((v (wasm-fetch-leb 33 1)))
          (declare (type u64 v))
          (if (logbitp 63 v) 0 v)))))

(defun wasm-fetch-skip (kind)
  "a vector of labels (KIND 0), value types (1) or catch clauses (2) at the fetch's position, passed over"
  (declare (type u32 kind))
  (dotimes (k (wrap 32 (wasm-fetch-leb 32 0)))
    (case kind
      (0 (wasm-fetch-leb 32 0))
      (1 (wasm-fetch-blocktype))
      (t (let ((tag (wasm-fetch-u8)))
           (if (> tag 3) (setq *wasm-bad* 1)
               (progn (wasm-fetch-leb 32 0) (when (< tag 2) (wasm-fetch-leb 32 0))))))))
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun wasm-fetch-read (k)
    "the form reading one field of kind K at the fetch's position -> its value (0 for a vector, skipped)"
    (case k
      (:i32 '(wrap 32 (wasm-fetch-leb 32 1)))
      (:i64 '(wasm-fetch-leb 64 1))
      (:f32 '(wasm-fetch-fixed 4)) (:f64 '(wasm-fetch-fixed 8))
      ((:bytes :lanes) '(let ((lo (wasm-fetch-fixed 8))) (logior lo (ash (wasm-fetch-fixed 8) 64))))
      (:heaptype '(wrap 32 (wasm-fetch-leb 33 1)))
      ((:blocktype :valtype) '(wasm-fetch-blocktype))
      (:labels '(progn (wasm-fetch-skip 0) 0))
      (:types '(progn (wasm-fetch-skip 1) 0))
      (:catches '(progn (wasm-fetch-skip 2) 0))
      ((:laneidx :castop :reserved) '(wasm-fetch-u8))
      (t '(wrap 32 (wasm-fetch-leb 32 0)))))

  (defun wasm-fetch-bind (fields key)
    "the forms reading FIELDS (a production's) and binding them as WASM-BIND does"
    (let ((vars (loop for k in fields for i from 0 collect (intern (format nil "F~D" i))))
          (lanes (when (member :laneidx fields)
                   (if (eq (second key) :v128) (floor 128 (parse-integer (symbol-name (third key))))
                       (parse-integer (symbol-name (fourth key)))))))
      (if (eq (first fields) :memarg)
          ;; flags (the alignment, bit 6: a memory index follows), the memory, the offset
          `((let* ((flags (wrap 32 (wasm-fetch-leb 32 0)))
                   (memory (if (logbitp 6 flags) (wrap 32 (wasm-fetch-leb 32 0)) 0))
                   (offset (wasm-fetch-leb 64 0)))
              (when (> flags 127) (setq *wasm-bad* 1))
              (setf (wasm-imm cpu) offset (wasm-index cpu) memory)
              ,@(when (second fields)
                  `((let ((lane (wasm-fetch-u8)))
                      (when (>= lane ,lanes) (setq *wasm-bad* 1))
                      (setf (wasm-lane cpu) (wrap 8 lane)))))))
          `((let* ,(loop for k in fields for v in vars collect `(,v ,(wasm-fetch-read k)))
              ,@(loop for k in fields for v in vars
                      when (member k '(:memidx :tableidx :dataidx :elemidx))
                        collect `(unless (= ,v 0) (setf (wasm-exc cpu) 16))
                      when (eq k :laneidx)
                        collect `(progn (when (>= ,v ,lanes) (setq *wasm-bad* 1)) (setf (wasm-lane cpu) (wrap 8 ,v)))
                      when (eq k :reserved)
                        collect `(unless (= ,v 0) (setq *wasm-bad* 1))
                      when (eq k :castop)
                        collect `(when (> ,v 3) (setq *wasm-bad* 1)))
              ,@(when fields
                  `((setf (wasm-imm cpu) ,(first vars))))
              ,@(cond ((eq (first fields) :castop) `((setf (wasm-index cpu) (wrap 32 ,(fourth vars)))))
                      ((and (second fields) (not (member (second fields) '(:labels :types :catches))))
                       `((setf (wasm-index cpu) (wrap 32 ,(second vars))))))))))))

(defmacro define-fetch ()
  (let ((groups nil))
    ;; the words of each distinct reading, in the productions' order
    (dolist (row (reverse *productions*))
      (destructuring-bind (name byte sub fields key) row
        (declare (ignore name))
        (let* ((forms (wasm-fetch-bind fields key)) (g (assoc forms groups :test #'equal)))
          (if g (push (wasm-key byte sub) (cdr g)) (push (list forms (wasm-key byte sub)) groups)))))
    `(defun wasm-fetch (cpu pc)
       "the instruction at guest PC -> its normalised word (WASM-EXECUTE's), NPC the address after it, the
        immediate fields bound; a reserved opcode or a malformed field: *WASM-BAD* 1"
       (declare (type wasm cpu) (type u32 pc))
       (setq *wasm-at* pc *wasm-bad* 0)
       (setf (wasm-imm cpu) 0 (wasm-index cpu) 0 (wasm-lane cpu) 0)
       (let* ((byte (wasm-fetch-u8))
              (word (if (or ,@(loop for p in (sort (copy-list *prefixes*) #'<) collect `(= byte ,p)))
                        (logior byte (ash (wasm-fetch-leb 32 0) 8))
                        byte)))
         (declare (type u64 word))
         (case word
           ,@(loop for (forms . words) in (reverse groups) collect `(,(reverse words) ,@forms nil))
           (t (setq *wasm-bad* 1)))
         (setf (wasm-npc cpu) *wasm-at*)
         word))))

(define-fetch)

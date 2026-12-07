;;;; guest.lisp - IA-32 as a guest: decoding guest code, the executor over the forms, the step.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The guest role (docs/isa.md, "As a guest"), as src/isa/x86/guest.lisp
;;;; is x86-64's, with 32-bit mode's decoding ([SDM] Vol. 2A, 2.1-2.2):
;;;;
;;;;   (i386-step cpu)   decode the instruction at EIP (a cache by address),
;;;;                     run its form, move EIP on -> 0, or a stop code
;;;;
;;;; The legacy prefixes: 66H, F2H, F3H, LOCK (F0H: the model of one thread in
;;;; order needs nothing of it), the segment overrides (FS and GS give their
;;;; base, to a ModR/M address and to MOV A0-A3's moffs; CS, DS, ES and SS a
;;;; flat program's base 0, Vol. 3A, 3.2.1); 67H (a
;;;; 16-bit address) is a stop. There is no REX and no VEX. The candidates of
;;;; an opcode are tried in definition order (the aliases decode as the first).
;;;; A form the model has not (model.lisp) raises #UD, as the processor does.
;;;; A byte register 4-7 is AH..BH: the form's functions read register N's low
;;;; byte, so the step puts bits 15-8 of register N - 4 there before and back
;;;; after (src/isa/x86/guest.lisp, "AH..BH"). A string instruction under REP
;;;; repeats while ECX is not 0 (the REP page's Operation).
;;;;
;;;; Stop codes: +I386-OK+, +I386-FAULT+ (a form raised: I386-FAULT has the
;;;; kind; #UD for a form the model hasn't), +I386-UNDECODED+ (no form has the
;;;; bytes), +I386-UNREAD+ (the form's Operation isn't read: *I386-LAST-FORM*
;;;; says which), +I386-HIREG+ (AH..BH and the same register otherwise in one
;;;; instruction), +I386-ABSENT+ is not returned (#UD is a fault), +I386-PORT+
;;;; (IN or OUT at a port the machine refuses: *I386-PORT-REFUSED*, state.lisp).

(in-package :isa.i386)

(defconstant +i386-ok+ 0)
(defconstant +i386-fault+ 1)
(defconstant +i386-undecoded+ 2)
(defconstant +i386-unread+ 3)
(defconstant +i386-hireg+ 4)
(defconstant +i386-absent+ 5)
(defconstant +i386-port+ 6)

(declaim (type (signed-byte 32) *i386-last-form*))
(defparameter *i386-last-form* -1)

;;; ---- the candidates of an opcode ---------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun i386-buckets ()
    "key (map * 256 + opcode byte) -> the forms (indices, in order) of that opcode"
    (let ((h (make-hash-table)))
      (dolist (f (i386-form-list))
        (let* ((e (x86f-enc f)) (map (ldb (byte 2 8) e)) (opc (ldb (byte 8 0) e)))
          (dolist (k (if (= (ldb (byte 1 23) e) 1)
                         (loop for r below 8 collect (+ (* map 256) (logior (logand opc #xF8) r)))
                         (list (+ (* map 256) opc))))
            (push (x86f-index f) (gethash k h)))))
      (let ((out nil))
        (maphash (lambda (k v) (push (cons k (sort (copy-list v) #'<)) out)) h)
        (sort out #'< :key #'car)))))

;; (i386-find-form key p66 rep map opc modrm) -> the first form of the opcode whose encoding matches, or -1
(defmacro define-i386-find-form ()
  `(defun i386-find-form (key p66 rep map opc modrm)
     (declare (type u32 key) (type u8 p66 rep map opc modrm))
     (case key
       ,@(mapcar (lambda (b)
                   `(,(car b)
                     (cond ,@(mapcar (lambda (i) `((i386-match-p ,(aref *i386-enc* i) p66 rep map opc modrm) ,i))
                                     (cdr b))
                           (t -1))))
                 (i386-buckets))
       (otherwise -1))))

(define-i386-find-form)

;;; ---- decoding from guest memory, the decode cache ----------------------------------------
;;; Guest code is not written while it runs; a machine that loads code over code calls
;;; i386-cache-flush.

(defmacro i386-byte (a) `(with-isa (i386) (mem 8 ,a)))

(defun i386-read-le (a n)
  "the N bytes at guest address A, little-endian"
  (declare (type u32 a) (type u8 n))
  (let ((v 0))
    (declare (type u64 v))
    (dotimes (i n v)
      (setq v (logior v (ash (i386-byte (+ a i)) (* 8 i)))))))

(defconstant +i386-cache+ 65536)
(defmacro define-i386-cache (&rest slots)
  `(progn
     (declaim ,@(mapcar (lambda (s) `(type (simple-array ,(second s) (,+i386-cache+)) ,(first s))) slots))
     ,@(mapcar (lambda (s) `(defparameter ,(first s) (make-array ,+i386-cache+ :element-type ',(second s)
                                                                                 :initial-element ,(third s))))
               slots)))
;; *IC-PC* holds the address + 1 (0: empty)
(define-i386-cache
  (*ic-pc* u64 0) (*ic-form* (signed-byte 32) -1) (*ic-reg* u8 0) (*ic-rm* u8 0)
  (*ic-mem* u8 0) (*ic-base* u8 0) (*ic-index* u8 0) (*ic-scale* u8 1)
  (*ic-disp* (signed-byte 32) 0) (*ic-imm* u64 0) (*ic-len* u8 0) (*ic-seg* u8 0) (*ic-rep* u8 0)
  (*ic-hi* u8 0))

(defun i386-cache-flush ()
  (dotimes (i +i386-cache+) (setf (aref *ic-pc* i) 0)))

;; which of a form's register fields name byte registers: bit 0 its ModRM.reg operand, bit 1 its r/m (or
;; +r) operand
(defmacro define-i386-byteroles ()
  (let ((v (mapcar (lambda (f)
                     (let ((m 0))
                       (dolist (o (x86f-operands f) m)
                         (when (and (eq (third o) 'gpr) (= (fourth o) 8))
                           (case (second o) (:reg (setq m (logior m 1))) ((:rm :opreg) (setq m (logior m 2))))))))
                   (i386-form-list))))
    `(progn
       (declaim (type (simple-array u8 (,(length v))) *i386-byteroles*))
       (defparameter *i386-byteroles* (make-array ,(length v) :element-type 'u8 :initial-contents ',v)))))
(define-i386-byteroles)

(defun i386-decode-into (pc i)
  "decode the instruction at guest address PC into cache slot I -> its form, or -1"
  (declare (type u32 pc i))
  (let ((p pc) (p66 0) (rep 0) (seg 0) (map 0) (form -1) (go t) (bad 0))
    (declare (type u32 p) (type u8 p66 rep seg map bad) (type (signed-byte 32) form))
    ;; legacy prefixes (Vol. 2A, 2.1.1), in any order
    (loop while go do
      (let ((c (i386-byte p)))
        (cond ((= c #x66) (setq p66 1))
              ((= c #xF3) (setq rep 1))
              ((= c #xF2) (setq rep 2))
              ((= c #x64) (setq seg 1))
              ((= c #x65) (setq seg 2))
              ((= c #x67) (setq bad 1))
              ((or (= c #xF0) (= c #x2E) (= c #x36) (= c #x3E) (= c #x26)) nil)
              (t (setq go nil)))
        (when go (setq p (wrap 32 (+ p 1))))))
    (when (= (i386-byte p) #x0F)
      (setq map 1 p (wrap 32 (+ p 1)))
      (when (or (= (i386-byte p) #x38) (= (i386-byte p) #x3A))
        (setq map (if (= (i386-byte p) #x38) 2 3) p (wrap 32 (+ p 1)))))
    (let* ((opc (i386-byte p)) (modrm (i386-byte (+ p 1))) (key (+ (* map 256) opc)) (rep-of 0))
      (declare (type u8 rep-of))
      (setq form (if (= bad 1) -1 (i386-find-form key p66 rep map opc modrm)))
      ;; a repeat prefix no form of the opcode names (a string instruction's, REP RET's)
      (when (and (< form 0) (= bad 0) (/= rep 0))
        (setq rep-of rep form (i386-find-form key p66 0 map opc modrm)))
      ;; an operand-size prefix on a form of no 16-bit size (padding)
      (when (and (< form 0) (= bad 0) (= p66 1))
        (setq form (i386-find-form key 0 rep map opc modrm)))
      (when (>= form 0)
        (let ((e (aref *i386-enc* form)))
          (setq p (wrap 32 (+ p 1)))
          (setf (aref *ic-mem* i) 0 (aref *ic-reg* i) 0 (aref *ic-rm* i) 0 (aref *ic-seg* i) seg
                (aref *ic-rep* i) rep-of)
          (cond ((= (i386e plusr e) 1) (setf (aref *ic-rm* i) (logand opc 7)))
                ((>= (i386e extra e) 256) (setq p (wrap 32 (+ p 1))))
                ((/= (i386e modrm e) 0)
                 (let ((mod (ldb (byte 2 6) modrm)) (rm (ldb (byte 3 0) modrm)))
                   (setf (aref *ic-reg* i) (ldb (byte 3 3) modrm))
                   (setq p (wrap 32 (+ p 1)))
                   (if (= mod 3)
                       (setf (aref *ic-rm* i) rm)
                       (let ((base rm) (index 8) (scale 1) (dispsize (case mod (1 1) (2 4) (t 0))))
                         (declare (type u8 base index scale dispsize))
                         (setf (aref *ic-mem* i) 1)
                         (when (= rm 4)
                           (let ((sib (i386-byte p)))
                             (setq p (wrap 32 (+ p 1))
                                   scale (ash 1 (ldb (byte 2 6) sib))
                                   index (ldb (byte 3 3) sib)
                                   base (ldb (byte 3 0) sib))
                             (when (= index 4) (setq index 8))
                             (when (and (= mod 0) (= base 5)) (setq dispsize 4 base 8))))
                         (when (and (= mod 0) (= rm 5)) (setq base 8 dispsize 4))
                         ;; base 8: none (a displacement alone)
                         (setf (aref *ic-base* i) base (aref *ic-index* i) index (aref *ic-scale* i) scale
                               (aref *ic-disp* i) (if (= dispsize 1)
                                                      (sext 8 (i386-read-le p 1))
                                                      (sext 32 (i386-read-le p dispsize))))
                         (setq p (wrap 32 (+ p dispsize))))))))
          (setf (aref *ic-imm* i) (logior (i386-read-le p (i386e imm e))
                                          (ash (i386-read-le (+ p (i386e imm e)) (i386e imm2 e)) 32)))
          (setq p (wrap 32 (+ p (i386e imm e) (i386e imm2 e))))
          (setf (aref *ic-len* i) (wrap 8 (- p pc)))
          ;; which byte register operands are AH..BH (Vol. 2A, 2.1.5, Table 2-2)
          (let ((b (aref *i386-byteroles* form)) (h 0))
            (declare (type u8 h))
            (when (and (logbitp 0 b) (>= (aref *ic-reg* i) 4)) (setq h (logior h 1)))
            (when (and (logbitp 1 b) (= (aref *ic-mem* i) 0) (>= (aref *ic-rm* i) 4)) (setq h (logior h 2)))
            (setf (aref *ic-hi* i) h))))
      (setf (aref *ic-form* i) form)
      form)))

(defun i386-fetch (pc)
  "the cache slot holding the decoded instruction at PC (decoded now if it isn't there); its form < 0
   when nothing decodes"
  (declare (type u32 pc))
  (let ((i (wrap 16 (logxor pc (ash pc -16)))))
    (declare (type u32 i))
    (unless (= (aref *ic-pc* i) (+ pc 1))
      (setf (aref *ic-pc* i) (+ pc 1))
      (i386-decode-into pc i))
    i))

;;; ---- AH..BH ------------------------------------------------------------------------------

(defun i386-hi-clash-p (hi r m memp)
  (declare (type u8 hi r m memp))
  (or (and (= hi 2) (= r m)) (and (= hi 1) (= memp 0) (= r m))))

(defun i386-hi-in (cpu n)
  (declare (type i386 cpu) (type u8 n))
  (setf (aref (i386-gprs cpu) n) (dpb (ldb (byte 8 8) (aref (i386-gprs cpu) (- n 4))) (byte 8 0) (aref (i386-gprs cpu) n)))
  nil)

(defun i386-hi-out (cpu n saved orig)
  (declare (type i386 cpu) (type u8 n) (type u32 saved) (type u8 orig))
  (let ((b (ldb (byte 8 0) (aref (i386-gprs cpu) n))))
    (setf (aref (i386-gprs cpu) n) saved)
    (unless (= b orig)
      (setf (aref (i386-gprs cpu) (- n 4)) (dpb b (byte 8 8) (aref (i386-gprs cpu) (- n 4))))))
  nil)

;;; ---- the executor ------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun i386-exec-arm (f)
    (let* ((m (isa.x86:x86-mem-operand (x86f-operands f)))
           (mode (x86-mode :i386))
           (reg `(,(isa.x86:x86-fn-name (x86f-name f) mode) cpu ,@(isa.x86::x86-call-args f nil)))
           (mem (when m `(,(isa.x86:x86-mem-fn-name (x86f-name f) mode) cpu ,@(isa.x86::x86-call-args f t)))))
      `(,(x86f-index f)
        ,(cond ((x86f-absent f) '(setq absent t))
               ((x86f-unread f) '(setq unread t))
               ((not (isa.x86::x86-guest-runnable-p f)) '(setq unread t))
               ((and m (eq (third m) 'mem)) mem)
               (m `(if (= memp 1) ,mem ,reg))
               (t reg))))))

;; (i386-execute cpu form reg rm vvvv memp ea imm) -> 0 run, 1 its Operation isn't read, 2 the model
;; hasn't it
(defmacro define-i386-execute ()
  `(defun i386-execute (cpu form reg rm vvvv memp ea imm)
     (declare (type i386 cpu) (type (signed-byte 32) form) (type u8 reg rm vvvv memp) (type u32 ea) (type u64 imm)
              (ignorable reg rm vvvv memp ea imm))
     (let ((unread nil) (absent nil))
       (case form
         ,@(mapcar #'i386-exec-arm (i386-form-list))
         (otherwise (setq unread t)))
       (cond (absent 2) (unread 1) (t 0)))))

(define-i386-execute)

;;; ---- the step ---------------------------------------------------------------------------

(defun i386-seg-addr (cpu i a)
  "offset A in cache slot I's segment -> the linear address (a flat segment's base 0; FS's, GS's)"
  (declare (type i386 cpu) (type u32 i a))
  (case (aref *ic-seg* i)
    (1 (wrap 32 (+ a (i386-fsbase cpu))))
    (2 (wrap 32 (+ a (i386-gsbase cpu))))
    (otherwise a)))

(defun i386-ea (cpu i)
  "the effective address of cache slot I's memory operand"
  (declare (type i386 cpu) (type u32 i))
  (let* ((base (aref *ic-base* i)) (index (aref *ic-index* i)))
    (i386-seg-addr cpu i (wrap 32 (+ (if (= base 8) 0 (aref (i386-gprs cpu) base))
                                     (if (= index 8) 0 (* (aref (i386-gprs cpu) index) (aref *ic-scale* i)))
                                     (aref *ic-disp* i))))))

;; MOV A0-A3: the moffs is an offset in the segment, as a ModR/M displacement is ([SDM] "MOV", A0-A3:
;; "Move byte at (seg:offset) to AL" ...; the segment DS unless a prefix overrides it)
(defmacro i386-moffs-opc-p (e)
  `(and (= (i386e map ,e) 0) (>= (i386e opc ,e) #xA0) (<= (i386e opc ,e) #xA3)))

;; string instructions (MOVS ... SCAS: A4-A7, AA-AF of the one-byte map), and those whose repetition
;; stops on ZF (CMPS, SCAS)
(defmacro i386-string-opc-p (e)
  `(and (= (i386e map ,e) 0) (or (and (>= (i386e opc ,e) #xA4) (<= (i386e opc ,e) #xA7))
                                (and (>= (i386e opc ,e) #xAA) (<= (i386e opc ,e) #xAF)))))
(defmacro i386-zf-string-p (e)
  `(or (= (i386e opc ,e) #xA6) (= (i386e opc ,e) #xA7) (= (i386e opc ,e) #xAE) (= (i386e opc ,e) #xAF)))

(defun i386-step (cpu)
  "run the instruction at EIP -> +I386-OK+ or a stop code (EIP stays at the instruction)"
  (declare (type i386 cpu))
  (let* ((pc (i386-eip cpu)) (i (i386-fetch pc)) (form (aref *ic-form* i)))
    (setq *i386-last-form* form)
    (cond ((< form 0) +i386-undecoded+)
          ((and (/= (aref *ic-hi* i) 0)
                (i386-hi-clash-p (aref *ic-hi* i) (aref *ic-reg* i) (aref *ic-rm* i) (aref *ic-mem* i)))
           +i386-hireg+)
          (t
           (setf (i386-neip cpu) (wrap 32 (+ pc (aref *ic-len* i))) (i386-fault cpu) 0)
           (let* ((memp (aref *ic-mem* i)) (ea (if (= memp 1) (i386-ea cpu i) 0)) (e (aref *i386-enc* form))
                  (st 0) (hi (aref *ic-hi* i)) (r (aref *ic-reg* i)) (m (aref *ic-rm* i))
                  (imm (if (i386-moffs-opc-p e) (i386-seg-addr cpu i (wrap 32 (aref *ic-imm* i))) (aref *ic-imm* i)))
                  (sr (aref (i386-gprs cpu) r)) (sm (aref (i386-gprs cpu) m))
                  (hr (ldb (byte 8 8) (aref (i386-gprs cpu) (logand (- r 4) 7))))
                  (hm (ldb (byte 8 8) (aref (i386-gprs cpu) (logand (- m 4) 7)))))
             (declare (type u8 hi r m hr hm st) (type u32 sr sm) (type u64 imm))
             (when (logbitp 0 hi) (i386-hi-in cpu r))
             (when (and (logbitp 1 hi) (or (not (logbitp 0 hi)) (/= m r))) (i386-hi-in cpu m))
             (if (and (/= (aref *ic-rep* i) 0) (i386-string-opc-p e))
                 ;; REP/REPE/REPNE ([SDM] "REP/REPE/REPZ/REPNE/REPNZ", Operation)
                 (loop while (and (= st 0) (/= (aref (i386-gprs cpu) 1) 0) (= (i386-fault cpu) 0))
                       do (setq st (i386-execute cpu form r m 0 memp ea imm))
                          (setf (aref (i386-gprs cpu) 1) (wrap 32 (- (aref (i386-gprs cpu) 1) 1)))
                          (when (and (i386-zf-string-p e)
                                     (if (= (aref *ic-rep* i) 1)
                                         (= (ldb (byte 1 6) (i386-eflags cpu)) 0)
                                         (= (ldb (byte 1 6) (i386-eflags cpu)) 1)))
                            (return)))
                 (setq st (i386-execute cpu form r m 0 memp ea imm)))
             (when (logbitp 0 hi) (i386-hi-out cpu r sr hr))
             (when (and (logbitp 1 hi) (or (not (logbitp 0 hi)) (/= m r))) (i386-hi-out cpu m sm hm))
             (cond ((= st 1) +i386-unread+)
                   ;; a form the model hasn't: #UD, as the processor raises it
                   ((= st 2) (setf (i386-fault cpu) 7) +i386-fault+)
                   ((/= (i386-fault cpu) 0) +i386-fault+)
                   ((/= *i386-port-refused* 0) +i386-port+)
                   (t (setf (i386-eip cpu) (i386-neip cpu)) +i386-ok+)))))))

;; (i386-say-form form): print form FORM's name (for a stop's report)
(defmacro define-i386-say-form ()
  `(defun i386-say-form (form)
     (declare (type (signed-byte 32) form))
     (case form
       ,@(mapcar (lambda (f) `(,(x86f-index f) (host-write-string ,(string-downcase (symbol-name (x86f-name f))))))
                 (i386-form-list))
       (otherwise (host-write-string "(none)")))
     nil))

(define-i386-say-form)

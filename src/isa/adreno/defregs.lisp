;;;; defregs.lisp - the Adreno register database as Lisp: DEFADRENO-ENUM, -BITSET, -DOMAIN, -REG, -ARRAY and their lookups.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gen/regs.lisp (tools/adrenogen, from Mesa's freedreno register database [MESAFD]) is one form per
;;;; element of the database, in its files' order:
;;;;
;;;;   (defadreno-enum "pc_di_primtype" ("DI_PT_NONE" 0) ("DI_PT_POINTLIST" 1) ...)
;;;;   (defadreno-bitset "a6xx_gras_su_cntl" :inline t ("CULL_FRONT" 0 0 "boolean") ...)
;;;;   (defadreno-domain "A6XX" 32 :varset "chip")
;;;;   (defadreno-reg "A6XX" "GRAS_SU_CNTL" #x8090 32 :type "a6xx_gras_su_cntl" :chip (6 7) :usage "draw"
;;;;     :fields (("RENDERTARGETINDEXINCR" 18 18 "boolean") ...))
;;;;   (defadreno-array "A6XX" "GRAS_CL_VIEWPORT" #x8010 6 16 :chip (6 7) :usage "draw")
;;;;   (defadreno-reg "A6XX" "XOFFSET" #x0 32 :array "GRAS_CL_VIEWPORT" :type "float" :chip (6 7))
;;;;
;;;; Names stay the database's strings. :chip (lo hi) is the chips a form exists on (A6XX is 6; nil no
;;;; bound); one register name has a form per offset it had (GRAS_SU_CNTL is 8090h on A6XX and A7XX,
;;;; 8209h on A8XX). A register's fields are its own and those of the bitset its :type names, each on
;;;; the chips of its own :chip. A packet's payload is a domain too (CP_DRAW_INDX_OFFSET: its dword 0
;;;; is the register "0", typed vgt_draw_initiator_a4xx).
;;;;
;;;; At compile time, for the build's Adreno model (its :chip):
;;;;   (adreno-reg-spec "GRAS_SU_CNTL" [domain])      the register's form on the chip
;;;;   (adreno-array-spec "RB_MRT" [domain])            an array's
;;;;   (adreno-member-spec "RB_MRT" "BUF_INFO" [domain]) an array member's
;;;;   (adreno-reg-fields spec)                         ((name low high type . plist) ...) on the chip
;;;;   (adreno-field-spec spec "CULL_FRONT")            one of them
;;;;   (adreno-enum-value-of "pc_di_primtype" "DI_PT_TRILIST")  a value, on the chip
;;;;   (adreno-enum-name-of "adreno_pm4_type3_packets" #x38)    the name the chip gives a value
;;;;   (adreno-reg-name-at #x8822 [domain])             the name cffdump gives the dword at an offset:
;;;;                                                    "RB_MRT[0].BUF_INFO" (index 0 as 0, others 0x..)
;;;; and for run time, macros that leave constants:
;;;;   (adreno-reg "GRAS_SU_CNTL") (adreno-reg "RB_MRT" i "BUF_INFO")   offsets
;;;;   (adreno-reg-value "GRAS_SU_CNTL" :cull_back 1 :front_cw x)       a register's word
;;;;   (adreno-field "GRAS_SU_CNTL" "CULL_BACK" word)                   a field of a word
;;;;   (adreno-enum-value "pc_di_primtype" "DI_PT_TRILIST")             an enum's value
;;;; Each refuses, naming what it was given and what the chip has: a register or field the chip
;;;; lacks, a constant that does not fit its field, an enum value the database leaves without a
;;;; number (INDEX_SIZE_INVALID: rnn.c gives it none, gen_header.py 0).

(in-package :isa.adreno)

;;; ---- the model ------------------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun adreno-model ()
    "the build's Adreno model (model/<name>.lisp): its name"
    (let ((ms (family-models 'adreno :gpu)))
      (cond ((null ms) (error "no Adreno model is loaded (src/isa/adreno/model/<name>.lisp)"))
            ((cdr ms) (error "two Adreno models are loaded (~{~(~A~)~^, ~}): a build has one" ms))
            (t (first ms)))))

  (defun adreno-chip ()
    "the model's chip: the register database's variant (A6XX 6, A7XX 7, A8XX 8)"
    (model-prop (adreno-model) :chip))

  (defun ir3-gen ()
    "the model's ir3 generation, as isaspec counts it (600 for every a6xx)"
    (model-prop (adreno-model) :isa-gen)))

;;; ---- the tables -----------------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *adreno-enums* nil "((name plist value...) ...), the last defined first; a value (name number . plist)")
  (defvar *adreno-bitsets* nil "((name plist field...) ...), the last defined first; a field (name low high [type] . plist)")
  (defvar *adreno-domains* nil "((name width . plist) ...), the last defined first")
  (defvar *adreno-regs* nil "((domain name offset width . plist) ...), the last defined first")
  (defvar *adreno-arrays* nil "((domain name offset stride length . plist) ...), the last defined first")
  (defvar *adreno-order* nil "((:reg . form) or (:array . form) ...): registers and arrays, the last defined first")

  (defun adreno-split-options (args)
    "ARGS as (keyword value ...) then lists: (values plist lists)"
    (let ((plist nil))
      (loop while (and args (keywordp (car args)))
            do (push (pop args) plist) (push (pop args) plist))
      (values (nreverse plist) args)))

  (defun adreno-on-chip-p (plist chip)
    "does a form with PLIST exist on CHIP?"
    (let ((r (getf plist :chip)))
      (or (null r)
          (and (or (null (first r)) (>= chip (first r)))
               (or (null (second r)) (<= chip (second r)))))))

  (defun adreno-chips-text (plist)
    (let ((r (getf plist :chip)))
      (cond ((null r) "every chip")
            ((and (first r) (eql (first r) (second r))) (format nil "A~DXX" (first r)))
            ((null (second r)) (format nil "A~DXX and later" (first r)))
            ((null (first r)) (format nil "up to A~DXX" (second r)))
            (t (format nil "A~DXX to A~DXX" (first r) (second r)))))))

(defmacro defadreno-enum (name &rest args)
  (multiple-value-bind (plist values) (adreno-split-options args)
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (push '(,name ,plist ,@values) *adreno-enums*)
       ,name)))

(defmacro defadreno-bitset (name &rest args)
  (multiple-value-bind (plist fields) (adreno-split-options args)
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (push '(,name ,plist ,@fields) *adreno-bitsets*)
       ,name)))

(defmacro defadreno-domain (name width &rest plist)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push '(,name ,width ,@plist) *adreno-domains*)
     ,name))

(defmacro defadreno-reg (domain name offset width &rest plist)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push '(,domain ,name ,offset ,width ,@plist) *adreno-regs*)
     (push (cons :reg (first *adreno-regs*)) *adreno-order*)
     ,name))

(defmacro defadreno-array (domain name offset stride length &rest plist)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push '(,domain ,name ,offset ,stride ,length ,@plist) *adreno-arrays*)
     (push (cons :array (first *adreno-arrays*)) *adreno-order*)
     ,name))

;;; ---- lookups (compile time) -----------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun adreno-one (what name candidates chip all)
    "the one form of CANDIDATES (those on CHIP of ALL, the forms named NAME): an error when none or two"
    (cond ((null candidates)
           (if all
               (error "the ~A ~A does not exist on A~DXX (it exists on ~{~A~^; ~})" what name chip
                      (mapcar (lambda (f) (adreno-chips-text (nthcdr 4 f))) all))
               (error "no ~A ~A in the register database (gen/regs.lisp)" what name)))
          ((cdr candidates)
           (error "the ~A ~A has ~D forms on A~DXX: the database is ambiguous" what name (length candidates) chip))
          (t (first candidates))))

  (defun adreno-reg-spec (name &optional (domain "A6XX") (chip (adreno-chip)))
    "the form (domain name offset width . plist) of register NAME (not an array member) on CHIP"
    (let ((all (remove-if-not (lambda (r) (and (string= (first r) domain) (string= (second r) name)
                                               (not (getf (nthcdr 4 r) :array))))
                              (reverse *adreno-regs*))))
      (adreno-one "register" name (remove-if-not (lambda (r) (adreno-on-chip-p (nthcdr 4 r) chip)) all) chip all)))

  (defun adreno-reg-exists-p (name &optional (domain "A6XX") (chip (adreno-chip)))
    "is there a register NAME (not an array member) on CHIP?"
    (some (lambda (r) (and (string= (first r) domain) (string= (second r) name) (not (getf (nthcdr 4 r) :array))
                           (adreno-on-chip-p (nthcdr 4 r) chip)))
          *adreno-regs*))

  (defun adreno-array-spec (name &optional (domain "A6XX") (chip (adreno-chip)))
    "the form (domain name offset stride length . plist) of array NAME on CHIP"
    (let ((all (remove-if-not (lambda (a) (and (string= (first a) domain) (string= (second a) name)))
                              (reverse *adreno-arrays*))))
      (adreno-one "array" name
                  (remove-if-not (lambda (a) (adreno-on-chip-p (nthcdr 5 a) chip)) all) chip
                  (mapcar (lambda (a) (list* (first a) (second a) (third a) (fourth a) (nthcdr 5 a))) all))))

  (defun adreno-member-spec (array member &optional (domain "A6XX") (chip (adreno-chip)))
    "the form of register MEMBER of array ARRAY on CHIP (its offset within an element)"
    (adreno-array-spec array domain chip)
    (let ((all (remove-if-not (lambda (r) (and (string= (first r) domain) (string= (second r) member)
                                               (equal (getf (nthcdr 4 r) :array) array)))
                              (reverse *adreno-regs*))))
      (adreno-one "register" (format nil "~A[].~A" array member)
                  (remove-if-not (lambda (r) (adreno-on-chip-p (nthcdr 4 r) chip)) all) chip all)))

  (defun adreno-bitset-fields (name chip)
    (let ((b (assoc name *adreno-bitsets* :test #'string=)))
      (and b (remove-if-not (lambda (f) (adreno-on-chip-p (nthcdr 4 f) chip)) (cddr b)))))

  (defun adreno-reg-fields (spec &optional (chip (adreno-chip)))
    "the fields of register form SPEC on CHIP: its own, then its type's (a bitset), each (name low high type . plist);
     a register of one value (no fields, or :bits) is one field named \"\""
    (let* ((plist (nthcdr 4 spec))
           (own (remove-if-not (lambda (f) (adreno-on-chip-p (nthcdr 4 f) chip)) (getf plist :fields)))
           (typed (and (getf plist :type) (adreno-bitset-fields (getf plist :type) chip)))
           (all (append own (remove-if (lambda (f) (find (first f) own :key #'first :test #'string=)) typed))))
      (or all
          (let ((bits (getf plist :bits)))
            (list (list "" (if bits (first bits) 0) (if bits (second bits) (1- (fourth spec)))
                        (getf plist :type)))))))

  (defun adreno-field-spec (spec field &optional (chip (adreno-chip)))
    (or (find field (adreno-reg-fields spec chip) :key #'first :test #'string-equal)
        (error "the register ~A has no field ~A on A~DXX (its fields: ~{~A~^ ~})" (second spec) field chip
               (mapcar #'first (adreno-reg-fields spec chip)))))

  (defun adreno-enum-spec (name)
    (or (assoc name *adreno-enums* :test #'string=)
        (error "no enum ~A in the register database (gen/regs.lisp)" name)))

  (defun adreno-enum-value-of (enum value &optional (chip (adreno-chip)))
    "the number of value VALUE of ENUM on CHIP"
    (let* ((e (adreno-enum-spec enum))
           (all (remove-if-not (lambda (v) (string= (first v) value)) (cddr e)))
           (here (remove-if-not (lambda (v) (adreno-on-chip-p (cddr v) chip)) all)))
      (cond ((null all) (error "the enum ~A has no value ~A" enum value))
            ((null here) (error "the enum ~A's value ~A does not exist on A~DXX (it exists on ~A)" enum value chip
                                (adreno-chips-text (cddr (first all)))))
            ((null (second (first here)))
             (error "the enum ~A's value ~A has no number in the database (rnn.c gives it none, gen_header.py 0)"
                    enum value))
            (t (second (first here))))))

  (defun adreno-enum-name-of (enum number &optional (chip (adreno-chip)))
    "the first value of ENUM on CHIP whose number is NUMBER (rnndec's choice), or nil"
    (first (find-if (lambda (v) (and (eql (second v) number) (adreno-on-chip-p (cddr v) chip)))
                    (cddr (adreno-enum-spec enum)))))

  (defvar *adreno-name-at* nil "((domain chip . hash-table) ...): an offset -> the name cffdump gives it")

  (defun adreno-index-text (i)
    "an index or an offset as rnndec prints it (%#x): 0, then 0x1, 0x2 ..."
    (if (= i 0) "0" (format nil "0x~(~X~)" i)))

  (defun adreno-names-at (domain chip)
    "an offset -> the name cffdump gives the dword there (rnndec.c's trymatch): the first register or array of
     the domain, in the database's order, that covers it. A register's second dword is NAME_HI when it holds
     an address, else NAME+0x1; an array element's dword no member covers is ARRAY[i]+off"
    (let ((c (assoc (cons domain chip) *adreno-name-at* :test #'equal)))
      (if c
          (cdr c)
          (let ((h (make-hash-table)))
            (flet ((put (at name &optional spec) (unless (gethash at h) (setf (gethash at h) (cons name spec))))
                   (high (r name) (if (member (getf (nthcdr 4 r) :type) '("address" "waddress") :test #'equal)
                                      (format nil "~A_HI" name)
                                      (format nil "~A+0x1" name))))
              (dolist (e (reverse *adreno-order*))
                (let ((f (cdr e)))
                  (cond ((and (eq (car e) :reg) (string= (first f) domain) (not (getf (nthcdr 4 f) :array))
                              (adreno-on-chip-p (nthcdr 4 f) chip))
                         (put (third f) (second f) f)
                         (when (= (fourth f) 64) (put (1+ (third f)) (high f (second f)))))
                        ((and (eq (car e) :array) (string= (first f) domain) (adreno-on-chip-p (nthcdr 5 f) chip))
                         (destructuring-bind (dom name offset stride length &rest plist) f
                           (declare (ignore dom plist))
                           (let ((members (remove-if-not
                                           (lambda (r) (and (string= (first r) domain) (equal (getf (nthcdr 4 r) :array) name)
                                                            (adreno-on-chip-p (nthcdr 4 r) chip)))
                                           (reverse *adreno-regs*))))
                             (dotimes (i length)
                               (let ((el (format nil "~A[~A]" name (adreno-index-text i))))
                                 (dotimes (j stride)
                                   (let ((m (find-if (lambda (r) (or (= (third r) j)
                                                                     (and (= (fourth r) 64) (= (1+ (third r)) j))))
                                                     members)))
                                     (put (+ offset (* i stride) j)
                                          (cond ((null m) (format nil "~A+~A" el (adreno-index-text j)))
                                                ((= (third m) j) (format nil "~A.~A" el (second m)))
                                                (t (high m (format nil "~A.~A" el (second m)))))
                                          (and m (= (third m) j) m)))))))))))))
            (push (cons (cons domain chip) h) *adreno-name-at*)
            h))))

  (defun adreno-reg-name-at (offset &optional (domain "A6XX") (chip (adreno-chip)))
    "the name of the register at OFFSET on CHIP, as cffdump prints it, or nil"
    (car (gethash offset (adreno-names-at domain chip))))

  (defun adreno-reg-spec-at (offset &optional (domain "A6XX") (chip (adreno-chip)))
    "the form of the register that starts at OFFSET (nil for a 64-bit one's second dword, an array element's
     dword no member covers, or none)"
    (cdr (gethash offset (adreno-names-at domain chip)))))

;;; ---- a value as cffdump prints it (compile time) ---------------------------------------------------
;;;
;;; ADRENO-FORMAT-REG gives the text Mesa's cffdump prints for a register's value (rnndec.c's
;;; rnndec_decodeval, MIT, read for its rules): a bitset as "{ FIELD | FIELD = value | 0x<bits no field
;;; has> }" ("{ 0 }" when nothing is set), its boolean fields by name when set, a field named UNKn as hex
;;; and left out when 0; an enum's value by name (the first the chip has), else hex; uint and int in
;;; decimal; hex, address and waddress as C's %#x (0 is 0); float as C's %f; fixed and ufixed as %lf of the
;;; value over 2^radix; a3xx_regid as rN.c; a field with no type a boolean when it is bit 0 alone, else hex
;;; (rnn.c's preptypeinfo). A value with bits outside the type's range gets them appended as " | 0x...".
;;; tests/isa/adreno/mesa.lisp compares it with every register cffdump decoded in Mesa's reference logs.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun adreno-hex (v) (if (= v 0) "0" (format nil "0x~(~X~)" v)))

  (defun adreno-fixed6 (num den)
    "NUM/DEN as C's %f (%lf): 6 decimals of the exact value rounded half to even, as glibc does (integers
     only: ctil has no ratios)"
    (multiple-value-bind (q r) (floor (* 1000000 (abs num)) den)
      (let ((n (cond ((> (* 2 r) den) (1+ q)) ((and (= (* 2 r) den) (oddp q)) (1+ q)) (t q))))
        (multiple-value-bind (i f) (floor n 1000000)
          (format nil "~:[~;-~]~D.~6,'0D" (< num 0) i f)))))

  (defun adreno-float-text (bits width)
    "an IEEE float of WIDTH (16, 32, 64) bits as C's %f, from its exact value; inf, -inf, nan, -nan as glibc"
    (multiple-value-bind (ebits mbits) (ecase width (16 (values 5 10)) (32 (values 8 23)) (64 (values 11 52)))
      (let* ((sign (ldb (byte 1 (1- width)) bits)) (e (ldb (byte ebits mbits) bits)) (m (ldb (byte mbits 0) bits))
             (bias (1- (ash 1 (1- ebits))))
             (mant (if (= e 0) m (+ m (ash 1 mbits))))
             (exp2 (- (if (= e 0) 1 e) bias mbits)))
        (if (= e (1- (ash 1 ebits)))
            (format nil "~:[~;-~]~A" (= sign 1) (if (= m 0) "inf" "nan"))
            (let ((text (if (>= exp2 0) (adreno-fixed6 (ash mant exp2) 1) (adreno-fixed6 mant (ash 1 (- exp2))))))
              (if (= sign 1) (concatenate 'string "-" text) text))))))

  (defun adreno-unknown-name-p (name)
    "rnndec's is_unknown: the name is UNK and a number"
    (and (> (length name) 3) (string= name "UNK" :end1 3) (digit-char-p (char name 3))))

  (defun adreno-type-bitset (type)
    (and type (assoc type *adreno-bitsets* :test #'string=)))
  (defun adreno-type-enum (type)
    (and type (assoc type *adreno-enums* :test #'string=)))

  (defun adreno-decode-val (type low high own radix shr value chip)
    "rnndec_decodeval: VALUE read through a type (TYPE, its own fields OWN, bits LOW..HIGH, RADIX, SHR)"
    (let* ((mask (ash (1- (ash 1 (1+ (- high low)))) low))
           (v (ash (ash (logand value mask) (- low)) (or shr 0)))
           (width (1+ (- high low)))
           (bs (adreno-type-bitset type))
           (en (adreno-type-enum type))
           (res
             (cond
               (en (let ((hit (find-if (lambda (x) (and (eql (second x) v) (adreno-on-chip-p (cddr x) chip))) (cddr en))))
                     (if hit (first hit) (adreno-hex v))))
               ((or bs own)
                (let* ((fields (append (remove-if-not (lambda (f) (adreno-on-chip-p (nthcdr 4 f) chip)) own)
                                       (and bs (remove-if-not (lambda (f) (adreno-on-chip-p (nthcdr 4 f) chip)) (cddr bs)))))
                       (seen 0) (parts nil))
                  (dolist (f fields)
                    (destructuring-bind (fname flo fhi &optional ftype &rest fplist) f
                      (let ((tm (ash (1- (ash 1 (1+ (- fhi flo)))) flo)))
                        (unless (and (= (logand v tm) 0) (adreno-unknown-name-p fname))
                          (setq seen (logior seen tm))
                          (cond ((or (equal ftype "boolean") (and (null ftype) (= flo 0) (= fhi 0)))
                                 (when (/= (logand v tm) 0) (push fname parts)))
                                ((and (adreno-unknown-name-p fname) (not (equal ftype "a3xx_regid")))
                                 (push (format nil "~A = ~A" fname
                                               (adreno-hex (ash (ash (logand v tm) (- flo)) (or (getf fplist :shr) 0))))
                                       parts))
                                (t (push (format nil "~A = ~A" fname
                                                 (adreno-decode-val ftype flo fhi nil (getf fplist :radix) (getf fplist :shr)
                                                                    (logand v tm) chip))
                                         parts)))))))
                  (when (/= (logandc2 v seen) 0) (push (adreno-hex (logandc2 v seen)) parts))
                  (format nil "{ ~:[0~;~:*~{~A~^ | ~}~] }" (reverse parts))))
               ((member type '("hex" "address" "waddress") :test #'equal) (adreno-hex v))
               ((equal type "float") (if (member width '(16 32 64)) (adreno-float-text v width) (adreno-hex v)))
               ((equal type "fixed")
                (if (logbitp (1- width) v)
                    (adreno-fixed6 (- v (ash 1 width)) (ash 1 (or radix 0)))
                    (adreno-fixed6 v (ash 1 (or radix 0)))))
               ((equal type "ufixed") (adreno-fixed6 v (ash 1 (or radix 0))))
               ((equal type "a3xx_regid") (format nil "r~D.~C" (ash v -2) (char "xyzw" (logand v 3))))
               ((equal type "uint") (format nil "~D" v))
               ((equal type "int") (format nil "~D" (if (logbitp (1- width) v) (- v (ash 1 width)) v)))
               ((or (equal type "boolean") (and (null type) (= low 0) (= high 0)))
                (case v (0 "FALSE") (1 "TRUE") (t (adreno-hex v))))
               (t (adreno-hex v)))))
      (if (/= (logandc2 value mask) 0)
          (format nil "~A | ~A" res (adreno-hex (logandc2 value mask)))
          res)))

  (defun adreno-format-reg (spec value &optional (chip (adreno-chip)))
    "the text cffdump prints for register form SPEC holding VALUE"
    (let* ((plist (nthcdr 4 spec)) (bits (getf plist :bits)))
      (adreno-decode-val (getf plist :type) (if bits (first bits) 0) (if bits (second bits) (1- (fourth spec)))
                         (getf plist :fields) (getf plist :radix) (getf plist :shr) value chip))))

;;; ---- run-time macros ------------------------------------------------------------------------------

(defmacro adreno-reg (name &optional index member)
  "a register's offset (dwords): (adreno-reg \"GRAS_SU_CNTL\"), (adreno-reg \"RB_MRT\" i \"BUF_INFO\")"
  (if member
      (let ((a (adreno-array-spec name)) (m (adreno-member-spec name member)))
        (when (and (integerp index) (not (< -1 index (fifth a))))
          (error "~A[~D]: the array has ~D elements on A~DXX" name index (fifth a) (adreno-chip)))
        (if (integerp index)
            (+ (third a) (* index (fourth a)) (third m))
            `(+ ,(+ (third a) (third m)) (* ,(fourth a) ,index))))
      (third (adreno-reg-spec name))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun adreno-field-value-form (reg f value)
    "the form of VALUE for field F of register REG: an integer checked against the field's width, a string
     a value of the field's enum, else a form whose low bits the field takes"
    (let ((w (1+ (- (third f) (second f)))))
      (cond ((integerp value)
             (unless (< -1 value (ash 1 w))
               (error "~A.~A is ~D bits: ~D does not fit (0 to ~D)" reg (first f) w value (1- (ash 1 w))))
             value)
            ((stringp value)
             (unless (fourth f) (error "~A.~A has no enum type: ~S is no value of it" reg (first f) value))
             (adreno-field-value-form reg f (adreno-enum-value-of (fourth f) value)))
            (t `(ldb (byte ,w 0) ,value))))))

(defmacro adreno-reg-value (reg &rest fields)
  "register REG's word with FIELDS (:name value ...) set and the rest 0; for an array member, REG is
   (\"ARRAY\" \"MEMBER\"); for a dword of a packet's payload, (:packet \"CP_DRAW_INDX_OFFSET\" \"0\")"
  (let* ((spec (cond ((and (consp reg) (eq (first reg) :packet)) (adreno-reg-spec (third reg) (second reg)))
                     ((consp reg) (adreno-member-spec (first reg) (second reg)))
                     (t (adreno-reg-spec reg))))
         (name (cond ((and (consp reg) (eq (first reg) :packet)) (format nil "~A.~A" (second reg) (third reg)))
                     ((consp reg) (format nil "~A.~A" (first reg) (second reg)))
                     (t reg)))
         (const 0) (terms nil))
    (loop for (k v) on fields by #'cddr
          do (let* ((f (adreno-field-spec spec (symbol-name k)))
                    (form (adreno-field-value-form name f v)))
               (if (integerp form)
                   (setq const (logior const (ash form (second f))))
                   (push (if (= (second f) 0) form `(ash ,form ,(second f))) terms))))
    (cond ((null terms) const)
          ((= const 0) (if (cdr terms) `(logior ,@(reverse terms)) (first terms)))
          (t `(logior ,const ,@(reverse terms))))))

(defmacro adreno-field (reg field word)
  "field FIELD of register REG's WORD"
  (let ((f (adreno-field-spec (if (consp reg) (adreno-member-spec (first reg) (second reg)) (adreno-reg-spec reg))
                              field)))
    `(bit-field ,word ,(second f) ,(1+ (- (third f) (second f))))))

(defmacro adreno-packet-field (domain reg field word)
  "field FIELD of dword REG of packet DOMAIN's payload: (adreno-packet-field \"CP_DRAW_INDX_OFFSET\" \"0\" \"PRIM_TYPE\" w)"
  (let ((f (adreno-field-spec (adreno-reg-spec reg domain) field)))
    `(bit-field ,word ,(second f) ,(1+ (- (third f) (second f))))))

(defmacro adreno-enum-value (enum value)
  (adreno-enum-value-of enum value))

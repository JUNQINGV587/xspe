;;;; rdnaxl.lisp - the generated run-time translator of a shader ISA onto RDNA dwords, for ROCm: fetch, decode, plans, kernel.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The ROCm host's translator, generated as SPIR-V's is (spvxl.lisp) from
;;;; the ISA's description and the host's table by the core both share
;;;; (gpuxl.lisp: the plans as a step table, the guard, each instruction's
;;;; emitter), and lowered to C with the rest of a build:
;;;;
;;;;   (define-rdna-translator sm53rx :isa isa.sm53::sm53
;;;;     :decode isa.sm53::sm53-decode :guard isa.sm53::sm53-guard
;;;;     :skip isa.sm53::sm53-sched-p :ends (isa.sm53::exit)
;;;;     :arrays ((isa.sm53:*sm53-cb* :bank-words 16384))
;;;;     :names (...))
;;;;
;;;; At build time the macro takes, for each instruction of NAMES, the
;;;; variants the generic front and the cover give on :rdna-scalar
;;;; (rdna.lisp; GUEST-SEARCH, proved by isel_sm53rdna) and the plan of the
;;;; ISA's guard. It makes, named from NAME:
;;;;
;;;;   NAME-XL                the translator's state (MAKE-NAME-XL): the program's words (NAME-CODE), the
;;;;                          kernel's dwords (NAME-OUT), the registers it used (NAME-VGPRS, NAME-SGPRS:
;;;;                          one past the highest, for the code object's descriptor), why it failed
;;;;   (NAME-translate x n)   words 0 .. N - 1 of NAME-CODE -> the kernel's dword count in NAME-OUT, 0 when
;;;;                          it was refused (NAME-WHY, NAME-FAIL-PC, NAME-FAIL-OP say why)
;;;;
;;;; Every instruction is written by ISA.RDNA's encoder: at build time, as
;;;; the dwords of each form with its register fields zero, which the
;;;; generated code fills (the fields' places from the decoder's tables). No
;;;; assembler is in the path, and none of the encoder is in the lowered C.
;;;;
;;;; The kernel is the harness of tests/isel/hsarun.c (as SPIR-V's HARNESS 1
;;;; is gpurun.c's): its arguments are the pointers to the storage buffer
;;;; and the banks 0 and 1 (s[0:1] points at them; s2 is the workgroup, v0
;;;; the invocation in it, 64 a workgroup). Invocation g's 256 words: words
;;;; 0 .. 127 are loaded into v1 .. v128 (the guest's registers 0 .. R - 1,
;;;; then its slots, R = 128 less the slots, as spvxl.lisp's harness lays
;;;; them), the program runs, and v1 .. v128 are stored at words 128 .. 255.
;;;;
;;;; An id (gpuxl.lisp) is an operand's 9-bit source code plus one: an SGPR
;;;; (0 .. 105: a lane mask where the step's kind is :bool, a bank's word
;;;; where it is :u32), an inline constant (128 .. 208), a VGPR (256 up).
;;;; The leaves: a constant that is an inline one is its code, another a
;;;; v_mov_b32 of a literal into a temporary, a :bool one an s_mov_b32 of 0
;;;; or -1 into a mask; (:reg F) is the register's VGPR (the file's :zero
;;;; register reads 0, its writes are dropped); (:slot S) its slot's VGPR;
;;;; a word of a declared array an s_load_dword from bank 0 or 1 (a bank
;;;; past them is refused). An operation is its tile's opcode in its VOP3
;;;; form (any source in any operand), its result a temporary: VGPRs from
;;;; v129, a compare's mask in SGPRs from s24, both free again at the next
;;;; instruction. The constant bus takes two scalar values: the masks first
;;;; (they must be SGPRs), then a 32-bit SGPR while there is room, another
;;;; moved to a VGPR. The writes are stored after every value is computed,
;;;; and a value that is another write's register is copied first, so no
;;;; write changes what another stores.
;;;;
;;;; What it does not take yet, each refused with its reason: a guard read
;;;; at run time (+GPUXL-WHY-GUARD+: a predicate of PR needs EXEC masking),
;;;; control flow (-FLOW: only an instruction of ENDS, which ends the
;;;; program), memory (-MEMORY), another register file (-FILE), a bank past
;;;; 1 (-RANGE), temporaries or dwords past the build's bounds (-ROOM), a
;;;; program with no instruction of ENDS (-OPEN), a word no encoding matches
;;;; (-ENCODING), an instruction with no plan for its fields (-PLAN).

(in-package :isel)

(defconstant +rdnaxl-vtemp0+ 129 "the first temporary VGPR (v1 .. v128 hold the guest's words)")
(defconstant +rdnaxl-stemp0+ 24 "the first temporary SGPR (s0 .. s23: the kernel's arguments and pointers)")

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(define-rdna-translator +rdnaxl-vtemp0+ +rdnaxl-stemp0+))

  (defun rdnaxl-leaf-form (name x kind arrays)
    "the form writing leaf X (of KIND) -> its id (header)"
    (flet ((s (suffix) (gpuxl-sym name suffix)))
      (cond ((not (member kind '(:u32 :bool))) `(,(s "FAIL") x ,+gpuxl-why-plan+))
            ((integerp x) `(,(s "CONST") x ,(ldb (byte 32 0) x) ,(if (eq kind :bool) 1 0)))
            ((and (consp x) (eq (car x) :reg)) `(,(s "GPR-LOAD") x (wrap 32 ,(second x))))
            ;; the end's register and the next pc are no variables: a value read from them is control flow
            ((and (consp x) (eq (car x) :slot) (not (gpuxl-slot-p (second x)))) `(,(s "FAIL") x ,+gpuxl-why-flow+))
            ((and (consp x) (eq (car x) :slot)) `(,(s "SLOT-LOAD") x ,(gpuxl-slot-index name (second x))))
            ((and (consp x) (eq (car x) :rf)) `(,(s "FAIL") x ,+gpuxl-why-file+))
            ((gpuxl-array-word-p x)
             (let ((k (position (second x) arrays :key #'car)))
               (unless k (error "define-rdna-translator ~S: the array ~S is not declared (:arrays)" name (second x)))
               `(,(s "ARRAY-LOAD") x ,k (wrap 32 ,(third x)))))
            (t `(,(s "CONST") x (wrap 32 ,x) ,(if (eq kind :bool) 1 0))))))

  (defun rdnaxl-emitter ()
    "what the generated core (gpuxl.lisp) takes from this host: a leaf's form; each emitter starts with the
     kernel's dwords bound"
    (list :leaf-form #'rdnaxl-leaf-form
          :bind (lambda (name) `((out (,(gpuxl-sym name "OUT") x))))
          :declare nil
          :bound '(out)
          :begin (lambda (name) (declare (ignore name)) nil)))

  (defun rdnaxl-word (name &rest fields)
    "instruction NAME's dwords with FIELDS, by the encoder -> (lo hi) or (lo)"
    (multiple-value-bind (w n) (apply #'isa.rdna::rdna-encode name fields)
      (loop for i below n collect (ldb (byte 32 (* 32 i)) w))))

  (defun rdnaxl-field (name field)
    "-> (dword lsb width): where FIELD of instruction NAME's family is, in which of its dwords"
    (let* ((e (or (assoc name (isa.rdna:rdna-encodings) :test #'string-equal)
                  (error "define-rdna-translator: no RDNA instruction ~A in the opcode table" name)))
           (f (isa.rdna::rdna-field-spec (second e) field)))
      (list (floor (second f) 32) (mod (second f) 32) (third f))))

  (defun rdnaxl-put-field (word spec value)
    "the forms of WORD's dwords (lo hi) with the form VALUE in the field SPEC (dword lsb width)"
    (destructuring-bind (d lsb width) spec
      (if (= d 0)
          (list `(logior ,(first word) (ash (ldb (byte ,width 0) ,value) ,lsb)) (second word))
          (list (first word) `(logior ,(second word) (ash (ldb (byte ,width 0) ,value) ,lsb))))))

  (defun rdnaxl-vop3-base (op nargs)
    "tile OP's VOP3 form with its destination and its NARGS sources zero -> (lo hi); a source it does not
     read stays the inline constant 0, as the encoder leaves it"
    (multiple-value-bind (w n)
        (apply #'isa.rdna::rdna-encode-vop3 (intern (string-upcase op) :isa.rdna) :vdst 0
               (loop for k in '(:src0 :src1 :src2) repeat nargs append (list k 0)))
      (unless (= n 2) (error "define-rdna-translator: the VOP3 form of ~A is ~D dwords" op n))
      (list (ldb (byte 32 0) w) (ldb (byte 32 32) w))))

  (defun rdnaxl-op-form (name key)
    "the form writing operation KEY (op kind nargs), a tile of :rdna-scalar, on the ids A B C"
    (destructuring-bind (op kind nargs) key
      (let ((tile (find op (rdna-tiles) :key (lambda (tl) (getf tl :op)) :test #'equal)))
        (if (or (null tile) (> nargs 3) (/= nargs (length (getf tile :okinds))))
            `(,(gpuxl-sym name "FAIL") x ,+gpuxl-why-plan+)
            (destructuring-bind (lo hi) (rdnaxl-vop3-base op nargs)
              `(,(gpuxl-sym name "VALU") x ,lo ,hi ,(if (eq kind :bool) 1 0) ,nargs
                ;; bit k: source k is a lane mask
                ,(loop for k from 0 for ok in (getf tile :okinds) sum (if (eq ok :bool) (ash 1 k) 0))
                ,@(subseq '(a b c) 0 nargs) ,@(make-list (- 3 nargs) :initial-element 0))))))))

;;; ---- the macro ---------------------------------------------------------------------------------------

(defmacro define-rdna-translator (name &key isa (host :rdna-scalar) names decode guard skip ends arrays
                                            (code-words 4096) (out-words 16384))
  "the run-time translator NAME of ISA's programs onto RDNA dwords (see the header)"
  (let* ((host-table (isel-host host))
         (tilings (guest-search isa host-table :names names))
         (gfile (gpuxl-gpr-file isa))
         (gcount (core::rf-count gfile))
         (gzero (core::rf-zero gfile))
         (end (gpuxl-end-slot isa))
         (*gpuxl-arrays* arrays)
         (*gpuxl-io* nil)
         (*gpuxl-emitter* (rdnaxl-emitter))
         (*gpuxl-slots* (remove-if (lambda (s) (or (eq (car s) 'npc) (and end (eq (car s) end)))) (guest-slots isa)))
         (nslots (length *gpuxl-slots*))
         (hregs (- 128 nslots))
         (bytes (getf (find-control isa nil) :insn-bytes))
         (guard-plan (and guard (gpuxl-guard-plan isa host-table guard)))
         (end-indexes (mapcar (lambda (n) (insn-index (find-insn isa n))) ends))
         (*gpuxl-rows* nil) (*gpuxl-ops* nil) (*gpuxl-max-steps* 1) (*gpuxl-max-tests* 1)
         (fns nil) (cases nil))
    (unless (<= 1 hregs) (error "define-rdna-translator ~S: ~D slots leave no register word" name nslots))
    (dolist (x tilings)
      (let* ((insn (find-insn isa (car x))) (variants (cdr x)))
        (unless (member (insn-index insn) end-indexes)
          (if (null variants)
              (push `(,(insn-index insn) (,(gpuxl-sym name "FAIL") x ,+gpuxl-why-plan+)) cases)
              (let ((f (gpuxl-sym name (format nil "I~D" (insn-index insn)))))
                (push (gpuxl-insn-emitter name f insn variants end 'npc arrays +gpuxl-why-plan+) fns)
                (push `(,(insn-index insn) (,f x word pc)) cases))))))
    (flet ((s (suffix) (gpuxl-sym name suffix))
           (puts (words) (mapcar (lambda (d) `(,(gpuxl-sym name "PUT") x ,d)) words)))
      (let* ((guard-fns (gpuxl-guard-forms name guard-plan arrays))
             (rows (reverse *gpuxl-rows*))
             (table (or (loop for r in rows append r) (list 0 0 0 0 0 0 0)))
             (ops (reverse *gpuxl-ops*))
             (nmax *gpuxl-max-steps*) (tmax *gpuxl-max-tests*)
             (tab (s "*STEPS*"))
             (v3 (mapcar (lambda (f) (rdnaxl-field 'isa.rdna::v_fma_f32 f))
                         '(isa.rdna::vdst isa.rdna::src0 isa.rdna::src1 isa.rdna::src2)))
             (mov (rdnaxl-word 'isa.rdna::v_mov_b32))
             (mov-vdst (rdnaxl-field 'isa.rdna::v_mov_b32 'isa.rdna::vdst))
             (mov-src (rdnaxl-field 'isa.rdna::v_mov_b32 'isa.rdna::src0))
             (smov (rdnaxl-word 'isa.rdna::s_mov_b32))
             (smov-sdst (rdnaxl-field 'isa.rdna::s_mov_b32 'isa.rdna::sdst))
             (smov-src (rdnaxl-field 'isa.rdna::s_mov_b32 'isa.rdna::ssrc0))
             (sload (rdnaxl-word 'isa.rdna::s_load_dword :soffset isa.rdna:+src-null+))
             (sload-sdata (rdnaxl-field 'isa.rdna::s_load_dword 'isa.rdna::sdata))
             (sload-sbase (rdnaxl-field 'isa.rdna::s_load_dword 'isa.rdna::sbase))
             (sload-offset (rdnaxl-field 'isa.rdna::s_load_dword 'isa.rdna::offset))
             (waitcnt (rdnaxl-word 'isa.rdna::s_waitcnt :simm16 0))
             (gload (rdnaxl-word 'isa.rdna::global_load_dword :addr 0 :saddr 4))
             (gload-vdst (rdnaxl-field 'isa.rdna::global_load_dword 'isa.rdna::vdst))
             (gload-offset (rdnaxl-field 'isa.rdna::global_load_dword 'isa.rdna::offset))
             (gstore (rdnaxl-word 'isa.rdna::global_store_dword :addr 0 :saddr 4))
             (gstore-data (rdnaxl-field 'isa.rdna::global_store_dword 'isa.rdna::data))
             (gstore-offset (rdnaxl-field 'isa.rdna::global_store_dword 'isa.rdna::offset))
             (begin (append (rdnaxl-word 'isa.rdna::s_load_dwordx4 :sdata 4 :sbase 0 :offset 0 :soffset isa.rdna:+src-null+)
                            (rdnaxl-word 'isa.rdna::s_load_dwordx2 :sdata 8 :sbase 0 :offset 16
                                                                 :soffset isa.rdna:+src-null+)
                            (rdnaxl-word 'isa.rdna::s_lshl_b32 :sdst 10 :ssrc0 2 :ssrc1 (isa.rdna::rdna-inline-operand 6))
                            (rdnaxl-word 'isa.rdna::v_add_nc_u32 :vdst 1 :src0 10 :vsrc1 0)
                            (rdnaxl-word 'isa.rdna::v_lshlrev_b32 :vdst 0 :src0 (isa.rdna::rdna-inline-operand 10) :vsrc1 1)
                            waitcnt))
             (endpgm (rdnaxl-word 'isa.rdna::s_endpgm))
             (bank-words (mapcar (lambda (a) (or (getf (cdr a) :bank-words)
                                                 (error "define-rdna-translator ~S: the array ~S has no :bank-words" name (car a))))
                                 arrays)))
        `(progn
           (defstruct (,(s "XL") (:conc-name ,(s "")))
             (out (make-array ,out-words :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (,out-words)))
             (count 0 :type u32)
             (code (make-array ,code-words :element-type '(unsigned-byte 64) :initial-element 0)
              :type (simple-array (unsigned-byte 64) (,code-words)))
             (why 0 :type u8) (fail-pc 0 :type u32) (fail-op -1 :type s32)
             ;; the word and the instruction being translated
             (pc 0 :type u32) (op -1 :type s32)
             ;; the next temporary VGPR and SGPR of the instruction; one past the highest the kernel uses
             (vnext ,+rdnaxl-vtemp0+ :type u32) (snext ,+rdnaxl-stemp0+ :type u32)
             (vgprs ,+rdnaxl-vtemp0+ :type u32) (sgprs ,+rdnaxl-stemp0+ :type u32)
             ;; the instruction's writes, stored after its values: each one's VGPR and its value's id
             (npend 0 :type u32)
             (pend-dst (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (16)))
             (pend-src (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (16)))
             ;; a block's steps: each one's id, if it is live; its static tests' values
             (ids (make-array ,nmax :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (,nmax)))
             (live (make-array ,nmax :element-type '(unsigned-byte 8) :initial-element 0)
              :type (simple-array (unsigned-byte 8) (,nmax)))
             (tv (make-array ,tmax :element-type '(unsigned-byte 8) :initial-element 0)
              :type (simple-array (unsigned-byte 8) (,tmax))))

           ;; the step table: seven words a row (GPUXL-ROW)
           (declaim (type (simple-array (unsigned-byte 32) (,(length table))) ,tab))
           (defparameter ,tab
             (make-array ,(length table) :element-type '(unsigned-byte 32) :initial-contents ',table))

           ,(gpuxl-fail-form name)

           (defun ,(s "PUT") (x dword)
             "append a dword of the kernel"
             (declare (type ,(s "XL") x) (type u32 dword))
             (if (>= (,(s "COUNT") x) ,out-words)
                 (,(s "FAIL") x ,+gpuxl-why-room+)
                 (progn (setf (aref (,(s "OUT") x) (,(s "COUNT") x)) dword
                              (,(s "COUNT") x) (+ (,(s "COUNT") x) 1))
                        0)))

           (defun ,(s "VTEMP") (x)
             "a temporary VGPR's number; 0 (v0, no temporary) when they ran out, refused"
             (declare (type ,(s "XL") x))
             (let ((v (,(s "VNEXT") x)))
               (declare (type u32 v))
               (if (> v 255)
                   (,(s "FAIL") x ,+gpuxl-why-room+)
                   (progn (setf (,(s "VNEXT") x) (+ v 1) (,(s "VGPRS") x) (max (,(s "VGPRS") x) (+ v 1)))
                          v))))

           (defun ,(s "STEMP") (x)
             "a temporary SGPR's number; 0 when they ran out, refused"
             (declare (type ,(s "XL") x))
             (let ((r (,(s "SNEXT") x)))
               (declare (type u32 r))
               (if (> r 105)
                   (,(s "FAIL") x ,+gpuxl-why-room+)
                   (progn (setf (,(s "SNEXT") x) (+ r 1) (,(s "SGPRS") x) (max (,(s "SGPRS") x) (+ r 1)))
                          r))))

           (defun ,(s "MOV") (x vdst code)
             "v_mov_b32 of the 9-bit source CODE into the VGPR VDST"
             (declare (type ,(s "XL") x) (type u32 vdst code))
             (,(s "PUT") x ,(first (rdnaxl-put-field (rdnaxl-put-field mov mov-vdst 'vdst) mov-src 'code)))
             0)

           (defun ,(s "MOV-LITERAL") (x vdst value)
             "v_mov_b32 of the literal VALUE into the VGPR VDST"
             (declare (type ,(s "XL") x) (type u32 vdst value))
             (,(s "PUT") x ,(first (rdnaxl-put-field (rdnaxl-put-field mov mov-vdst 'vdst) mov-src isa.rdna:+src-literal+)))
             (,(s "PUT") x value)
             0)

           (defun ,(s "INLINE") (value)
             "the inline constant's source code of the 32-bit VALUE (0 .. 64; -1 .. -16), 0 when it has none"
             (declare (type u32 value))
             (cond ((<= value 64) (+ ,isa.rdna:+src-zero+ value))
                   ((>= value #xFFFFFFF0) (+ 193 (- #xFFFFFFFF value)))
                   (t 0)))

           (defun ,(s "CONST") (x value bool)
             "the id of the constant VALUE: BOOL 1 a lane mask of 0 or -1 in a temporary SGPR; else its inline
              code, or a temporary VGPR holding its literal"
             (declare (type ,(s "XL") x) (type u32 value) (type u1 bool))
             (if (= bool 1)
                 (let ((r (,(s "STEMP") x)))
                   (declare (type u32 r))
                   (,(s "PUT") x ,(first (rdnaxl-put-field (rdnaxl-put-field smov smov-sdst 'r) smov-src
                                                           `(if (= value 0) ,isa.rdna:+src-zero+ 193))))
                   (+ r 1))
                 (let ((k (,(s "INLINE") value)))
                   (declare (type u32 k))
                   (if (/= k 0)
                       (+ k 1)
                       (let ((v (,(s "VTEMP") x)))
                         (declare (type u32 v))
                         (,(s "MOV-LITERAL") x v value)
                         (+ ,isa.rdna:+src-vgpr0+ v 1))))))

           (defun ,(s "GPR-LOAD") (x r)
             (declare (type ,(s "XL") x) (type u32 r))
             (cond ,@(and gzero `(((= r ,gzero) ,(+ isa.rdna:+src-zero+ 1))))
                   ((>= r ,(min gcount hregs)) (,(s "FAIL") x ,+gpuxl-why-file+))
                   (t (+ ,isa.rdna:+src-vgpr0+ r 2))))

           (defun ,(s "SLOT-LOAD") (x k)
             (declare (type ,(s "XL") x) (type u32 k) (ignorable x))
             (+ ,isa.rdna:+src-vgpr0+ ,hregs k 2))

           (defun ,(s "ARRAY-LOAD") (x a i)
             "word I of declared array A: an s_load_dword from its bank's pointer (bank 0 s[6:7], bank 1
              s[8:9]) into a temporary SGPR, waited for"
             (declare (type ,(s "XL") x) (type u32 a i))
             (let ((bank-words (case a ,@(loop for bw in bank-words for k from 0 collect `(,k ,bw)) (otherwise 0))))
               (declare (type u32 bank-words))
               (if (= bank-words 0)
                   (,(s "FAIL") x ,+gpuxl-why-range+)
                   (let ((bank (floor i bank-words)) (w (mod i bank-words)))
                     (declare (type u32 bank w))
                     (if (or (> bank 1) (>= (* 4 w) ,(ash 1 (third sload-offset))))
                         (,(s "FAIL") x ,+gpuxl-why-range+)
                         (let ((r (,(s "STEMP") x)))
                           (declare (type u32 r))
                           ,@(puts (rdnaxl-put-field (rdnaxl-put-field (rdnaxl-put-field sload sload-sdata 'r)
                                                                       sload-sbase '(+ 3 bank))
                                                     sload-offset '(* 4 w)))
                           (,(s "PUT") x ,(first waitcnt))
                           (+ r 1)))))))

           (defun ,(s "PEND") (x vdst v)
             (declare (type ,(s "XL") x) (type u32 vdst v))
             (let ((n (,(s "NPEND") x)))
               (declare (type u32 n))
               (if (>= n 16)
                   (,(s "FAIL") x ,+gpuxl-why-room+)
                   (progn (setf (aref (,(s "PEND-DST") x) n) vdst (aref (,(s "PEND-SRC") x) n) v
                                (,(s "NPEND") x) (+ n 1))
                          0))))

           (defun ,(s "GPR-STORE") (x r v)
             "register R takes the value of id V, after the instruction's values (NAME-COMMIT)"
             (declare (type ,(s "XL") x) (type u32 r v))
             (cond ,@(and gzero `(((= r ,gzero) 0)))
                   ((>= r ,(min gcount hregs)) (,(s "FAIL") x ,+gpuxl-why-file+))
                   (t (,(s "PEND") x (+ r 1) v))))

           (defun ,(s "SLOT-STORE") (x k v)
             (declare (type ,(s "XL") x) (type u32 k v))
             (,(s "PEND") x (+ ,hregs k 1) v))

           (defun ,(s "OUT-STORE") (x i v)
             (declare (type ,(s "XL") x) (type u32 i v) (ignorable i v))
             (,(s "FAIL") x ,+gpuxl-why-file+))

           (defun ,(s "COMMIT") (x)
             "the instruction's writes: a value that is the register of another write is copied to a temporary
              first, then each register takes its value"
             (declare (type ,(s "XL") x))
             (let ((n (,(s "NPEND") x)))
               (declare (type u32 n))
               (dotimes (i n)
                 (let ((src (aref (,(s "PEND-SRC") x) i)) (clash 0))
                   (declare (type u32 src clash))
                   (dotimes (j n)
                     (when (and (/= j i) (= (+ ,isa.rdna:+src-vgpr0+ (aref (,(s "PEND-DST") x) j) 1) src))
                       (setq clash 1)))
                   (when (= clash 1)
                     (let ((v (,(s "VTEMP") x)))
                       (declare (type u32 v))
                       (,(s "MOV") x v (- src 1))
                       (setf (aref (,(s "PEND-SRC") x) i) (+ ,isa.rdna:+src-vgpr0+ v 1))))))
               (dotimes (i n)
                 (,(s "MOV") x (aref (,(s "PEND-DST") x) i) (- (aref (,(s "PEND-SRC") x) i) 1)))
               (setf (,(s "NPEND") x) 0))
             nil)

           (defun ,(s "VALU") (x lo hi bool nargs masks a b c)
             "the VOP3 form LO HI on the ids A B C (NARGS of them; bit k of MASKS: source k is a lane mask)
              -> the id of its result, a temporary VGPR, or SGPR when BOOL is 1 (a compare's mask)"
             (declare (type ,(s "XL") x) (type u32 lo hi nargs masks a b c) (type u1 bool))
             (let ((scalars (logcount masks)) (s0 a) (s1 b) (s2 c))
               (declare (type u32 scalars s0 s1 s2))
               (if (or (and (>= nargs 1) (= a 0)) (and (>= nargs 2) (= b 0)) (and (>= nargs 3) (= c 0)))
                   (,(s "FAIL") x ,+gpuxl-why-plan+)
                   (progn
                     ;; the constant bus: a 32-bit value in an SGPR is the second scalar value at most, else a VGPR's
                     ,@(loop for k from 0 for var in '(s0 s1 s2)
                             collect `(when (and (> nargs ,k) (= (ldb (byte 1 ,k) masks) 0) (<= ,var ,isa.rdna:+src-zero+))
                                        (if (< scalars 2)
                                            (setq scalars (+ scalars 1))
                                            (let ((v (,(s "VTEMP") x)))
                                              (declare (type u32 v))
                                              (,(s "MOV") x v (- ,var 1))
                                              (setq ,var (+ ,isa.rdna:+src-vgpr0+ v 1))))))
                     (if (> scalars 2)
                         (,(s "FAIL") x ,+gpuxl-why-room+)
                         (let ((d (if (= bool 1) (,(s "STEMP") x) (,(s "VTEMP") x))))
                           (declare (type u32 d))
                           (,(s "PUT") x (logior lo (ash (ldb (byte ,(third (first v3)) 0) d) ,(second (first v3)))))
                           (,(s "PUT") x (logior hi
                                                 (if (>= nargs 1) (ash (- s0 1) ,(second (second v3))) 0)
                                                 (if (>= nargs 2) (ash (- s1 1) ,(second (third v3))) 0)
                                                 (if (>= nargs 3) (ash (- s2 1) ,(second (fourth v3))) 0)))
                           (if (= bool 1) (+ d 1) (+ ,isa.rdna:+src-vgpr0+ d 1))))))))

           (defun ,(s "STEP-OP") (x k a b c d e f)
             "operation K of the step table on the ids A .. F -> its id"
             (declare (type ,(s "XL") x) (type u32 k a b c d e f) (ignorable a b c d e f))
             (case k
               ,@(loop for key in ops for k from 0 collect `(,k ,(rdnaxl-op-form name key)))
               (otherwise 0)))

           ,@(gpuxl-run-forms name tab)

           ,@guard-fns

           ,@(reverse fns)

           (defun ,(s "DISPATCH") (x index word pc)
             (declare (type ,(s "XL") x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc))
             (case index
               ,@(reverse cases)
               (otherwise (,(s "FAIL") x ,+gpuxl-why-plan+) 0)))

           (defun ,(s "INSN") (x index word pc)
             "data instruction INDEX (WORD at byte address PC): its guard must hold whatever the state"
             (declare (type ,(s "XL") x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc))
             (let ((g (,(s "GUARD-STATIC") word)))
               (declare (type s64 g))
               (setf (,(s "VNEXT") x) ,+rdnaxl-vtemp0+ (,(s "SNEXT") x) ,+rdnaxl-stemp0+ (,(s "NPEND") x) 0)
               ;; a guard the fields do not decide (-1 read at run time, -2 with no plan on this host) is refused
               (cond ((= g 0) 0)
                     ((/= g 1) (,(s "FAIL") x ,+gpuxl-why-guard+))
                     (t (,(s "DISPATCH") x index word pc)
                        (when (= (,(s "WHY") x) 0) (,(s "COMMIT") x))
                        0))))

           (defun ,(s "HARNESS-BEGIN") (x)
             "the kernel's start: the pointers, v0 the invocation's byte offset, words 0 .. 127 into v1 .. v128"
             (declare (type ,(s "XL") x))
             ,@(puts begin)
             (dotimes (r 128)
               ,@(puts (rdnaxl-put-field (rdnaxl-put-field gload gload-vdst '(+ r 1)) gload-offset '(* 4 r))))
             (,(s "PUT") x ,(first waitcnt))
             nil)

           (defun ,(s "HARNESS-END") (x)
             "the kernel's end: v1 .. v128 stored at words 128 .. 255, s_endpgm"
             (declare (type ,(s "XL") x))
             (dotimes (r 128)
               ,@(puts (rdnaxl-put-field (rdnaxl-put-field gstore gstore-data '(+ r 1)) gstore-offset '(+ 512 (* 4 r)))))
             (,(s "PUT") x ,(first endpgm))
             nil)

           (defun ,(s "TRANSLATE") (x n)
             "words 0 .. N - 1 of NAME-CODE as the harness kernel -> its dword count in NAME-OUT, 0 when it
              was refused"
             (declare (type ,(s "XL") x) (type u32 n))
             (setf (,(s "COUNT") x) 0 (,(s "WHY") x) 0 (,(s "FAIL-PC") x) 0 (,(s "FAIL-OP") x) -1
                   (,(s "PC") x) 0 (,(s "OP") x) -1
                   (,(s "VGPRS") x) ,+rdnaxl-vtemp0+ (,(s "SGPRS") x) ,+rdnaxl-stemp0+)
             (,(s "HARNESS-BEGIN") x)
             (let ((ended 0))
               (declare (type u1 ended))
               (dotimes (i (min n ,code-words))
                 (when (and (= ended 0) (= (,(s "WHY") x) 0))
                   (let ((pc (* i ,bytes)))
                     (declare (type u64 pc))
                     (setf (,(s "PC") x) i (,(s "OP") x) -1)
                     ,(let ((body `(let* ((word (aref (,(s "CODE") x) i)) (index (,decode word)))
                                     (declare (type (unsigned-byte 64) word) (type s32 index))
                                     (setf (,(s "OP") x) index)
                                     (cond ((< index 0) (,(s "FAIL") x ,+gpuxl-why-encoding+))
                                           ((or ,@(mapcar (lambda (e) `(= index ,e)) end-indexes))
                                            ;; the end must hold whatever the state, as any instruction here
                                            (let ((g (,(s "GUARD-STATIC") word)))
                                              (declare (type s64 g))
                                              (cond ((= g 1) (setq ended 1) 0)
                                                    ((= g 0) 0)
                                                    (t (,(s "FAIL") x ,+gpuxl-why-guard+)))))
                                           (t (,(s "INSN") x index word pc))))))
                        (if skip `(unless (= (,skip pc 0) 1) ,body) body)))))
               (when (and (= ended 0) (= (,(s "WHY") x) 0)) (,(s "FAIL") x ,+gpuxl-why-open+))
               (when (= (,(s "WHY") x) 0) (,(s "HARNESS-END") x))
               (when (/= (,(s "WHY") x) 0) (setf (,(s "COUNT") x) 0))
               (,(s "COUNT") x))))))))

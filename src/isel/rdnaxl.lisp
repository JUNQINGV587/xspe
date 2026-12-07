;;;; rdnaxl.lisp - the generated run-time translator of a shader ISA onto RDNA dwords, for ROCm: fetch, decode, plans, guards, flow, kernel.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The ROCm host's translator, generated as SPIR-V's is (spvxl.lisp) from
;;;; the ISA's description and the host's table by the core both share
;;;; (gpuxl.lisp: the plans as a step table, the guard, each instruction's
;;;; emitter), and lowered to C with the rest of a build:
;;;;
;;;;   (define-rdna-translator sm53rx :isa isa.sm53::sm53
;;;;     :decode isa.sm53::sm53-decode :guard isa.sm53::sm53-guard
;;;;     :skip isa.sm53::sm53-sched-p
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
;;;; Guards. A guard the fields decide (PT) is no code: the instruction is
;;;; written or dropped. One read at run time (a predicate of PR) is written
;;;; as its plan's value, a v_cmp_ne_u32 makes its lanes a mask, and
;;;; s_and_saveexec_b32 narrows EXEC to them around the instruction (s22
;;;; keeps EXEC; every write of the instruction is a VALU operation, which
;;;; EXEC masks, and its scalar loads change nothing a lane keeps).
;;;;
;;;; Control flow. The walk and the blocks are the ones every GPU host's
;;;; translator shares (gpuxlf.lisp: the summaries, the static control
;;;; stack, BRX's targets). A program that is one block ending in an
;;;; unconditional end is written as it is. Any other runs as sweeps: v129
;;;; holds each lane's block (the temporaries then start at v130), a sweep
;;;; writes every block in order under EXEC narrowed to the lanes at it (a
;;;; v_cmp_eq_u32 and s_and_saveexec_b32, s20 keeping EXEC, an
;;;; s_cbranch_execz past a block no lane is at), each block's end puts the
;;;; lane's next block in v129 (a goto's; a condition's v_cndmask_b32 of its
;;;; target and the block after it; a BRX's, one v_cndmask_b32 for each value
;;;; its register can hold; the end's, the block with no code), and the
;;;; sweep starts again while a lane is not at the end (s_cbranch_vccnz). A
;;;; branch forward is taken in the same sweep, one back in the next; the
;;;; lanes at one block run it together whatever path they took, so they
;;;; meet at a SYNC's target as at any block.
;;;;
;;;; What it does not take yet, each refused with its reason: a stack the
;;;; walk cannot keep as a value (+GPUXL-WHY-DYNAMIC+: two paths reach an
;;;; instruction with two stacks, or a push under a condition read at run
;;;; time; SPIR-V's fallback keeps it in variables), a guard with no plan
;;;; (-GUARD), control flow with no summary (-FLOW: KIL, JMP), a push past
;;;; the stack or a pop with no token (-CRS), a BRX whose values are not all
;;;; known (-BRX), memory (-MEMORY), another register file (-FILE), a bank
;;;; past 1 (-RANGE), temporaries or dwords past the build's bounds (-ROOM),
;;;; control that runs past the last word (-OPEN), a word no encoding
;;;; matches (-ENCODING), an instruction with no plan for its fields
;;;; (-PLAN).

(in-package :isel)

(defconstant +rdnaxl-vtemp0+ 129 "the first temporary VGPR (v1 .. v128 hold the guest's words)")
(defconstant +rdnaxl-blk+ 129 "in a sweep, the VGPR of each lane's block (the temporaries then from v130)")
(defconstant +rdnaxl-stemp0+ 24 "the first temporary SGPR (s0 .. s23: the kernel's arguments and pointers, these two)")
(defconstant +rdnaxl-block-save+ 20 "the SGPR that keeps EXEC while a sweep runs a block")
(defconstant +rdnaxl-guard-save+ 22 "the SGPR that keeps EXEC while an instruction runs under its guard")
(defconstant +rdnaxl-lit0+ 513 "first deferred 32-bit literal id (1..512 are 9-bit RDNA operand codes + 1)")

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

  (defun rdnaxl-pre-run (name hints base n index)
    "forms right before NAME-RUN: record each write's desired destination VGPR and resolve safe direct writes"
    (let ((s (lambda (suffix) (gpuxl-sym name suffix))))
      (append
       (loop for h in hints
             collect (ecase (first h)
                       (:gpr `(,(funcall s "HINT-GPR") x (wrap 32 ,(second h)) ,(funcall index (third h))))
                       (:slot `(,(funcall s "HINT-SLOT") x ,(second h) ,(funcall index (third h))))))
       (list `(,(funcall s "PREPARE-HINTS") x ,base ,n)))))

  (defun rdnaxl-emitter ()
    "what the generated core (gpuxl.lisp) takes from this host: a leaf's form; each emitter starts with the
     kernel's dwords bound; destination hints for direct VALU writes"
    (list :leaf-form #'rdnaxl-leaf-form
          :bind (lambda (name) `((out (,(gpuxl-sym name "OUT") x))))
          :declare nil
          :bound '(out)
          :begin (lambda (name)
                   `((setf (,(gpuxl-sym name "NHINTS") x) 0 (,(gpuxl-sym name "CUR-DST") x) 0)
                     (dotimes (i n) (setf (aref (,(gpuxl-sym name "DST-HINT") x) i) 0))))
          :pre-run #'rdnaxl-pre-run
          :pre-step (lambda (name) `((setf (,(gpuxl-sym name "CUR-DST") x) (aref (,(gpuxl-sym name "DST-HINT") x) i))))))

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

  (defvar *rdnaxl-tile-info* nil "cached SAT-proved compact-encoding and algebraic-reduction info per RDNA tile")

  (defun rdnaxl-tile-fmt (op)
    (second (assoc op (isa.rdna:rdna-encodings) :test #'string-equal)))

  (defun rdnaxl-equiv-p (a b vars)
    "SAT-prove integer equivalence of RDNA tile expressions A and B over 32-bit VARS"
    (eq (first (prove-same a b :fields (mapcar (lambda (v) (cons v 32)) vars))) :proved))

  (defun rdnaxl-e32-base (op fmt)
    "1-dword VOP1/VOP2/VOPC base word with register fields 0, or 0 for VOP3-only opcodes"
    (let ((sym (intern (string-upcase op) :isa.rdna)))
      (cond ((string-equal fmt 'vop1) (first (rdnaxl-word sym :vdst 0 :src0 0)))
            ((string-equal fmt 'vop2) (first (rdnaxl-word sym :vdst 0 :src0 0 :vsrc1 0)))
            ((string-equal fmt 'vopc) (first (rdnaxl-word sym :src0 0 :vsrc1 0)))
            (t 0))))

  (defun rdnaxl-tile-info-table ()
    "derive from ISA.RDNA's encoding table and tile semantics (SAT-proved):
     - native 1-dword VOP1/VOP2/VOPC encoding base
     - swapped-operand VOP2/VOPC encoding base (commutativity and reverse-operand pairs)
     - 2-operand zero-identity bits (bit 0: s0=0 -> s1, bit 1: s1=0 -> s0)
     - 3-operand s2=0 reduction to a 2-operand VOP2 tile (e.g. v_add3_u32 -> v_add_nc_u32)"
    (or *rdnaxl-tile-info*
        (let ((tiles (rdna-tiles)) (ht (make-hash-table :test 'equal)))
          (dolist (tl tiles)
            (let* ((op (getf tl :op)) (body (getf tl :body)) (okinds (getf tl :okinds))
                   (rk (getf tl :rkind)) (nargs (length okinds))
                   (fmt (rdnaxl-tile-fmt op))
                   (v3 (rdnaxl-vop3-base op nargs))
                   (fmt-code (cond ((and (string-equal fmt 'vop1) (= nargs 1)) 1)
                                   ((and (string-equal fmt 'vop2) (= nargs 2) (equal okinds '(:u32 :u32))) 2)
                                   ((and (string-equal fmt 'vop2) (= nargs 3) (equal okinds '(:u32 :u32 :bool))) 4)
                                   ((and (string-equal fmt 'vopc) (= nargs 2) (equal okinds '(:u32 :u32))) 3)
                                   (t 0)))
                   (e32 (if (/= fmt-code 0) (rdnaxl-e32-base op fmt) 0))
                   (e32-rev 0)
                   (id0 0)
                   (z2 nil))
              (when (or (= fmt-code 2) (= fmt-code 3))
                (let* ((sw (sublis '((s0 . s1) (s1 . s0)) body))
                       (rev (or (and (rdnaxl-equiv-p body sw '(s0 s1)) tl)
                                (find-if (lambda (t2)
                                           (and (eq (getf t2 :rkind) rk)
                                                (eq (rdnaxl-tile-fmt (getf t2 :op)) fmt)
                                                (equal (getf t2 :okinds) okinds)
                                                (rdnaxl-equiv-p (getf t2 :body) sw '(s0 s1))))
                                         tiles))))
                  (when rev (setq e32-rev (rdnaxl-e32-base (getf rev :op) fmt)))))
              (when (and (= nargs 2) (eq rk :u32) (equal okinds '(:u32 :u32)))
                (when (rdnaxl-equiv-p (subst 0 's0 body) 's1 '(s1)) (setq id0 (logior id0 1)))
                (when (rdnaxl-equiv-p (subst 0 's1 body) 's0 '(s0)) (setq id0 (logior id0 2))))
              (when (and (= nargs 3) (eq rk :u32) (equal okinds '(:u32 :u32 :u32)))
                (let* ((zb (subst 0 's2 body))
                       (t2 (find-if (lambda (t2)
                                      (and (eq (getf t2 :rkind) :u32)
                                           (string-equal (rdnaxl-tile-fmt (getf t2 :op)) 'vop2)
                                           (equal (getf t2 :okinds) '(:u32 :u32))
                                           (rdnaxl-equiv-p (getf t2 :body) zb '(s0 s1))))
                                    tiles)))
                  (when t2 (setq z2 (getf t2 :op)))))
              (setf (gethash op ht) (list :v3 v3 :fmt fmt-code :e32 e32 :e32-rev e32-rev :id0 id0 :z2 z2))))
          (setq *rdnaxl-tile-info* ht))))

  (defun rdnaxl-tile-info (op)
    (gethash op (rdnaxl-tile-info-table)))

  (defun rdnaxl-op-form (name key)
    "the form writing operation KEY (op kind nargs), a tile of :rdna-scalar, on the ids A B C"
    (destructuring-bind (op kind nargs) key
      (let ((tile (find op (rdna-tiles) :key (lambda (tl) (getf tl :op)) :test #'equal)))
        (if (or (null tile) (> nargs 3) (/= nargs (length (getf tile :okinds))))
            `(,(gpuxl-sym name "FAIL") x ,+gpuxl-why-plan+)
            (let* ((info (rdnaxl-tile-info op))
                   (v3 (getf info :v3))
                   (lo (first v3)) (hi (second v3))
                   (bool (if (eq kind :bool) 1 0))
                   (masks (loop for k from 0 for ok in (getf tile :okinds) sum (if (eq ok :bool) (ash 1 k) 0)))
                   (call `(,(gpuxl-sym name "VALU-ENC") x ,lo ,hi ,bool ,nargs ,masks
                           ,(getf info :fmt) ,(getf info :e32) ,(getf info :e32-rev) ,(getf info :id0)
                           ,@(subseq '(a b c) 0 nargs) ,@(make-list (- 3 nargs) :initial-element 0)))
                   (z2 (getf info :z2)))
              (if z2
                  (let* ((i2 (rdnaxl-tile-info z2)) (v2 (getf i2 :v3)))
                    `(if (= c ,(+ isa.rdna:+src-zero+ 1))
                         (,(gpuxl-sym name "VALU-ENC") x ,(first v2) ,(second v2) 0 2 0
                          ,(getf i2 :fmt) ,(getf i2 :e32) ,(getf i2 :e32-rev) ,(getf i2 :id0) a b 0)
                         ,call))
                  call)))))))

;;; ---- the macro ---------------------------------------------------------------------------------------

(defmacro define-rdna-translator (name &key isa (host :rdna-scalar) names decode guard skip arrays
                                            (code-words 4096) (out-words 16384))
  "the run-time translator NAME of ISA's programs onto RDNA dwords (see the header)"
  (unless skip (error "define-rdna-translator ~S: no :skip (the ISA's words that are no instruction)" name))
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
         (*gpuxl-rows* nil) (*gpuxl-ops* nil) (*gpuxl-max-steps* 1) (*gpuxl-max-tests* 1)
         (fns nil) (cases nil))
    (unless (<= 1 hregs) (error "define-rdna-translator ~S: ~D slots leave no register word" name nslots))
    (multiple-value-bind (flow-forms flow)
        (gpuxlf-forms name isa host-table tilings arrays skip decode bytes gzero)
    ;; each data instruction's emitter; a flow instruction is the sweep's (NAME-TERM), not its variants'
    (dolist (x (remove-if (lambda (x) (member (insn-index (find-insn isa (car x))) flow)) tilings))
      (let* ((insn (find-insn isa (car x))) (variants (cdr x)))
        (if (null variants)
            (push `(,(insn-index insn) (,(gpuxl-sym name "FAIL") x ,+gpuxl-why-plan+)) cases)
            (let ((f (gpuxl-sym name (format nil "I~D" (insn-index insn)))))
              (push (gpuxl-insn-emitter name f insn variants end 'npc arrays +gpuxl-why-plan+) fns)
              (push `(,(insn-index insn) (,f x word pc)) cases)))))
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
             (v1 (mapcar (lambda (f) (rdnaxl-field 'isa.rdna::v_not_b32 f))
                         '(isa.rdna::vdst isa.rdna::src0)))
             (v2 (mapcar (lambda (f) (rdnaxl-field 'isa.rdna::v_add_nc_u32 f))
                         '(isa.rdna::vdst isa.rdna::src0 isa.rdna::vsrc1)))
             (vc (mapcar (lambda (f) (rdnaxl-field 'isa.rdna::v_cmp_ne_u32 f))
                         '(isa.rdna::src0 isa.rdna::vsrc1)))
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
             ;; GFX10 S_WAITCNT simm16 [RDNA2ISA] 12.6.5: vmcnt[3:0]=3:0, expcnt=6:4, lgkmcnt=13:8, vmcnt[5:4]=15:14
             (wait-vm0 (rdnaxl-word 'isa.rdna::s_waitcnt :simm16 #x3F70))
             (wait-lgkm-base (rdnaxl-word 'isa.rdna::s_waitcnt :simm16 #xC07F))
             (wait-vscnt0 (rdnaxl-word 'isa.rdna::s_waitcnt_vscnt :sdst isa.rdna:+src-null+ :simm16 0))
             (gload4 (rdnaxl-word 'isa.rdna::global_load_dwordx4 :addr 0 :saddr 4))
             (gload4-vdst (rdnaxl-field 'isa.rdna::global_load_dwordx4 'isa.rdna::vdst))
             (gload4-offset (rdnaxl-field 'isa.rdna::global_load_dwordx4 'isa.rdna::offset))
             (gstore4 (rdnaxl-word 'isa.rdna::global_store_dwordx4 :addr 0 :saddr 4))
             (gstore4-data (rdnaxl-field 'isa.rdna::global_store_dwordx4 'isa.rdna::data))
             (gstore4-offset (rdnaxl-field 'isa.rdna::global_store_dwordx4 'isa.rdna::offset))
             (begin (append (rdnaxl-word 'isa.rdna::s_load_dwordx4 :sdata 4 :sbase 0 :offset 0 :soffset isa.rdna:+src-null+)
                            (rdnaxl-word 'isa.rdna::s_load_dwordx2 :sdata 8 :sbase 0 :offset 16
                                                                 :soffset isa.rdna:+src-null+)
                            (rdnaxl-word 'isa.rdna::s_lshl_b32 :sdst 10 :ssrc0 2 :ssrc1 (isa.rdna::rdna-inline-operand 6))
                            (rdnaxl-word 'isa.rdna::v_add_nc_u32 :vdst 1 :src0 10 :vsrc1 0)
                            (rdnaxl-word 'isa.rdna::v_lshlrev_b32 :vdst 0 :src0 (isa.rdna::rdna-inline-operand 10) :vsrc1 1)
                            wait-lgkm-base))
             (endpgm (rdnaxl-word 'isa.rdna::s_endpgm))
             ;; the masks: a lane's compare (VOPC / VOP3), v_cndmask_b32 (VOP2 / VOP3), EXEC saved and narrowed
             (i-cmp-ne (rdnaxl-tile-info "v_cmp_ne_u32"))
             (i-cmp-eq (rdnaxl-tile-info "v_cmp_eq_u32"))
             (i-cmp-gt (rdnaxl-tile-info "v_cmp_gt_u32"))
             (i-cnd (rdnaxl-tile-info "v_cndmask_b32"))
             (cmp-ne (getf i-cmp-ne :v3)) (cmp-eq (getf i-cmp-eq :v3))
             (cmp-gt (getf i-cmp-gt :v3)) (cnd (getf i-cnd :v3))
             (saveexec (rdnaxl-word 'isa.rdna::s_and_saveexec_b32))
             (saveexec-sdst (rdnaxl-field 'isa.rdna::s_and_saveexec_b32 'isa.rdna::sdst))
             (saveexec-src (rdnaxl-field 'isa.rdna::s_and_saveexec_b32 'isa.rdna::ssrc0))
             (sand (rdnaxl-word 'isa.rdna::s_and_b32))
             (sand-sdst (rdnaxl-field 'isa.rdna::s_and_b32 'isa.rdna::sdst))
             (sand-src0 (rdnaxl-field 'isa.rdna::s_and_b32 'isa.rdna::ssrc0))
             (sand-src1 (rdnaxl-field 'isa.rdna::s_and_b32 'isa.rdna::ssrc1))
             (execz (rdnaxl-word 'isa.rdna::s_cbranch_execz)) (vccnz (rdnaxl-word 'isa.rdna::s_cbranch_vccnz))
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
             ;; the first temporary VGPR (v129, or v130 where v129 holds the lane's block: NAME-SWEEP); the
             ;; next temporary VGPR and SGPR of the instruction; one past the highest the kernel uses
             (vbase ,+rdnaxl-vtemp0+ :type u32)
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
              :type (simple-array (unsigned-byte 8) (,tmax)))
             ;; direct destination hints for a block's steps (0: allocate a temporary VGPR)
             (dst-hint (make-array ,nmax :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (,nmax)))
             (step-res (make-array ,nmax :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (,nmax)))
             (nhints 0 :type u32)
             (hint-step (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (16)))
             (hint-vgpr (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (16)))
             (cur-dst 0 :type u32)
             ;; deferred 32-bit literals for the current instruction (folded into VOP1/VOP2/VOPC/VOP3 or MOV)
             (lit-val (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (16)))
             (nlit 0 :type u32)
             (vcc-busy 0 :type u1)
             ;; scan mode: 0 emit, 1 whole-program live-register scan, 2 per-block SMEM load pre-scan
             (scan 0 :type u8)
             ;; compact live-register map (4-word aligned groups of the 128-word state)
             (reg-used (make-array 128 :element-type '(unsigned-byte 8) :initial-element 0)
              :type (simple-array (unsigned-byte 8) (128)))
             (grp-live (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0)
              :type (simple-array (unsigned-byte 8) (32)))
             (vmap (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (128)))
             (blk-v ,+rdnaxl-blk+ :type u32)
             ;; per-block double-buffered SMEM prefetch queue (16+16 SGPRs in s48..s79)
             (cb-bank (make-array 1024 :element-type '(unsigned-byte 8) :initial-element 0)
              :type (simple-array (unsigned-byte 8) (1024)))
             (cb-off (make-array 1024 :element-type '(unsigned-byte 32) :initial-element 0)
              :type (simple-array (unsigned-byte 32) (1024)))
             (cb-qlen 0 :type u32)
             (cb-pos 0 :type u32)
             (cb-issued 0 :type u32)
             (cb-active 0 :type u1)
             (cb-overflow 0 :type u1)
             ;; the flow's walk and blocks (gpuxlf.lisp)
             ,@(gpuxlf-slots code-words))

           ;; the step table: seven words a row (GPUXL-ROW)
           (declaim (type (simple-array (unsigned-byte 32) (,(length table))) ,tab))
           (defparameter ,tab
             (make-array ,(length table) :element-type '(unsigned-byte 32) :initial-contents ',table))

           ,(gpuxl-fail-form name)

           (defun ,(s "PUT") (x dword)
             "append a dword of the kernel (suppressed during scan passes)"
             (declare (type ,(s "XL") x) (type u32 dword))
             (cond ((/= (,(s "SCAN") x) 0) 0)
                   ((>= (,(s "COUNT") x) ,out-words) (,(s "FAIL") x ,+gpuxl-why-room+))
                   (t (setf (aref (,(s "OUT") x) (,(s "COUNT") x)) dword
                            (,(s "COUNT") x) (+ (,(s "COUNT") x) 1))
                      0)))

           (defun ,(s "VTEMP") (x)
             "a temporary VGPR's number; 0 (v0, no temporary) when they ran out, refused"
             (declare (type ,(s "XL") x))
             (let ((v (,(s "VNEXT") x)))
               (declare (type u32 v))
               (if (> v 255)
                   (,(s "FAIL") x ,+gpuxl-why-room+)
                   (progn (setf (,(s "VNEXT") x) (+ v 1))
                          (when (= (,(s "SCAN") x) 0)
                            (setf (,(s "VGPRS") x) (max (,(s "VGPRS") x) (+ v 1))))
                          v))))

           (defun ,(s "STEMP") (x)
             "a temporary SGPR's number; 0 when they ran out, refused"
             (declare (type ,(s "XL") x))
             (let ((r (,(s "SNEXT") x))
                   (lim (if (= (,(s "CB-ACTIVE") x) 1) 47 105)))
               (declare (type u32 r lim))
               (if (> r lim)
                   (,(s "FAIL") x ,+gpuxl-why-room+)
                   (progn (setf (,(s "SNEXT") x) (+ r 1))
                          (when (= (,(s "SCAN") x) 0)
                            (setf (,(s "SGPRS") x) (max (,(s "SGPRS") x) (+ r 1))))
                          r))))

           (defun ,(s "WAIT-LGKM") (x cnt)
             "s_waitcnt lgkmcnt(CNT) (CNT in 0..63)"
             (declare (type ,(s "XL") x) (type u32 cnt))
             (,(s "PUT") x (logior ,(first wait-lgkm-base) (ash (ldb (byte 6 0) cnt) 8)))
             0)

           (defun ,(s "SLOAD-EMIT") (x sdata bank w)
             "s_load_dword into SGPR SDATA from bank BANK (0: s[6:7], 1: s[8:9]) at word offset W"
             (declare (type ,(s "XL") x) (type u32 sdata bank w))
             ,@(puts (rdnaxl-put-field (rdnaxl-put-field (rdnaxl-put-field sload sload-sdata 'sdata)
                                                         sload-sbase '(+ 3 bank))
                                       sload-offset '(* 4 w)))
             (when (= (,(s "SCAN") x) 0)
               (setf (,(s "SGPRS") x) (max (,(s "SGPRS") x) (+ sdata 1))))
             0)

           (defun ,(s "CB-ISSUE-CHUNK") (x)
             "issue up to 16 prefetched s_load_dword instructions into s48..s79"
             (declare (type ,(s "XL") x))
             (let* ((start (,(s "CB-ISSUED") x))
                    (end (min (+ start 16) (,(s "CB-QLEN") x))))
               (declare (type u32 start end))
               (loop for idx from start below end
                     do (let ((sr (+ 48 (mod idx 32))))
                          (declare (type u32 sr))
                          (,(s "SLOAD-EMIT") x sr (aref (,(s "CB-BANK") x) idx) (aref (,(s "CB-OFF") x) idx))))
               (setf (,(s "CB-ISSUED") x) end))
             nil)

           (defun ,(s "ASSIGN-REGS") (x)
             "assign contiguous 4-VGPR runs to every 4-word group that has at least one used register or slot"
             (declare (type ,(s "XL") x))
             (let ((nv 1))
               (declare (type u32 nv))
               (dotimes (i 128) (setf (aref (,(s "VMAP") x) i) 0))
               (dotimes (g 32)
                 (let ((used 0))
                   (declare (type u1 used))
                   (dotimes (k 4)
                     (when (/= (aref (,(s "REG-USED") x) (+ (* 4 g) k)) 0) (setq used 1)))
                   (setf (aref (,(s "GRP-LIVE") x) g) used)
                   (when (= used 1)
                     (dotimes (k 4) (setf (aref (,(s "VMAP") x) (+ (* 4 g) k)) (+ nv k)))
                     (setq nv (+ nv 4)))))
               (setf (,(s "VBASE") x) nv (,(s "BLK-V") x) nv
                     (,(s "VNEXT") x) nv (,(s "VGPRS") x) nv))
             nil)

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

           (defun ,(s "MOV-ID") (x vdst id)
             "v_mov_b32 of operand id ID (including a deferred 32-bit literal) into the VGPR VDST"
             (declare (type ,(s "XL") x) (type u32 vdst id))
             (if (>= id ,+rdnaxl-lit0+)
                 (,(s "MOV-LITERAL") x vdst (aref (,(s "LIT-VAL") x) (- id ,+rdnaxl-lit0+)))
                 (,(s "MOV") x vdst (- id 1))))

           (defun ,(s "INLINE") (value)
             "the inline constant's source code of the 32-bit VALUE (0 .. 64; -1 .. -16), 0 when it has none"
             (declare (type u32 value))
             (cond ((<= value 64) (+ ,isa.rdna:+src-zero+ value))
                   ((>= value #xFFFFFFF0) (+ 193 (- #xFFFFFFFF value)))
                   (t 0)))

           (defun ,(s "CONST") (x value bool)
             "the id of the constant VALUE: BOOL 1 a lane mask of 0 or -1 in a temporary SGPR; else its inline
              code, or a deferred 32-bit literal id (folded inline into VALU or MOV-LITERAL)"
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
                       (let ((n (,(s "NLIT") x)) (found 0) (idx 0))
                         (declare (type u32 n idx) (type u1 found))
                         (dotimes (i n)
                           (when (and (= found 0) (= (aref (,(s "LIT-VAL") x) i) value))
                             (setq found 1 idx i)))
                         (cond ((= found 1) (+ ,+rdnaxl-lit0+ idx))
                               ((< n 16)
                                (setf (aref (,(s "LIT-VAL") x) n) value (,(s "NLIT") x) (+ n 1))
                                (+ ,+rdnaxl-lit0+ n))
                               (t (let ((v (,(s "VTEMP") x)))
                                    (declare (type u32 v))
                                    (,(s "MOV-LITERAL") x v value)
                                    (+ ,isa.rdna:+src-vgpr0+ v 1)))))))))

           (defun ,(s "GPR-LOAD") (x r)
             (declare (type ,(s "XL") x) (type u32 r))
             (cond ,@(and gzero `(((= r ,gzero) ,(+ isa.rdna:+src-zero+ 1))))
                   ((>= r ,(min gcount hregs)) (,(s "FAIL") x ,+gpuxl-why-file+))
                   ((= (,(s "SCAN") x) 1)
                    (setf (aref (,(s "REG-USED") x) r) 1)
                    (+ ,isa.rdna:+src-vgpr0+ r 2))
                   (t (+ ,isa.rdna:+src-vgpr0+ (aref (,(s "VMAP") x) r) 1))))

           (defun ,(s "SLOT-LOAD") (x k)
             (declare (type ,(s "XL") x) (type u32 k))
             (let ((idx (+ ,hregs k)))
               (declare (type u32 idx))
               (if (= (,(s "SCAN") x) 1)
                   (progn (setf (aref (,(s "REG-USED") x) idx) 1)
                          (+ ,isa.rdna:+src-vgpr0+ idx 2))
                   (+ ,isa.rdna:+src-vgpr0+ (aref (,(s "VMAP") x) idx) 1))))

           (defun ,(s "ARRAY-LOAD") (x a i)
             "word I of declared array A: double-buffered SMEM prefetch in BLOCK-CODE, else s_load_dword + lgkmcnt(0)"
             (declare (type ,(s "XL") x) (type u32 a i))
             (let ((bank-words (case a ,@(loop for bw in bank-words for k from 0 collect `(,k ,bw)) (otherwise 0))))
               (declare (type u32 bank-words))
               (if (= bank-words 0)
                   (,(s "FAIL") x ,+gpuxl-why-range+)
                   (let ((bank (floor i bank-words)) (w (mod i bank-words)))
                     (declare (type u32 bank w))
                     (cond
                       ((or (> bank 1) (>= (* 4 w) ,(ash 1 (third sload-offset))))
                        (,(s "FAIL") x ,+gpuxl-why-range+))
                       ((= (,(s "SCAN") x) 2)
                        (let ((q (,(s "CB-QLEN") x)))
                          (declare (type u32 q))
                          (if (< q 1024)
                              (setf (aref (,(s "CB-BANK") x) q) bank
                                    (aref (,(s "CB-OFF") x) q) w
                                    (,(s "CB-QLEN") x) (+ q 1))
                              (setf (,(s "CB-OVERFLOW") x) 1)))
                        (+ ,+rdnaxl-stemp0+ 1))
                       ((and (= (,(s "SCAN") x) 0) (= (,(s "CB-ACTIVE") x) 1)
                             (< (,(s "CB-POS") x) (,(s "CB-QLEN") x)))
                        (let ((pos (,(s "CB-POS") x)))
                          (declare (type u32 pos))
                          (when (= pos (,(s "CB-ISSUED") x))
                            (,(s "CB-ISSUE-CHUNK") x)
                            (,(s "WAIT-LGKM") x 0))
                          (setf (,(s "CB-POS") x) (+ pos 1))
                          (+ 48 (mod pos 32) 1)))
                       (t (let ((r (,(s "STEMP") x)))
                            (declare (type u32 r))
                            (,(s "SLOAD-EMIT") x r bank w)
                            (,(s "WAIT-LGKM") x 0)
                            (+ r 1))))))))

           (defun ,(s "PEND") (x vdst v)
             (declare (type ,(s "XL") x) (type u32 vdst v))
             (let ((n (,(s "NPEND") x)))
               (declare (type u32 n))
               (if (>= n 16)
                   (,(s "FAIL") x ,+gpuxl-why-room+)
                   (progn (setf (aref (,(s "PEND-DST") x) n) vdst (aref (,(s "PEND-SRC") x) n) v
                                (,(s "NPEND") x) (+ n 1))
                          0))))

           (defun ,(s "HINT-ADD") (x vdst step)
             (declare (type ,(s "XL") x) (type u32 vdst step))
             (let ((h (,(s "NHINTS") x)))
               (declare (type u32 h))
               (when (< h 16)
                 (setf (aref (,(s "HINT-STEP") x) h) step
                       (aref (,(s "HINT-VGPR") x) h) vdst
                       (,(s "NHINTS") x) (+ h 1))))
             nil)

           (defun ,(s "HINT-GPR") (x r step)
             (declare (type ,(s "XL") x) (type u32 r step))
             (unless (or ,@(and gzero `((= r ,gzero))) (>= r ,(min gcount hregs)))
               (if (= (,(s "SCAN") x) 1)
                   (setf (aref (,(s "REG-USED") x) r) 1)
                   (,(s "HINT-ADD") x (aref (,(s "VMAP") x) r) step)))
             nil)

           (defun ,(s "HINT-SLOT") (x k step)
             (declare (type ,(s "XL") x) (type u32 k step))
             (let ((idx (+ ,hregs k)))
               (declare (type u32 idx))
               (if (= (,(s "SCAN") x) 1)
                   (setf (aref (,(s "REG-USED") x) idx) 1)
                   (,(s "HINT-ADD") x (aref (,(s "VMAP") x) idx) step)))
             nil)

           (defun ,(s "PREPARE-HINTS") (x base n)
             "for each write hint whose resolved root is an op step, allow writing straight into its
              destination VGPR when no other write targets the same step or VGPR and no later step or
              other write reads that VGPR's old value"
             (declare (type ,(s "XL") x) (type u32 base n))
             (let ((nh (,(s "NHINTS") x)))
               (declare (type u32 nh))
               (when (> nh 0)
                 (dotimes (i n)
                   (setf (aref (,(s "STEP-RES") x) i) i)
                   (when (= (aref (,(s "LIVE") x) i) 1)
                     (let* ((w (* 7 (+ base i))) (head (aref ,tab w)) (what (ldb (byte 8 0) head))
                            (k (ldb (byte 24 8) head)))
                       (declare (type u32 w head what k))
                       (when (= what 1)
                         (let ((pick (if (= (aref (,(s "TV") x) k) 1) (aref ,tab (+ w 1)) (aref ,tab (+ w 2)))))
                           (declare (type u32 pick))
                           (unless (= pick ,+gpuxl-none+)
                             (setf (aref (,(s "STEP-RES") x) i) (aref (,(s "STEP-RES") x) pick))))))))
                 (dotimes (h nh)
                   (let* ((st (aref (,(s "STEP-RES") x) (aref (,(s "HINT-STEP") x) h)))
                          (vdst (aref (,(s "HINT-VGPR") x) h))
                          (vid (+ ,isa.rdna:+src-vgpr0+ vdst 1))
                          (w (* 7 (+ base st)))
                          (what (ldb (byte 8 0) (aref ,tab w)))
                          (ok 1))
                     (declare (type u32 st vdst vid w what) (type u1 ok))
                     (when (/= what 2) (setq ok 0))
                     (when (= ok 1)
                       (dotimes (h2 nh)
                         (when (/= h2 h)
                           (let ((st2 (aref (,(s "STEP-RES") x) (aref (,(s "HINT-STEP") x) h2)))
                                 (v2 (aref (,(s "HINT-VGPR") x) h2)))
                             (declare (type u32 st2 v2))
                             (when (or (= v2 vdst) (= st2 st)
                                       (and (= (ldb (byte 8 0) (aref ,tab (* 7 (+ base st2)))) 0)
                                            (= (aref (,(s "IDS") x) st2) vid)))
                               (setq ok 0))))))
                     (when (= ok 1)
                       (loop for j from (+ st 1) below n
                             do (when (and (= ok 1) (= (aref (,(s "LIVE") x) j) 1))
                                  (let* ((wj (* 7 (+ base j))) (whatj (ldb (byte 8 0) (aref ,tab wj))))
                                    (declare (type u32 wj whatj))
                                    (when (= whatj 2)
                                      (dotimes (a 6)
                                        (let ((arg (aref ,tab (+ wj 1 a))))
                                          (declare (type u32 arg))
                                          (unless (= arg ,+gpuxl-none+)
                                            (let ((ra (aref (,(s "STEP-RES") x) arg)))
                                              (declare (type u32 ra))
                                              (when (and (= (ldb (byte 8 0) (aref ,tab (* 7 (+ base ra)))) 0)
                                                         (= (aref (,(s "IDS") x) ra) vid))
                                                (setq ok 0)))))))))))
                     (when (= ok 1) (setf (aref (,(s "DST-HINT") x) st) vdst))))))
             nil)

           (defun ,(s "GPR-STORE") (x r v)
             "register R takes the value of id V, after the instruction's values (NAME-COMMIT); skipped when V
              is already register R's VGPR (direct write or self move)"
             (declare (type ,(s "XL") x) (type u32 r v))
             (cond ,@(and gzero `(((= r ,gzero) 0)))
                   ((>= r ,(min gcount hregs)) (,(s "FAIL") x ,+gpuxl-why-file+))
                   ((= (,(s "SCAN") x) 1) (setf (aref (,(s "REG-USED") x) r) 1) 0)
                   (t (let ((vd (aref (,(s "VMAP") x) r)))
                        (declare (type u32 vd))
                        (if (= v (+ ,isa.rdna:+src-vgpr0+ vd 1)) 0 (,(s "PEND") x vd v))))))

           (defun ,(s "SLOT-STORE") (x k v)
             (declare (type ,(s "XL") x) (type u32 k v))
             (let ((idx (+ ,hregs k)))
               (declare (type u32 idx))
               (if (= (,(s "SCAN") x) 1)
                   (progn (setf (aref (,(s "REG-USED") x) idx) 1) 0)
                   (let ((vd (aref (,(s "VMAP") x) idx)))
                     (declare (type u32 vd))
                     (if (= v (+ ,isa.rdna:+src-vgpr0+ vd 1)) 0 (,(s "PEND") x vd v))))))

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
                 (,(s "MOV-ID") x (aref (,(s "PEND-DST") x) i) (aref (,(s "PEND-SRC") x) i)))
               (setf (,(s "NPEND") x) 0))
             nil)

           (defun ,(s "VALU-ENC") (x lo hi bool nargs masks fmt e32 e32-rev id0 a b c)
             "emit a VALU operation on ids A B C (NARGS of them; bit k of MASKS: source k is a lane mask),
              folding deferred 32-bit literals inline where the constant bus allows and selecting 1-dword
              VOP1/VOP2/VOPC forms (FMT 1/2/3/4) when the operands fit, else 2-dword VOP3 (LO HI)"
             (declare (type ,(s "XL") x) (type u32 lo hi nargs masks fmt e32 e32-rev id0 a b c) (type u1 bool))
             (let ((scalars (logcount masks)) (s0 a) (s1 b) (s2 c) (hd (,(s "CUR-DST") x))
                   (has-lit 0) (lit-v 0))
               (declare (type u32 scalars s0 s1 s2 hd lit-v) (type u1 has-lit))
               (setf (,(s "CUR-DST") x) 0)
               (cond
                 ((or (and (>= nargs 1) (= a 0)) (and (>= nargs 2) (= b 0)) (and (>= nargs 3) (= c 0)))
                  (,(s "FAIL") x ,+gpuxl-why-plan+))
                 ((and (= nargs 2) (= bool 0) (/= (logand id0 1) 0) (= a ,(+ isa.rdna:+src-zero+ 1))) b)
                 ((and (= nargs 2) (= bool 0) (/= (logand id0 2) 0) (= b ,(+ isa.rdna:+src-zero+ 1))) a)
                 (t
                  ;; the constant bus (GFX10, [RDNA2ISA] 13.3): at most 2 scalar values (SGPRs + 1 distinct literal)
                  ,@(loop for k from 0 for var in '(s0 s1 s2)
                          collect `(when (> nargs ,k)
                                     (cond
                                       ((>= ,var ,+rdnaxl-lit0+)
                                        (let ((lv (aref (,(s "LIT-VAL") x) (- ,var ,+rdnaxl-lit0+))))
                                          (declare (type u32 lv))
                                          (cond ((and (= has-lit 1) (= lv lit-v))
                                                 (setq ,var ,(+ isa.rdna:+src-literal+ 1)))
                                                ((and (= has-lit 0) (< scalars 2))
                                                 (setq has-lit 1 lit-v lv scalars (+ scalars 1)
                                                       ,var ,(+ isa.rdna:+src-literal+ 1)))
                                                (t (let ((v (,(s "VTEMP") x)))
                                                     (declare (type u32 v))
                                                     (,(s "MOV-LITERAL") x v lv)
                                                     (setq ,var (+ ,isa.rdna:+src-vgpr0+ v 1)))))))
                                       ((and (= (ldb (byte 1 ,k) masks) 0) (<= ,var ,isa.rdna:+src-zero+))
                                        (if (< scalars 2)
                                            (setq scalars (+ scalars 1))
                                            (let ((v (,(s "VTEMP") x)))
                                              (declare (type u32 v))
                                              (,(s "MOV") x v (- ,var 1))
                                              (setq ,var (+ ,isa.rdna:+src-vgpr0+ v 1))))))))
                  (if (> scalars 2)
                      (,(s "FAIL") x ,+gpuxl-why-room+)
                      (let ((d (cond ((= bool 1)
                                      (if (= (,(s "VCC-BUSY") x) 0)
                                          (progn (setf (,(s "VCC-BUSY") x) 1) ,isa.rdna:+src-vcc-lo+)
                                          (,(s "STEMP") x)))
                                     ((/= hd 0) hd)
                                     (t (,(s "VTEMP") x))))
                            (v0p (if (and (>= s0 ,(+ isa.rdna:+src-vgpr0+ 1)) (< s0 ,+rdnaxl-lit0+)) 1 0))
                            (v1p (if (and (>= s1 ,(+ isa.rdna:+src-vgpr0+ 1)) (< s1 ,+rdnaxl-lit0+)) 1 0)))
                        (declare (type u32 d) (type u1 v0p v1p))
                        (cond
                          ;; VOP1 (1 dword)
                          ((= fmt 1)
                           (,(s "PUT") x (logior e32
                                                 (ash (ldb (byte ,(third (first v1)) 0) d) ,(second (first v1)))
                                                 (ash (- s0 1) ,(second (second v1))))))
                          ;; VOP2 (1 dword): vsrc1 must be a VGPR; swap via e32-rev when s0 is a VGPR
                          ((and (= fmt 2) (= v1p 1))
                           (,(s "PUT") x (logior e32
                                                 (ash (ldb (byte ,(third (first v2)) 0) d) ,(second (first v2)))
                                                 (ash (- s0 1) ,(second (second v2)))
                                                 (ash (ldb (byte ,(third (third v2)) 0) (- s1 ,(+ isa.rdna:+src-vgpr0+ 1)))
                                                      ,(second (third v2))))))
                          ((and (= fmt 2) (/= e32-rev 0) (= v0p 1))
                           (,(s "PUT") x (logior e32-rev
                                                 (ash (ldb (byte ,(third (first v2)) 0) d) ,(second (first v2)))
                                                 (ash (- s1 1) ,(second (second v2)))
                                                 (ash (ldb (byte ,(third (third v2)) 0) (- s0 ,(+ isa.rdna:+src-vgpr0+ 1)))
                                                      ,(second (third v2))))))
                          ;; VOP2 v_cndmask_b32 (1 dword): implicit mask vcc_lo and vsrc1 a VGPR
                          ((and (= fmt 4) (= s2 ,(+ isa.rdna:+src-vcc-lo+ 1)) (= v1p 1))
                           (,(s "PUT") x (logior e32
                                                 (ash (ldb (byte ,(third (first v2)) 0) d) ,(second (first v2)))
                                                 (ash (- s0 1) ,(second (second v2)))
                                                 (ash (ldb (byte ,(third (third v2)) 0) (- s1 ,(+ isa.rdna:+src-vgpr0+ 1)))
                                                      ,(second (third v2))))))
                          ;; VOPC (1 dword): implicit dest vcc_lo and vsrc1 a VGPR
                          ((and (= fmt 3) (= d ,isa.rdna:+src-vcc-lo+) (= v1p 1))
                           (,(s "PUT") x (logior e32
                                                 (ash (- s0 1) ,(second (first vc)))
                                                 (ash (ldb (byte ,(third (second vc)) 0) (- s1 ,(+ isa.rdna:+src-vgpr0+ 1)))
                                                      ,(second (second vc))))))
                          ((and (= fmt 3) (= d ,isa.rdna:+src-vcc-lo+) (/= e32-rev 0) (= v0p 1))
                           (,(s "PUT") x (logior e32-rev
                                                 (ash (- s1 1) ,(second (first vc)))
                                                 (ash (ldb (byte ,(third (second vc)) 0) (- s0 ,(+ isa.rdna:+src-vgpr0+ 1)))
                                                      ,(second (second vc))))))
                          ;; VOP3A (2 dwords)
                          (t
                           (,(s "PUT") x (logior lo (ash (ldb (byte ,(third (first v3)) 0) d) ,(second (first v3)))))
                           (,(s "PUT") x (logior hi
                                                 (if (>= nargs 1) (ash (- s0 1) ,(second (second v3))) 0)
                                                 (if (>= nargs 2) (ash (- s1 1) ,(second (third v3))) 0)
                                                 (if (>= nargs 3) (ash (- s2 1) ,(second (fourth v3))) 0)))))
                        (when (= has-lit 1) (,(s "PUT") x lit-v))
                        (if (= bool 1) (+ d 1) (+ ,isa.rdna:+src-vgpr0+ d 1))))))))

           (defun ,(s "VALU") (x lo hi bool nargs masks a b c)
             "the VOP3 form LO HI on the ids A B C (kept for direct callers such as sm53rdnagpu)"
             (declare (type ,(s "XL") x) (type u32 lo hi nargs masks a b c) (type u1 bool))
             (,(s "VALU-ENC") x lo hi bool nargs masks 0 0 0 0 a b c))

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

           (defun ,(s "SMOV") (x sdst code)
             "s_mov_b32 of the 8-bit source CODE into the SGPR (or EXEC_LO, VCC_LO) SDST"
             (declare (type ,(s "XL") x) (type u32 sdst code))
             (,(s "PUT") x ,(first (rdnaxl-put-field (rdnaxl-put-field smov smov-sdst 'sdst) smov-src 'code)))
             0)

           (defun ,(s "SAVEEXEC") (x sdst mask)
             "s_and_saveexec_b32: EXEC into the SGPR SDST, then EXEC and the mask in the SGPR MASK"
             (declare (type ,(s "XL") x) (type u32 sdst mask))
             (,(s "PUT") x ,(first (rdnaxl-put-field (rdnaxl-put-field saveexec saveexec-sdst 'sdst) saveexec-src 'mask)))
             0)

           (defun ,(s "SAND") (x sdst a b)
             "s_and_b32 of the SGPRs A and B into SDST"
             (declare (type ,(s "XL") x) (type u32 sdst a b))
             (,(s "PUT") x ,(first (rdnaxl-put-field (rdnaxl-put-field (rdnaxl-put-field sand sand-sdst 'sdst)
                                                                         sand-src0 'a)
                                                       sand-src1 'b)))
             0)

           (defun ,(s "BRANCH") (x vcc)
             "s_cbranch_execz (VCC 0) or s_cbranch_vccnz (VCC 1), its offset 0 until NAME-PATCH -> where it is"
             (declare (type ,(s "XL") x) (type u1 vcc))
             (let ((at (,(s "COUNT") x)))
               (declare (type u32 at))
               (,(s "PUT") x (if (= vcc 1) ,(first vccnz) ,(first execz)))
               at))

           (defun ,(s "PATCH") (x at to)
             "the branch at dword AT goes to dword TO (a 16-bit offset in dwords from the one after it)"
             (declare (type ,(s "XL") x) (type u32 at to))
             (when (and (= (,(s "WHY") x) 0) (< at (,(s "COUNT") x)))
               (if (or (> to (+ at 1 32767)) (> (+ at 1) (+ to 32768)))
                   (,(s "FAIL") x ,+gpuxl-why-room+)
                   (setf (aref (,(s "OUT") x) at)
                         (logior (logand (aref (,(s "OUT") x) at) #xFFFF0000)
                                 (ldb (byte 16 0) (- (+ to 65536) (+ at 1)))))))
             nil)

           (defun ,(s "MASK") (x id)
             "the SGPR id of the lane mask where the u32 value of id ID is not 0"
             (declare (type ,(s "XL") x) (type u32 id))
             (if (= id 0)
                 0
                 (,(s "VALU-ENC") x ,(first cmp-ne) ,(second cmp-ne) 1 2 0
                  ,(getf i-cmp-ne :fmt) ,(getf i-cmp-ne :e32) ,(getf i-cmp-ne :e32-rev) 0
                  ,(+ isa.rdna:+src-zero+ 1) id 0)))

           (defun ,(s "INSN") (x index word pc)
             "data instruction INDEX (WORD at byte address PC) under its guard: one the fields decide is written
              or dropped; one read at run time narrows EXEC to its lanes around the instruction (s22 keeps EXEC)"
             (declare (type ,(s "XL") x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc))
             (let ((g (,(s "GUARD-STATIC") word)) (masked 0))
               (declare (type s64 g) (type u1 masked))
               (setf (,(s "VNEXT") x) (,(s "VBASE") x) (,(s "SNEXT") x) ,+rdnaxl-stemp0+ (,(s "NPEND") x) 0
                     (,(s "NLIT") x) 0 (,(s "VCC-BUSY") x) 0)
               (cond ((= g 0) 0)
                     ((= g -2) (,(s "FAIL") x ,+gpuxl-why-guard+))
                     (t (when (= g -1)
                          (let ((m (,(s "MASK") x (,(s "GUARD-EMIT") x word))))
                            (declare (type u32 m))
                            (when (and (/= m 0) (= (,(s "WHY") x) 0))
                              (,(s "SAVEEXEC") x ,+rdnaxl-guard-save+ (- m 1))
                              (setf (,(s "VCC-BUSY") x) 0)
                              (setq masked 1))))
                        (when (= (,(s "WHY") x) 0)
                          (,(s "DISPATCH") x index word pc)
                          (when (= (,(s "WHY") x) 0) (,(s "COMMIT") x)))
                        (when (= masked 1) (,(s "SMOV") x ,isa.rdna:+src-exec-lo+ ,+rdnaxl-guard-save+))
                        0))))

           ,@flow-forms

           (defun ,(s "HARNESS-BEGIN") (x)
             "the kernel's start: load pointers, compute invocation byte offset in v0, load only live
              4-word groups with global_load_dwordx4 + s_waitcnt vmcnt(0)"
             (declare (type ,(s "XL") x))
             ,@(puts begin)
             (let ((nloads 0))
               (declare (type u32 nloads))
               (dotimes (g 32)
                 (when (= (aref (,(s "GRP-LIVE") x) g) 1)
                   (let ((v (aref (,(s "VMAP") x) (* 4 g))))
                     (declare (type u32 v))
                     ,@(puts (rdnaxl-put-field (rdnaxl-put-field gload4 gload4-vdst 'v) gload4-offset '(* 16 g)))
                     (setq nloads (+ nloads 1)))))
               (when (> nloads 0) (,(s "PUT") x ,(first wait-vm0))))
             nil)

           (defun ,(s "HARNESS-END") (x)
             "the kernel's end: store live 4-word groups with global_store_dwordx4, then stream-copy
              untouched 4-word groups in batches of up to 8 (v1..v32), then s_endpgm"
             (declare (type ,(s "XL") x))
             (let ((nstored 0) (nuntouched 0))
               (declare (type u32 nstored nuntouched))
               (dotimes (g 32)
                 (if (= (aref (,(s "GRP-LIVE") x) g) 1)
                     (let ((v (aref (,(s "VMAP") x) (* 4 g))))
                       (declare (type u32 v))
                       ,@(puts (rdnaxl-put-field (rdnaxl-put-field gstore4 gstore4-data 'v) gstore4-offset '(+ 512 (* 16 g))))
                       (setq nstored (+ nstored 1)))
                     (setq nuntouched (+ nuntouched 1))))
               (when (> nuntouched 0)
                 (when (> nstored 0) (,(s "PUT") x ,(first wait-vscnt0)))
                 (let ((g 0) (done 0))
                   (declare (type u32 g done))
                   (loop while (< g 32)
                         do (let ((bstart g) (cnt 0) (cur g))
                              (declare (type u32 bstart cnt cur))
                              ;; issue up to 8 global_load_dwordx4 into v1..v32
                              (loop while (and (< cur 32) (< cnt 8))
                                    do (when (= (aref (,(s "GRP-LIVE") x) cur) 0)
                                         (let ((v (+ 1 (* 4 cnt))))
                                           (declare (type u32 v))
                                           ,@(puts (rdnaxl-put-field (rdnaxl-put-field gload4 gload4-vdst 'v)
                                                                     gload4-offset '(* 16 cur)))
                                           (setq cnt (+ cnt 1))))
                                       (setq cur (+ cur 1)))
                              (when (> cnt 0)
                                (setf (,(s "VGPRS") x) (max (,(s "VGPRS") x) (+ 1 (* 4 cnt))))
                                (,(s "PUT") x ,(first wait-vm0))
                                (let ((k 0))
                                  (declare (type u32 k))
                                  (loop for j from bstart below cur
                                        do (when (= (aref (,(s "GRP-LIVE") x) j) 0)
                                             (let ((v (+ 1 (* 4 k))))
                                               (declare (type u32 v))
                                               ,@(puts (rdnaxl-put-field (rdnaxl-put-field gstore4 gstore4-data 'v)
                                                                         gstore4-offset '(+ 512 (* 16 j))))
                                               (setq k (+ k 1))))))
                                (setq done (+ done cnt))
                                (when (< done nuntouched) (,(s "PUT") x ,(first wait-vscnt0))))
                              (setq g cur))))))
             (,(s "PUT") x ,(first endpgm))
             nil)

           (defun ,(s "BLOCK-CODE-RAW") (x b)
             "walk block B's data instructions in order (honours SCAN mode)"
             (declare (type ,(s "XL") x) (type u32 b))
             (loop for i from (aref (,(s "B-START") x) b) to (aref (,(s "B-END") x) b)
                   do (when (= (,(s "WHY") x) 0)
                        (let ((pc (* i ,bytes)))
                          (declare (type u64 pc))
                          (setf (,(s "PC") x) i (,(s "OP") x) (aref (,(s "I-OP") x) i))
                          (unless (= (,skip pc 0) 1)
                            (let ((word (aref (,(s "CODE") x) i)) (index (aref (,(s "I-OP") x) i)))
                              (declare (type (unsigned-byte 64) word) (type s32 index))
                              (,(s "INFO") x index word pc)
                              (when (= (,(s "FL-KIND") x) 0) (,(s "INSN") x index word pc)))))))
             nil)

           (defun ,(s "BLOCK-CODE") (x b)
             "block B's data instructions, in order, with double-buffered SMEM prefetching for constant loads"
             (declare (type ,(s "XL") x) (type u32 b))
             (if (/= (,(s "SCAN") x) 0)
                 (,(s "BLOCK-CODE-RAW") x b)
                 (progn
                   (setf (,(s "SCAN") x) 2 (,(s "CB-QLEN") x) 0 (,(s "CB-OVERFLOW") x) 0)
                   (,(s "BLOCK-CODE-RAW") x b)
                   (setf (,(s "SCAN") x) 0)
                   (when (= (,(s "WHY") x) 0)
                     (if (and (> (,(s "CB-QLEN") x) 0) (= (,(s "CB-OVERFLOW") x) 0))
                         (progn
                           (setf (,(s "CB-ACTIVE") x) 1 (,(s "CB-POS") x) 0 (,(s "CB-ISSUED") x) 0)
                           (,(s "BLOCK-CODE-RAW") x b)
                           (setf (,(s "CB-ACTIVE") x) 0))
                         (,(s "BLOCK-CODE-RAW") x b)))))
             nil)

           (defun ,(s "COND-MASK") (x index word pc eff raw)
             "the SGPR id of the lanes where flow instruction INDEX's guard and its condition of EFF (RAW its value
              where the fields decide it) both hold; one of them is read at run time"
             (declare (type ,(s "XL") x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc) (type u8 eff)
                      (type s64 raw))
             (let ((g (if (= (,(s "GUARD-STATIC") word) -1) (,(s "MASK") x (,(s "GUARD-EMIT") x word)) 0))
                   (c (if (= raw -1) (,(s "MASK") x (,(s "COND-EMIT") x index word pc eff)) 0)))
               (declare (type u32 g c))
               (cond ((and (/= g 0) (/= c 0))
                      (let ((r (,(s "STEMP") x)))
                        (declare (type u32 r))
                        (,(s "SAND") x r (- g 1) (- c 1))
                        (+ r 1)))
                     ((/= g 0) g)
                     ((/= c 0) c)
                     (t (,(s "FAIL") x ,+gpuxl-why-plan+)))))

           (defun ,(s "BLK-ID") (x b)
             "the id of block B's number, a lane value"
             (declare (type ,(s "XL") x) (type u32 b))
             (,(s "CONST") x b 0))

           (defun ,(s "TERM") (x b n)
             "the end of block B: each lane's next block into v129 (NAME-SWEEP)"
             (declare (type ,(s "XL") x) (type u32 b n))
             (let* ((e (aref (,(s "B-END") x) b)) (tm (aref (,(s "I-TERM") x) e))
                    (next (if (< (+ e 1) n) (aref (,(s "I-BLOCK") x) (+ e 1)) (,(s "EXITB") x)))
                    (pc (* e ,bytes)) (word (aref (,(s "CODE") x) e)) (index (aref (,(s "I-OP") x) e))
                    (to 0))
               (declare (type u32 e next to) (type u8 tm) (type u64 pc) (type (unsigned-byte 64) word) (type s32 index))
               (setf (,(s "VNEXT") x) (,(s "VBASE") x) (,(s "SNEXT") x) ,+rdnaxl-stemp0+
                     (,(s "NLIT") x) 0 (,(s "VCC-BUSY") x) 0
                     (,(s "PC") x) e (,(s "OP") x) index)
               (unless (= tm ,+xlt-none+) (,(s "INFO") x index word pc))
               ;; a discard (the register of :role :discard, SM53's KIL): this host writes none yet
               (when (and (/= tm ,+xlt-none+) (/= (,(s "FL-DC") x) 0)) (,(s "FAIL") x ,+gpuxl-why-flow+))
               (let ((raw (case (aref (,(s "I-EFF") x) e)
                            (,+xle-branch+ (,(s "FL-BC") x)) (,+xle-pop+ (,(s "FL-OC") x)) (otherwise (,(s "FL-EC") x)))))
                 (declare (type s64 raw))
                 (cond ((= tm ,+xlt-none+) (setq to (,(s "BLK-ID") x next)))
                       ((= tm ,+xlt-goto+) (setq to (,(s "BLK-ID") x (aref (,(s "I-BLOCK") x) (aref (,(s "I-A") x) e)))))
                       ((= tm ,+xlt-exit+) (setq to (,(s "BLK-ID") x (,(s "EXITB") x))))
                       ((or (= tm ,+xlt-cond+) (= tm ,+xlt-cexit+))
                        (let ((m (,(s "COND-MASK") x index word pc (aref (,(s "I-EFF") x) e) raw))
                              (taken (,(s "BLK-ID") x (if (= tm ,+xlt-cexit+) (,(s "EXITB") x)
                                                          (aref (,(s "I-BLOCK") x) (aref (,(s "I-A") x) e)))))
                              (fall (,(s "BLK-ID") x next)))
                          (declare (type u32 m taken fall))
                          (setf (,(s "CUR-DST") x) (,(s "BLK-V") x))
                          (setq to (,(s "VALU-ENC") x ,(first cnd) ,(second cnd) 0 3 4
                                    ,(getf i-cnd :fmt) ,(getf i-cnd :e32) 0 0 fall taken m))))
                       ((= tm ,+xlt-switch+)
                        ;; the register that the target reads: each of its values the block of its target
                        (let ((sel (,(s "GPR-LOAD") x (wrap 32 (,(s "FL-TREG") x))))
                              (first (aref (,(s "I-VALS") x) e))
                              (acc (,(s "BLK-ID") x next)))
                          (declare (type u32 sel first acc))
                          (dotimes (k (aref (,(s "I-NVALS") x) e))
                            (setf (,(s "VCC-BUSY") x) 0)
                            (let* ((m (,(s "VALU-ENC") x ,(first cmp-eq) ,(second cmp-eq) 1 2 0
                                       ,(getf i-cmp-eq :fmt) ,(getf i-cmp-eq :e32) ,(getf i-cmp-eq :e32-rev) 0
                                       (,(s "CONST") x (aref (,(s "RVALS") x) (+ first k)) 0) sel 0))
                                   (blk (,(s "BLK-ID") x (aref (,(s "I-BLOCK") x)
                                                               (,(s "INDEX") (aref (,(s "VALS") x) (+ first k)) n)))))
                              (declare (type u32 m blk))
                              (setq acc (,(s "VALU-ENC") x ,(first cnd) ,(second cnd) 0 3 4
                                         ,(getf i-cnd :fmt) ,(getf i-cnd :e32) 0 0 acc blk m))))
                          ;; a BRX under a condition: where it does not hold, the word after it
                          (if (= (aref (,(s "I-C") x) e) 1)
                              (setq to acc)
                              (progn
                                (setf (,(s "VCC-BUSY") x) 0)
                                (let ((m (,(s "COND-MASK") x index word pc ,+xle-branch+ raw)))
                                  (declare (type u32 m))
                                  (setf (,(s "CUR-DST") x) (,(s "BLK-V") x))
                                  (setq to (,(s "VALU-ENC") x ,(first cnd) ,(second cnd) 0 3 4
                                            ,(getf i-cnd :fmt) ,(getf i-cnd :e32) 0 0 (,(s "BLK-ID") x next) acc m)))))))
                       (t (,(s "FAIL") x ,+gpuxl-why-flow+))))
               (when (and (= (,(s "WHY") x) 0) (/= to 0) (/= to (+ ,isa.rdna:+src-vgpr0+ (,(s "BLK-V") x) 1)))
                 (,(s "MOV-ID") x (,(s "BLK-V") x) to))
               nil))

           (defun ,(s "SWEEP") (x n)
             "the blocks as sweeps (see the header): BLK-V each lane's block, a sweep runs each block in order
              under EXEC narrowed to its lanes (s20 keeps EXEC), then another while a lane has not ended"
             (declare (type ,(s "XL") x) (type u32 n))
             (let ((bv (,(s "BLK-V") x)))
               (declare (type u32 bv))
               (setf (,(s "VBASE") x) (+ bv 1) (,(s "VGPRS") x) (max (,(s "VGPRS") x) (+ bv 1))
                     (,(s "VNEXT") x) (+ bv 1) (,(s "SNEXT") x) ,+rdnaxl-stemp0+)
               (,(s "MOV") x bv ,isa.rdna:+src-zero+)
               (let ((top (,(s "COUNT") x)) (nb (,(s "EXITB") x)))
                 (declare (type u32 top nb))
                 (dotimes (b nb)
                   (when (= (,(s "WHY") x) 0)
                     (setf (,(s "VNEXT") x) (,(s "VBASE") x) (,(s "SNEXT") x) ,+rdnaxl-stemp0+
                           (,(s "NLIT") x) 0 (,(s "VCC-BUSY") x) 0)
                     (let ((m (,(s "VALU-ENC") x ,(first cmp-eq) ,(second cmp-eq) 1 2 0
                               ,(getf i-cmp-eq :fmt) ,(getf i-cmp-eq :e32) ,(getf i-cmp-eq :e32-rev) 0
                               (,(s "BLK-ID") x b) (+ ,isa.rdna:+src-vgpr0+ bv 1) 0)))
                       (declare (type u32 m))
                       (when (= (,(s "WHY") x) 0)
                         (,(s "SAVEEXEC") x ,+rdnaxl-block-save+ (- m 1))
                         (let ((skip-at (,(s "BRANCH") x 0)))
                           (declare (type u32 skip-at))
                           (,(s "BLOCK-CODE") x b)
                           (,(s "TERM") x b n)
                           (,(s "PATCH") x skip-at (,(s "COUNT") x))
                           (,(s "SMOV") x ,isa.rdna:+src-exec-lo+ ,+rdnaxl-block-save+))))))
                 ;; another sweep while a lane's block is not the end's
                 (when (= (,(s "WHY") x) 0)
                   (setf (,(s "VNEXT") x) (,(s "VBASE") x) (,(s "SNEXT") x) ,+rdnaxl-stemp0+
                         (,(s "NLIT") x) 0 (,(s "VCC-BUSY") x) 0)
                   (let ((m (,(s "VALU-ENC") x ,(first cmp-gt) ,(second cmp-gt) 1 2 0
                             ,(getf i-cmp-gt :fmt) ,(getf i-cmp-gt :e32) ,(getf i-cmp-gt :e32-rev) 0
                             (,(s "BLK-ID") x nb) (+ ,isa.rdna:+src-vgpr0+ bv 1) 0)))
                     (declare (type u32 m))
                     (when (= (,(s "WHY") x) 0)
                       (unless (= m ,(+ isa.rdna:+src-vcc-lo+ 1))
                         (,(s "SMOV") x ,isa.rdna:+src-vcc-lo+ (- m 1)))
                       (,(s "PATCH") x (,(s "BRANCH") x 1) top))))))
             nil)

           (defun ,(s "TRANSLATE") (x n)
             "words 0 .. N - 1 of NAME-CODE as the harness kernel -> its dword count in NAME-OUT, 0 when it
              was refused"
             (declare (type ,(s "XL") x) (type u32 n))
             (setf (,(s "COUNT") x) 0 (,(s "WHY") x) 0 (,(s "FAIL-PC") x) 0 (,(s "FAIL-OP") x) -1
                   (,(s "PC") x) 0 (,(s "OP") x) -1 (,(s "VBASE") x) ,+rdnaxl-vtemp0+
                   (,(s "BLK-V") x) ,+rdnaxl-blk+
                   (,(s "VGPRS") x) ,+rdnaxl-vtemp0+ (,(s "SGPRS") x) ,+rdnaxl-stemp0+
                   (,(s "DYNAMIC") x) 0 (,(s "SCAN") x) 0 (,(s "CB-ACTIVE") x) 0)
             (dotimes (i 128) (setf (aref (,(s "REG-USED") x) i) 0 (aref (,(s "VMAP") x) i) (+ i 1)))
             (let ((m (min n ,code-words)))
               (declare (type u32 m))
               (,(s "DISCOVER") x m 0)
               ;; a stack the walk cannot keep as a value: RDNA keeps none at run time yet
               (when (and (= (,(s "WHY") x) 0) (= (,(s "RESTART") x) 1)) (,(s "FAIL") x ,+gpuxl-why-dynamic+))
               (when (= (,(s "WHY") x) 0) (,(s "NUMBER-BLOCKS") x m 0))
               (when (= (,(s "WHY") x) 0)
                 (let ((straight (if (and (= (,(s "EXITB") x) 1)
                                          (= (aref (,(s "I-TERM") x) (aref (,(s "B-END") x) 0)) ,+xlt-exit+))
                                     1 0)))
                   (declare (type u1 straight))
                   ;; pass 1: dry-run scan to discover all live guest registers and slots
                   (setf (,(s "SCAN") x) 1)
                   (if (= straight 1)
                       (,(s "BLOCK-CODE") x 0)
                       (dotimes (b (,(s "EXITB") x))
                         (when (= (,(s "WHY") x) 0)
                           (,(s "BLOCK-CODE") x b)
                           (when (= (,(s "WHY") x) 0) (,(s "TERM") x b m)))))
                   (setf (,(s "SCAN") x) 0)
                   (when (= (,(s "WHY") x) 0)
                     (,(s "ASSIGN-REGS") x)
                     (,(s "HARNESS-BEGIN") x)
                     (if (= straight 1)
                         (,(s "BLOCK-CODE") x 0)
                         (,(s "SWEEP") x m))
                     (when (= (,(s "WHY") x) 0) (,(s "HARNESS-END") x))))))
             (when (/= (,(s "WHY") x) 0) (setf (,(s "COUNT") x) 0))
             (,(s "COUNT") x))))))))

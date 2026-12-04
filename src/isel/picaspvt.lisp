;;;; picaspvt.lisp - PICA200 shader programs -> SPIR-V at run time: the operands, the hand-written operations, the flow control.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The run-time translator of the PICA/SPIR-V pair. It reads a shader
;;;; unit's program and operand descriptors (src/isa/pica, the PICA
;;;; structure the command processor fills) from an entry word, and writes
;;;; one SPIR-V module through src/isa/spirv/shade.lisp. For each word it
;;;; takes the instruction's decoder number (PICA-DECODE), its fields and
;;;; its sources from the encodings and the semantics bodies (the macro
;;;; DEFINE-PICASPVT-DECODE reads them at build time: which field is a
;;;; source's register, which source goes through the address register,
;;;; which reads only its x), reads the sources as ops.lisp's PICA-SOURCE
;;;; says, writes the operation through the matched emitter (picaspv.lisp:
;;;; PICASPV-PLAN) and the result as PICA-STORE says.
;;;;
;;;; Written by hand, where no plan exists (picaspv.lisp's
;;;; *PICASPV-UNCOVERED*):
;;;;   - DP3, DP4, DPH, DPHI: a lane reads other lanes. Each product is MUL's
;;;;     plan (the PICA's multiply, 0 * inf = +0), summed from +0 in order,
;;;;     as sem.lisp's PICA-DOT;
;;;;   - MOVA, CMP: they write a0 and the conditional codes, no vec4;
;;;;   - the flow control: IFU, IFC, CALL, CALLC, CALLU, LOOP, BREAK, BREAKC,
;;;;     JMPC, JMPU, END, NOP.
;;;; Refused (PX-WHY): DST, DSTI, LITP (the interpreter refuses them too:
;;;; no source describes them); a jump backwards or out of its scope; scopes
;;;; nested deeper than the interpreter's stacks (IF 8, CALL 4, LOOP 4); a
;;;; program of more than 16384 translated words (CALLs are inlined).
;;;; EMIT and SETEMIT do nothing: a vertex shader's, as on the interpreter
;;;; (the geometry shader is refused before: README.md, question E).
;;;;
;;;; The flow control. Every target is an immediate, so the scopes are
;;;; known when the program is translated, as in Azahar's GLSL decompiler
;;;; (video_core/shader/generator/glsl_shader_decompiler.cpp) [AZAHAR]:
;;;;   IF       a selection: the then part from the next word to DEST, the
;;;;            else part DEST .. DEST + NUM - 1, then on after it
;;;;   CALL     the subroutine DEST .. DEST + NUM - 1 inlined
;;;;   LOOP     a SPIR-V loop over the next word .. DEST, i[id].x + 1
;;;;            times: aL := i[id].y before, aL += i[id].z after each
;;;;            pass, and at its end, when it is inside another loop, aL :=
;;;;            its own i[id].y (exec.lisp's PICA-CLOSE-SCOPES)
;;;;   BREAK    aL += i[id].z, out of the innermost loop
;;;;   JMP      forward in its scope: the words it skips under the
;;;;            negated condition
;;;;   END      a return from the program's function (main then writes
;;;;            the outputs)
;;;; The interpreter's stacks (exec.lisp) give the same order for programs
;;;; whose scopes nest; a program whose scopes overlap is translated as
;;;; nested and can differ.
;;;;
;;;; State: r0-r15 and o0-o15 are Private vec4s (shade.lisp's banks 0 and
;;;; 3), zero at the start; a0.x, a0.y, aL Private i32s; the conditional
;;;; codes Private bools. A vertex starts from zero: the interpreter keeps
;;;; the temporaries of a batch's earlier vertices, which a parallel device
;;;; cannot do.
;;;;
;;;; The interface:
;;;;   uniforms   set 1 binding 0: c0-c95, 96 vec4s of f32 bits; set 1
;;;;              binding 1: vec4 0 the int uniforms i0-i3 (word k: i[k],
;;;;              byte c its component c, as state.lisp keeps them), vec4
;;;;              1's x the bool uniforms (bit k: b[k]), as f32 bits
;;;;   inputs     v0-v15: location k (vertex mode)
;;;;   outputs    o0-o15: location k, the register POSITION (when below 16)
;;;;              as Position, y and z negated (the presenter's orientation,
;;;;              src/present/envshade.lisp)
;;;;   harness    (tests): a compute shader on shade.lisp's storage buffer,
;;;;              v0-v15 from slots 0-15; o0-o15 into slots 0-15, r0-r15
;;;;              into 16-31

(in-package :isel)

;;; ---- what the encodings and the bodies say, at build time ------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun picaspvt-src-forms (form)
    "-> (n register-field addressed x-only) of each source form (PICA-SRC, PICA-SRCX) in FORM"
    (cond ((atom form) nil)
          ((and (symbolp (car form)) (member (symbol-name (car form)) '("PICA-SRC" "PICA-SRCX") :test #'string=))
           (list (list (second form) (third form) (if (eql (fourth form) 0) 0 1)
                       (if (string= (symbol-name (car form)) "PICA-SRCX") 1 0))))
          (t (loop for f in form append (picaspvt-src-forms f)))))

  (defparameter *picaspvt-fields* '("DEST" "DESC" "ADDR" "REFX" "REFY" "COND" "NUM" "ID" "CMPX" "CMPY")
    "the fields PX-FIELD reads, by their position in this list"))

(defmacro define-picaspvt-decode ()
  (let ((insns (isa-insn-list 'isa.pica::pica)))
    `(progn
       (defun px-field (index word code)
          "field CODE (its position in *PICASPVT-FIELDS*) of WORD, an instruction of decoder number INDEX; 0
           when it has none"
          (declare (type s32 index) (type u32 word) (type u8 code))
          (case code
            ,@(loop for name in *picaspvt-fields* for code from 0
                    collect `(,code
                              (case index
                                ,@(loop for i in insns
                                        for f = (find name (insn-fields i) :key (lambda (f) (symbol-name (first f)))
                                                                           :test #'string=)
                                        when f collect `(,(insn-index i) (ldb (byte ,(third f) ,(second f)) word)))
                                (otherwise 0))))
            (otherwise 0)))
       (defun px-src-info (index n word what)
         "source N (1-3) of WORD (decoder number INDEX): WHAT 0 its register field, 1 whether it goes
          through the address register, 2 whether it is read as its x (PICA-SRCX); 3 whether it exists"
         (declare (type s32 index) (type (unsigned-byte 2) n what) (type u32 word))
         (case index
           ,@(loop for i in insns
                   for srcs = (picaspvt-src-forms (insn-body i))
                   when srcs
                     collect `(,(insn-index i)
                               (case n
                                 ,@(loop for (k field addressed x) in (remove-duplicates srcs :key #'first :from-end t)
                                         for f = (find (symbol-name field) (insn-fields i)
                                                       :key (lambda (f) (symbol-name (first f))) :test #'string=)
                                         collect `(,k (case what (0 (ldb (byte ,(third f) ,(second f)) word))
                                                        (1 ,addressed) (2 ,x) (otherwise 1))))
                                 (otherwise 0))))
           (otherwise 0))))))

(define-picaspvt-decode)

(defmacro pica-index (name) (insn-index (find-insn 'isa.pica::pica (intern (symbol-name name) :isa.pica))))

(defmacro pica-case (index &rest clauses)
  "CASE on a decoder number by instruction names"
  `(case ,index
     ,@(mapcar (lambda (c)
                 (if (eq (first c) 'otherwise)
                     c
                     (cons (mapcar (lambda (n) (insn-index (find-insn 'isa.pica::pica (intern (symbol-name n) :isa.pica))))
                                   (first c))
                           (rest c))))
               clauses)))

;;; ---- the translator ----------------------------------------------------------------------------------

(defconstant +picaspvt-why-dst+ 1)       ; DST, DSTI (isa.pica's +why-dst+)
(defconstant +picaspvt-why-litp+ 2)      ; LITP
(defconstant +picaspvt-why-jump+ 16)     ; a jump backwards or out of its scope, a scope past its parent's end
(defconstant +picaspvt-why-depth+ 17)    ; scopes nested deeper than the interpreter's stacks
(defconstant +picaspvt-why-long+ 18)     ; more than 16384 words translated
(defconstant +picaspvt-why-memory+ 19)   ; a scope past the program memory

(defmacro picaspvt-nan-preserve ()
  (if (isa.vk:vk-limit isa.vk::shader-signed-zero-inf-nan-preserve-float32) 1 0))

(defmacro define-pica-xl ()
  `(defstruct (pica-xl (:conc-name px-))
     (sh (isa.spirv::make-spv-shader) :type isa.spirv::spv-shader)
     (words (isa.spirv::make-spv-words) :type (simple-array (unsigned-byte 32) (,(isa.spirv::spv-total-words))))
     (count 0 :type u32)                ; words of the last module, 0 when it failed
     ;; the program and operand descriptors being translated, copied from the shader unit
     (code (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0)
      :type (simple-array (unsigned-byte 32) (4096)))
     (opdesc (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
      :type (simple-array (unsigned-byte 32) (128)))
     (why 0 :type u8)
     (fail-pc 0 :type u32)
     (fail-op -1 :type s32)
     (steps 0 :type u32)
     ;; Private variables: a0.x a0.y aL (i32), the conditional codes x y (bool)
     (a0x 0 :type u32) (a0y 0 :type u32) (al 0 :type u32) (ccx 0 :type u32) (ccy 0 :type u32)
     ;; the scopes open: IFs, CALLs, LOOPs; the innermost loop's merge label and its increment (an i32 id)
     (ifs 0 :type u8) (calls 0 :type u8) (loops 0 :type u8)
     (loop-merge 0 :type u32) (loop-inc 0 :type u32)
     ;; declare SignedZeroInfNanPreserve (the device's limit; a test can set it)
     (nan-preserve (picaspvt-nan-preserve) :type u1)))
(define-pica-xl)

(defmacro px-m (x) `(isa.spirv::sps-m (px-sh ,x)))

(defun px-fail (x why pc index)
  "the translation fails, WHY the first reason kept"
  (declare (type pica-xl x) (type u8 why) (type u32 pc) (type s32 index))
  (when (= (px-why x) 0)
    (setf (px-why x) why (px-fail-pc x) pc (px-fail-op x) index))
  nil)

(defun px-ti (x) (declare (type pica-xl x)) (isa.spirv::sps-t-i32 (px-sh x)))
(defun px-tu (x) (declare (type pica-xl x)) (isa.spirv::sps-t-u32 (px-sh x)))
(defun px-tf (x) (declare (type pica-xl x)) (isa.spirv::sps-t-f32 (px-sh x)))
(defun px-tb (x) (declare (type pica-xl x)) (isa.spirv::sps-t-bool (px-sh x)))
(defun px-i (x v) (declare (type pica-xl x) (type u32 v)) (isa.spirv::sps-i32 (px-sh x) (sext 32 v)))
(defun px-u (x v) (declare (type pica-xl x) (type u32 v)) (isa.spirv::sps-u32 (px-sh x) v))

(defun px-load-i (x var)
  (declare (type pica-xl x) (type u32 var))
  (isa.spirv:spv-op (px-m x) OpLoad (px-ti x) :new var))

(defun px-load-b (x var)
  (declare (type pica-xl x) (type u32 var))
  (isa.spirv:spv-op (px-m x) OpLoad (px-tb x) :new var))

(defun px-store (x var v)
  (declare (type pica-xl x) (type u32 var v))
  (isa.spirv:spv-op (px-m x) OpStore var v)
  nil)

(defun px-addr-var (x addr)
  "the variable of address register ADDR (1 a0.x, 2 a0.y, 3 aL)"
  (declare (type pica-xl x) (type (unsigned-byte 2) addr))
  (case addr (1 (px-a0x x)) (2 (px-a0y x)) (otherwise (px-al x))))

(defun px-bank1-word (x k c)
  "component C of vec4 K of uniform bank 1 (the int and bool uniforms) as a u32 id"
  (declare (type pica-xl x) (type u32 k) (type (unsigned-byte 2) c))
  (let ((sh (px-sh x)))
    (isa.spirv:spv-op (px-m x) OpBitcast (px-tu x) :new
                      (isa.spirv::sps-component sh (isa.spirv::sps-uniform sh 1 (px-i x k)) c))))

(defun px-int (x id c)
  "component C (0 x: the count less one, 1 y: aL's start, 2 z: its increment) of int uniform ID, an i32 id"
  (declare (type pica-xl x) (type (unsigned-byte 2) id c))
  (let ((m (px-m x)))
    (isa.spirv:spv-op m OpBitcast (px-ti x) :new
                      (isa.spirv:spv-op m OpBitFieldUExtract (px-tu x) :new (px-bank1-word x 0 id)
                                        (px-u x (* 8 c)) (px-u x 8)))))

(defun px-bool (x id)
  "bool uniform ID, a bool id"
  (declare (type pica-xl x) (type (unsigned-byte 4) id))
  (let ((m (px-m x)))
    (isa.spirv:spv-op m OpINotEqual (px-tb x) :new
                      (isa.spirv:spv-op m OpBitwiseAnd (px-tu x) :new (px-bank1-word x 1 0) (px-u x (ash 1 id)))
                      (px-u x 0))))

(defun px-condition (x refx refy cond)
  "format 2's condition (ops.lisp's PICA-CONDITION) as a bool id"
  (declare (type pica-xl x) (type (unsigned-byte 1) refx refy) (type (unsigned-byte 2) cond))
  (let* ((m (px-m x)) (tb (px-tb x))
         (cx (px-load-b x (px-ccx x))) (cy (px-load-b x (px-ccy x)))
         (bx (if (= refx 1) cx (isa.spirv:spv-op m OpLogicalNot tb :new cx)))
         (by (if (= refy 1) cy (isa.spirv:spv-op m OpLogicalNot tb :new cy))))
    (case cond
      (0 (isa.spirv:spv-op m OpLogicalOr tb :new bx by))
      (1 (isa.spirv:spv-op m OpLogicalAnd tb :new bx by))
      (2 bx)
      (otherwise by))))

;;; ---- operands ----------------------------------------------------------------------------------------

(defun px-register (x reg addr)
  "source register REG (7 bits) as a vec4 id: a uniform offset by address register ADDR (0 none), an offset
   outside -128..127 as 0, the index wrapped at 128, past c95 (1, 1, 1, 1) (ops.lisp's PICA-REGISTER)"
  (declare (type pica-xl x) (type (unsigned-byte 7) reg) (type (unsigned-byte 2) addr))
  (let ((sh (px-sh x)) (m (px-m x)) (ti (px-ti x)) (tb (px-tb x)))
    (cond ((< reg #x10) (isa.spirv::sps-input sh reg))
          ((< reg #x20) (isa.spirv::sps-load sh 0 (- reg #x10)))
          ((= addr 0) (isa.spirv::sps-uniform sh 0 (px-i x (- reg #x20))))
          (t (let* ((o (px-load-i x (px-addr-var x addr)))
                    (ok (isa.spirv:spv-op m OpLogicalAnd tb :new
                                          (isa.spirv:spv-op m OpSGreaterThanEqual tb :new o (px-i x (wrap 32 -128)))
                                          (isa.spirv:spv-op m OpSLessThanEqual tb :new o (px-i x 127))))
                    (offset (isa.spirv:spv-op m OpSelect ti :new ok o (px-i x 0)))
                    (index (isa.spirv:spv-op m OpBitwiseAnd ti :new
                                             (isa.spirv:spv-op m OpIAdd ti :new offset (px-i x (- reg #x20)))
                                             (px-i x 127)))
                    (in (isa.spirv:spv-op m OpSLessThan tb :new index (px-i x 96)))
                    (safe (isa.spirv:spv-op m OpSelect ti :new in index (px-i x 0)))
                    (u (isa.spirv::sps-uniform sh 0 safe)))
               (isa.spirv::sps-select sh (isa.spirv:spv-op m OpCompositeConstruct (isa.spirv::sps-t-v4bool sh) :new
                                                           in in in in)
                                      u (isa.spirv::sps-splat sh 1.0)))))))

(defun px-src (x index word n)
  "source N (1-3) of WORD (decoder number INDEX) through its operand descriptor: swizzled, negated; its x in
   every component where the body reads PICA-SRCX"
  (declare (type pica-xl x) (type s32 index) (type u32 word) (type (unsigned-byte 2) n))
  (let* ((sh (px-sh x))
         (pattern (aref (px-opdesc x) (px-field index word 1)))
         (raw (px-register x (px-src-info index n word 0)
                           (if (= (px-src-info index n word 1) 1) (px-field index word 2) 0)))
         (v (isa.spirv::sps-swizzle sh raw (isa.pica:pica-pattern-sel pattern n)))
         (v (if (= (isa.pica::pica-pattern-neg pattern n) 1) (isa.spirv::sps-neg sh v) v)))
    (if (= (px-src-info index n word 2) 1) (isa.spirv::sps-swizzle sh v 0) v)))

(defun px-write (x index word v)
  "V into the components of the destination that the descriptor's mask enables (ops.lisp's PICA-STORE)"
  (declare (type pica-xl x) (type s32 index) (type u32 word v))
  (let ((dest (px-field index word 0))
        (mask (isa.pica::pica-pattern-mask (aref (px-opdesc x) (px-field index word 1)))))
    (if (< dest #x10)
        (isa.spirv::sps-store-masked (px-sh x) 3 dest v mask 0)
        (isa.spirv::sps-store-masked (px-sh x) 0 (- dest #x10) v mask 0))))

;;; ---- the operations without a plan -------------------------------------------------------------------

(defun px-dot (x a b n homogeneous)
  "the dot product of the first N components of A and B (HOMOGENEOUS: A's w as 1.0) in every component: the
   products MUL's plan, summed from +0 in order (sem.lisp's PICA-DOT)"
  (declare (type pica-xl x) (type u32 a b) (type (unsigned-byte 3) n) (type (unsigned-byte 1) homogeneous))
  (let* ((sh (px-sh x)) (m (px-m x))
         (a (if (= homogeneous 1) (isa.spirv::sps-merge sh a (isa.spirv::sps-splat sh 1.0) 8) a))
         (p (picaspv-plan sh (pica-index mul) a b 0))
         (s (isa.spirv::sps-f32 sh 0.0)))
    (declare (type u32 s))
    (dotimes (k n)
      (setq s (isa.spirv:spv-op m OpFAdd (px-tf x) :new s (isa.spirv::sps-component sh p k))))
    (isa.spirv::sps-splat-of sh s)))

(defun px-to-s32 (x f)
  "the f32 id F as an i32 rounded toward zero, a NaN or out of range #x80000000 (float.lisp's PICA-TO-S32)"
  (declare (type pica-xl x) (type u32 f))
  (let* ((m (px-m x)) (sh (px-sh x)) (tb (px-tb x))
         (in (isa.spirv:spv-op m OpLogicalAnd tb :new
                               (isa.spirv:spv-op m OpFOrdLessThanEqual tb :new (isa.spirv::sps-const sh 0 #xCF000000) f)
                               (isa.spirv:spv-op m OpFOrdLessThan tb :new f (isa.spirv::sps-const sh 0 #x4F000000)))))
    (isa.spirv:spv-op m OpSelect (px-ti x) :new in (isa.spirv:spv-op m OpConvertFToS (px-ti x) :new f)
                      (px-i x #x80000000))))

(defun px-compare (x op a b)
  "CMP's comparison OP (0 ==, 1 !=, 2 <, 3 <=, 4 >, 5 >=) of the f32 ids A and B, a bool id; != true on a NaN
   (ops.lisp's PICA-COMPARE)"
  (declare (type pica-xl x) (type (unsigned-byte 3) op) (type u32 a b))
  (let ((m (px-m x)) (tb (px-tb x)))
    (case op
      (0 (isa.spirv:spv-op m OpFOrdEqual tb :new a b))
      (1 (isa.spirv:spv-op m OpFUnordNotEqual tb :new a b))
      (2 (isa.spirv:spv-op m OpFOrdLessThan tb :new a b))
      (3 (isa.spirv:spv-op m OpFOrdLessThanEqual tb :new a b))
      (4 (isa.spirv:spv-op m OpFOrdLessThan tb :new b a))
      (otherwise (isa.spirv:spv-op m OpFOrdLessThanEqual tb :new b a)))))

(defun px-hand (x index word)
  "the operations without a plan that are not flow control -> 1 when INDEX is one"
  (declare (type pica-xl x) (type s32 index) (type u32 word))
  (let ((sh (px-sh x)))
    (pica-case index
      ((dp3) (px-write x index word (px-dot x (px-src x index word 1) (px-src x index word 2) 3 0)) 1)
      ((dp4) (px-write x index word (px-dot x (px-src x index word 1) (px-src x index word 2) 4 0)) 1)
      ((dph dphi) (px-write x index word (px-dot x (px-src x index word 1) (px-src x index word 2) 4 1)) 1)
      ((mova)
       (let ((a (px-src x index word 1))
             (mask (isa.pica::pica-pattern-mask (aref (px-opdesc x) (px-field index word 1)))))
         (when (logbitp 0 mask) (px-store x (px-a0x x) (px-to-s32 x (isa.spirv::sps-component sh a 0))))
         (when (logbitp 1 mask) (px-store x (px-a0y x) (px-to-s32 x (isa.spirv::sps-component sh a 1)))))
       1)
      ((cmp)
       (let* ((a (px-src x index word 1)) (b (px-src x index word 2))
              (opx (px-field index word 8)) (opy (px-field index word 9))
              ;; both compared before either is written
              (cx (if (< opx 6) (px-compare x opx (isa.spirv::sps-component sh a 0) (isa.spirv::sps-component sh b 0)) 0))
              (cy (if (< opy 6) (px-compare x opy (isa.spirv::sps-component sh a 1) (isa.spirv::sps-component sh b 1)) 0)))
         (unless (= cx 0) (px-store x (px-ccx x) cx))
         (unless (= cy 0) (px-store x (px-ccy x) cy)))
       1)
      ((nop emit setemit) 1)
      (otherwise 0))))

(defun px-op (x index word pc)
  "an operation that is no flow control into the block being written"
  (declare (type pica-xl x) (type s32 index) (type u32 word pc))
  (cond ((< index 0) nil)               ; a word no encoding matches does nothing (exec.lisp)
        ((= (picaspv-covered-p index) 1)
         (px-write x index word (picaspv-plan (px-sh x) index
                                              (if (= (px-src-info index 1 word 3) 1) (px-src x index word 1) 0)
                                              (if (= (px-src-info index 2 word 3) 1) (px-src x index word 2) 0)
                                              (if (= (px-src-info index 3 word 3) 1) (px-src x index word 3) 0))))
        ((= (px-hand x index word) 1) nil)
        (t (px-fail x (pica-case index ((dst dsti) +picaspvt-why-dst+) ((litp) +picaspvt-why-litp+) (otherwise 3))
                    pc index)))
  nil)

;;; ---- the flow control --------------------------------------------------------------------------------

(defun px-label (x) (declare (type pica-xl x)) (isa.spirv::spv-id (px-m x)))

(defun px-open-if (x c)
  "a selection on the bool id C: its then block begins -> the merge label"
  (declare (type pica-xl x) (type u32 c))
  (let ((then (px-label x)) (merge (px-label x)) (sh (px-sh x)))
    (isa.spirv::sps-if sh c then merge merge)
    (isa.spirv::sps-label sh then)
    merge))

(defun px-close (x merge)
  "the block being written goes on at MERGE, which begins"
  (declare (type pica-xl x) (type u32 merge))
  (let ((sh (px-sh x)))
    (when (= (isa.spirv::sps-closed sh) 0) (isa.spirv::sps-branch sh merge))
    (isa.spirv::sps-label sh merge))
  nil)

(defun px-break (x)
  "aL += the loop's increment, out of the innermost loop"
  (declare (type pica-xl x))
  (px-store x (px-al x) (isa.spirv:spv-op (px-m x) OpIAdd (px-ti x) :new (px-load-i x (px-al x)) (px-loop-inc x)))
  (isa.spirv::sps-branch (px-sh x) (px-loop-merge x))
  nil)

(defun px-scope-ok (x pc from to end index)
  "1 when the scope FROM .. TO - 1 that word PC opens lies after it and inside its parent (to END)"
  (declare (type pica-xl x) (type u32 pc from to end) (type s32 index))
  (cond ((> to isa.pica:+pica-code-words+) (px-fail x +picaspvt-why-memory+ pc index) 0)
        ((or (< from (+ pc 1)) (< to from) (> to end)) (px-fail x +picaspvt-why-jump+ pc index) 0)
        (t 1)))

(defun px-range (x begin end)
  "the words BEGIN .. END - 1 (a scope) into the block being written, until END runs or the block is left (a
   BREAK); the scopes they open translated where they open"
  (declare (type pica-xl x) (type u32 begin end))
  (let ((pc begin) (sh (px-sh x)) (m (px-m x)) (code (px-code x)))
    (declare (type u32 pc))
    (loop
      (when (or (>= pc end) (/= (px-why x) 0) (= (isa.spirv::sps-closed sh) 1)) (return))
      (setf (px-steps x) (+ (px-steps x) 1))
      (when (> (px-steps x) 16384) (px-fail x +picaspvt-why-long+ pc -1) (return))
      (let* ((word (if (< pc (- isa.pica:+pica-code-words+ 1)) (aref code pc) (ash #x22 26)))
             (index (isa.pica:pica-decode word))
             (dest (px-field index word 0)) (num (px-field index word 6))
             (next (+ pc 1)))
        (declare (type u32 word dest num next))
        (pica-case index
          ((end) (isa.spirv:spv-op m OpReturn) (setf (isa.spirv::sps-closed sh) 1))
          ((break) (when (> (px-loops x) 0) (px-break x)))
          ((breakc)
           (when (> (px-loops x) 0)
             (let ((merge (px-open-if x (px-condition x (px-field index word 3) (px-field index word 4)
                                                      (px-field index word 5)))))
               (px-break x)
               (isa.spirv::sps-label sh merge))))
          ((ifu ifc)
           (when (and (= (px-scope-ok x pc next (+ dest num) end index) 1)
                      (= (px-scope-ok x pc next dest end index) 1))
             (if (>= (px-ifs x) 8)
                 (px-fail x +picaspvt-why-depth+ pc index)
                 (let ((c (if (= index (pica-index ifu))
                              (px-bool x (px-field index word 7))
                              (px-condition x (px-field index word 3) (px-field index word 4) (px-field index word 5))))
                       (then (px-label x)) (else (px-label x)) (merge (px-label x)))
                   (setf (px-ifs x) (+ (px-ifs x) 1))
                   (isa.spirv::sps-if sh c then else merge)
                   (isa.spirv::sps-label sh then)
                   (px-range x next dest)
                   (when (= (isa.spirv::sps-closed sh) 0) (isa.spirv::sps-branch sh merge))
                   (isa.spirv::sps-label sh else)
                   (px-range x dest (+ dest num))
                   (px-close x merge)
                   (setf (px-ifs x) (- (px-ifs x) 1))
                   (setq next (+ dest num))))))
          ((call callc callu)
           (cond ((> (+ dest num) isa.pica:+pica-code-words+) (px-fail x +picaspvt-why-memory+ pc index))
                 ((>= (px-calls x) 4) (px-fail x +picaspvt-why-depth+ pc index))
                 (t (let ((merge (pica-case index
                                   ((callc) (px-open-if x (px-condition x (px-field index word 3) (px-field index word 4)
                                                                        (px-field index word 5))))
                                   ((callu) (px-open-if x (px-bool x (px-field index word 7))))
                                   (otherwise 0))))
                      (setf (px-calls x) (+ (px-calls x) 1))
                      (px-range x dest (+ dest num))
                      (setf (px-calls x) (- (px-calls x) 1))
                      ;; an END in the subroutine returned: what follows the call is not reached
                      (if (/= merge 0) (px-close x merge) (when (= (isa.spirv::sps-closed sh) 1) (return)))))))
          ((loop)
           (when (= (px-scope-ok x pc next (+ dest 1) end index) 1)
             (if (>= (px-loops x) 4)
                 (px-fail x +picaspvt-why-depth+ pc index)
                 (let* ((id (px-field index word 7))
                        (start (px-int x id 1)) (inc (px-int x id 2))
                        (down (isa.spirv::sps-private-init sh (isa.spirv::sps-p-priv-i32 sh) (px-i x 0)))
                        (header (px-label x)) (body (px-label x)) (cont (px-label x)) (merge (px-label x))
                        (outer-merge (px-loop-merge x)) (outer-inc (px-loop-inc x)))
                   (px-store x (px-al x) start)
                   (px-store x down (px-int x id 0))
                   (isa.spirv::sps-branch sh header)
                   (isa.spirv::sps-label sh header)
                   (isa.spirv:spv-op m OpLoopMerge merge cont 'None)
                   (isa.spirv::sps-branch sh body)
                   (isa.spirv::sps-label sh body)
                   (setf (px-loops x) (+ (px-loops x) 1) (px-loop-merge x) merge (px-loop-inc x) inc)
                   (px-range x next (+ dest 1))
                   (setf (px-loops x) (- (px-loops x) 1) (px-loop-merge x) outer-merge (px-loop-inc x) outer-inc)
                   (when (= (isa.spirv::sps-closed sh) 0) (isa.spirv::sps-branch sh cont))
                   (isa.spirv::sps-label sh cont)
                   (px-store x (px-al x) (isa.spirv:spv-op m OpIAdd (px-ti x) :new (px-load-i x (px-al x)) inc))
                   (let ((d (px-load-i x down)))
                     (px-store x down (isa.spirv:spv-op m OpISub (px-ti x) :new d (px-i x 1)))
                     (isa.spirv:spv-op m OpBranchConditional
                                       (isa.spirv:spv-op m OpSGreaterThan (px-tb x) :new d (px-i x 0)) header merge))
                   (setf (isa.spirv::sps-closed sh) 1)
                   (isa.spirv::sps-label sh merge)
                   ;; inside another loop, aL goes back to this loop's start (exec.lisp)
                   (when (> (px-loops x) 0) (px-store x (px-al x) start))
                   (setq next (+ dest 1))))))
          ((jmpc jmpu)
           (when (= (px-scope-ok x pc next dest end index) 1)
             (let* ((jump (if (= index (pica-index jmpu))
                              (isa.spirv:spv-op m OpLogicalNotEqual (px-tb x) :new (px-bool x (px-field index word 7))
                                                (isa.spirv::sps-const sh 4 (ldb (byte 1 0) num)))
                              (px-condition x (px-field index word 3) (px-field index word 4) (px-field index word 5))))
                    (merge (px-open-if x (isa.spirv:spv-op m OpLogicalNot (px-tb x) :new jump))))
               (px-range x next dest)
               (px-close x merge)
               (setq next dest))))
          (otherwise (px-op x index word pc)))
        (setq pc next))))
  nil)

;;; ---- the module ----------------------------------------------------------------------------------------

(defun px-outputs (x harness position)
  "main's end: o0-o15 (and r0-r15 in the harness) into the outputs"
  (declare (type pica-xl x) (type u1 harness) (type u8 position))
  (let ((sh (px-sh x)))
    (dotimes (k 16)
      (let ((v (isa.spirv::sps-load sh 3 k)))
        (isa.spirv::sps-output sh k (if (and (= harness 0) (= k position))
                                        (isa.spirv:spv-op (px-m x) OpFMul (isa.spirv::sps-t-v4f32 sh) :new v
                                                          (isa.spirv::sps-vec4-const sh 1.0 -1.0 -1.0 1.0))
                                        v))))
    (when (= harness 1)
      (dotimes (k 16) (isa.spirv::sps-output sh (+ 16 k) (isa.spirv::sps-load sh 0 k)))))
  nil)

(defun picaspvt-translate (x cpu entry harness position)
  "the program of the shader unit CPU from word ENTRY -> the module's word count in PX-WORDS, 0 when it
   failed (PX-WHY, PX-FAIL-PC, PX-FAIL-OP say why). HARNESS 1: the test harness's compute shader; else a vertex
   shader whose o-register POSITION (255: none) is Position"
  (declare (type pica-xl x) (type isa.pica:pica cpu) (type u32 entry) (type u1 harness) (type u8 position))
  (let* ((sh (px-sh x)) (f (isa.spirv::sps-iface sh)))
    (isa.spirv::sps-begin sh (gfx-code shade-stage vertex))
    (setf (isa.spirv::sps-harness sh) harness (isa.spirv::sps-nan-preserve sh) (px-nan-preserve x)
          (px-why x) 0 (px-fail-pc x) 0 (px-fail-op x) -1 (px-steps x) 0 (px-count x) 0
          (px-ifs x) 0 (px-calls x) 0 (px-loops x) 0 (px-loop-merge x) 0 (px-loop-inc x) 0
          (aref (sif-bank-size f) 0) 96 (aref (sif-bank-size f) 1) 2)
    (dotimes (i 4096) (setf (aref (px-code x) i) (aref (isa.pica:pica-code cpu) i)))
    (dotimes (i 128) (setf (aref (px-opdesc x) i) (aref (isa.pica:pica-opdesc cpu) i)))
    (dotimes (k 16)
      (shade-iface-input f k (gfx-code shade-slot attribute) k (gfx-code shade-interp smooth))
      (shade-iface-output f k (if (= k position) (gfx-code shade-slot position) (gfx-code shade-slot varying)) k))
    (let ((i0 (px-i x 0)) (no (isa.spirv::sps-const sh 4 0)) (body (px-label x)))
      (setf (px-a0x x) (isa.spirv::sps-private-init sh (isa.spirv::sps-p-priv-i32 sh) i0)
            (px-a0y x) (isa.spirv::sps-private-init sh (isa.spirv::sps-p-priv-i32 sh) i0)
            (px-al x) (isa.spirv::sps-private-init sh (isa.spirv::sps-p-priv-i32 sh) i0)
            (px-ccx x) (isa.spirv::sps-private-init sh (isa.spirv::sps-p-priv-bool sh) no)
            (px-ccy x) (isa.spirv::sps-private-init sh (isa.spirv::sps-p-priv-bool sh) no))
      ;; main: the program's function, then the outputs
      (isa.spirv::sps-call sh body)
      (px-outputs x harness position)
      (isa.spirv::sps-begin-function sh body)
      (px-range x entry isa.pica:+pica-code-words+))
    (let ((n (isa.spirv::sps-finish sh (px-words x))))
      (setf (px-count x) (if (= (px-why x) 0) n 0))
      (px-count x))))

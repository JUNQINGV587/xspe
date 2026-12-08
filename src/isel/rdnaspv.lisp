;;;; rdnaspv.lisp - RDNA's part of the AMD/SPIR-V pair: its families, fields, semantics and NGG start as the shared translator reads them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; RDNA (gfx10, src/isa/rdna, the PS5's shader ISA) as amdspv.lisp and
;;;; amdspvt.lisp read an instruction, where it is not GCN's (the RDNA 1
;;;; guide [RDNA1ISA] chapter 13, "Microcode Formats", and the RDNA 2 guide's
;;;; [RDNA2ISA]; the descriptors' words by Mesa's gfx10-rsrc.json [MESARSRC]):
;;;;
;;;;   families     RDNA-AFMT: its decoder's families as the shared ones; VOP3B
;;;;                by opcode (its first dword is VOP3A's), the VOP3 form of a
;;;;                VOP2 carry (v_add_co_ci_u32 ...) too
;;;;   tail         the dword after a family's own (RDNA-TAIL): a literal, also
;;;;                in VOP3 (13.3.4), or SDWA's or DPP's word
;;;;   SDWA         13.3.7: a VOP1/VOP2/VOPC whose SRC0 is 249 takes its sources
;;;;                from the SDWA word: SRC0 [7:0] a VGPR or, with S0 [23], a
;;;;                scalar operand; ABS and NEG of each; VOPC's SDST [14:8] with
;;;;                SD [15] (VCC without). Only whole dwords (the selects
;;;;                DWORD, 6; no sign extension, clamp or output modifier) are
;;;;                translated (RDNA-SDWA-OK)
;;;;   SMEM         13.2.1: SBASE [5:0], SDATA [12:6], OP [25:18]; OFFSET (the
;;;;                second dword's [20:0], signed) plus the SGPR SOFFSET
;;;;                [31:25] names, none for SGPR_NULL (125)
;;;;   VOP3         13.3.4: OP [25:16], CLAMP [15] (GCN: [25:17], [11])
;;;;   V#           its word 3's FORMAT [18:12], one code for GCN's DATA_FORMAT
;;;;                and NUM_FORMAT (isa.rdna:rdna-desc-format, src/isa/rdna/desc.lisp);
;;;;                MTBUF's FORMAT [25:19] the same
;;;;   T#           WIDTH word 1 [31:30] and word 2 [11:0] (the low 2 bits, the
;;;;                high 12), HEIGHT word 2 [27:14], DEPTH word 4 [12:0] (a 3D
;;;;                image's depth, an array's last slice), BASE_LEVEL and
;;;;                LAST_LEVEL word 3 [15:12] [19:16], TYPE [31:28]; each less 1
;;;;   operands     SGPR_NULL (125) reads 0 and drops a write; 248 is 1/(2 pi)
;;;;                (13.3, the inline constants)
;;;;   NGG          the PS5's vertex stage is a primitive shader (an NGG GS:
;;;;                SPI_SHADER_PGM_LO_ES): its start (RDNA-NGG-START, after
;;;;                KytyPS5's src/graphics/shader/... Translate.cpp, the
;;;;                vertex stage's inputs [KYTYPS5], values *unverified*): the
;;;;                user SGPRs from s8 (SPI_SHADER_USER_DATA_GS_0 ..), s3 the
;;;;                merged wave info (Mesa's ac_nir_lower_intrinsics_to_args.c
;;;;                [MESAARGS]: [31:28] the waves of the group, [15:8] the
;;;;                second stage's threads, [7:0] the first's; here one full
;;;;                wave, 64 of each), v5 the vertex index, v8 the instance (0);
;;;;                the primitive's export (target 20) is not translated:
;;;;                Vulkan assembles the primitives from the draw's indices.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (pushnew :rdna *amdspv-isas*)
  (defun rdnaspv-sem-ops (fmts)
    "(index name width body) of every RDNA opcode with semantics in a family of FMTS (lower-case strings)"
    (loop for e in (isa.rdna::rdna-encodings) for i from 0
          for sem = (isa.rdna:find-rdna-sem (first e))
          when (and sem (member (string-downcase (string (second e))) fmts :test #'string=))
            collect (list i (first e) (isa.rdna::rdnas-width sem) (isa.rdna::rdnas-body sem))))
  (defun rdnaspv-index (name)
    (position (string name) (isa.rdna::rdna-encodings) :key (lambda (e) (string (first e))) :test #'string-equal))
  (defun rdnaspv-mentions (form name)
    (cond ((symbolp form) (string= (symbol-name form) name))
          ((consp form) (or (rdnaspv-mentions (car form) name) (rdnaspv-mentions (cdr form) name)))
          (t nil))))

(defmacro define-rdna-afmt ()
  (let ((b (loop for e in (isa.rdna::rdna-encodings) for i from 0
                 when (or (string-equal (string (second e)) "vop3b")
                          (and (string-equal (string (second e)) "vop2") (search "_CO_CI_" (string-upcase (string (first e))))))
                   collect i)))
    `(progn
       (defun rdna-vop3b-p (op)
         "1 when the VOP3 form of opcode index OP is VOP3B (an SDST of carries)"
         (declare (type s32 op))
         (case op (,b 1) (otherwise 0)))
       (defun rdna-afmt (lo hi)
         "the shared family (GFMT) of the RDNA instruction LO HI, 255 for one the translator has not"
         (declare (type u32 lo hi))
         (let ((f (case (isa.rdna::rdna-format-of lo)
                    ,@(loop for f in *amd-families* for i from 0
                            for r = (and (find (symbol-name f) (isa.rdna::rdna-formats) :key #'first :test #'string-equal)
                                         (isa.rdna::rdna-format-index (symbol-name f)))
                            when r collect `(,r ,i))
                    (otherwise 255))))
           (declare (type u32 f))
           (if (and (= f (gfmt vop3a)) (= (rdna-vop3b-p (isa.rdna:rdna-decode lo hi)) 1)) (gfmt vop3b) f))))))
(define-rdna-afmt)

(defun rdna-tail-word (at lo hi)
  "the dword after the family's own of the instruction at AT (LO HI): its literal, SDWA's or DPP's word; 0 for none"
  (declare (type u32 at lo hi))
  (let ((n (isa.rdna:rdna-insn-dwords lo hi)) (b (isa.rdna::rdna-format-dwords (isa.rdna::rdna-format-of lo))))
    (declare (type u32 n b))
    (if (> n b) (mem-read 32 (+ at (* 4 (- n 1))) :le) 0)))

;; SMEM [RDNA1ISA] 13.2.1
(defmacro rdna-smem-op (lo) `(ldb (byte 8 18) ,lo))
(defmacro rdna-smem-base (lo) `(* 2 (ldb (byte 6 0) ,lo)))
(defmacro rdna-smem-dst (lo) `(ldb (byte 7 6) ,lo))
(defun rdna-smem-offset (hi sgpr)
  "the byte offset of the SMEM whose second dword is HI: OFFSET plus the SGPR SOFFSET (SGPR_NULL none)"
  (declare (type u32 hi) (type (simple-array (unsigned-byte 32) (128)) sgpr))
  (let ((so (ldb (byte 7 25) hi)))
    (wrap 32 (+ (sext 21 (ldb (byte 21 0) hi)) (if (= so 125) 0 (aref sgpr so))))))

;; VOP3 [RDNA1ISA] 13.3.4
(defmacro rdna-vop3-op (lo) `(ldb (byte 10 16) ,lo))
(defmacro rdna-vop3-clamp (lo) `(ldb (byte 1 15) ,lo))

;; MTBUF [RDNA1ISA] 13.6.1: OP [18:16] and the second dword's OP_HI [21], FORMAT [25:19]
(defmacro rdna-mtbuf-op (lo hi) `(logior (ldb (byte 3 16) ,lo) (ash (ldb (byte 1 21) ,hi) 3)))
(defmacro rdna-mtbuf-fmt (lo) `(rdna-buf-fmt (ldb (byte 7 19) ,lo)))
(defmacro rdna-vsharp-fmt (v3) `(rdna-buf-fmt (ldb (byte 7 12) ,v3)))

;; GCN's buffer pair (DATA_FORMAT [3:0], NUM_FORMAT [6:4], as gcn-vsharp-fmt) of a FORMAT (src/isa/rdna/desc.lisp)
(defmacro rdna-buf-fmt (f)
  `(let ((d (isa.rdna:rdna-desc-format ,f)))
     (logior (ldb (byte 4 0) d) (ash (ldb (byte 3 8) d) 4))))

(defun rdna-tsharp-size (sgpr r i)
  "the T# in SGPRs R..R+7's level 0 size I (0 width, 1 height, 2 depth or slices, 3 levels)"
  (declare (type (simple-array (unsigned-byte 32) (128)) sgpr) (type u32 r i))
  (let ((t1 (aref sgpr (+ r 1))) (t2 (aref sgpr (+ r 2))) (t3 (aref sgpr (+ r 3))) (t4 (aref sgpr (+ r 4))))
    (declare (type u32 t1 t2 t3 t4))
    (let ((ty (ldb (byte 4 28) t3)))
      (case i
        (0 (+ 1 (logior (ldb (byte 2 30) t1) (ash (ldb (byte 12 0) t2) 2))))
        (1 (if (or (= ty 8) (= ty 12)) 1 (+ 1 (ldb (byte 14 14) t2))))
        (2 (if (or (= ty 10) (= ty 12) (= ty 13))
               (+ 1 (- (ldb (byte 13 0) t4) (if (= ty 10) 0 (min (ldb (byte 13 0) t4) (ldb (byte 13 16) t4)))))
               1))
        (otherwise (+ 1 (- (ldb (byte 4 16) t3) (min (ldb (byte 4 16) t3) (ldb (byte 4 12) t3)))))))))

;;; ---- SDWA ------------------------------------------------------------------------------------------

(defun rdna-sdwa-p (f lo)
  "1 when the instruction (family F, first dword LO) is VOP1/VOP2/VOPC with SDWA's word"
  (declare (type u32 f lo))
  (if (and (or (= f (gfmt vop1)) (= f (gfmt vop2)) (= f (gfmt vopc))) (= (ldb (byte 9 0) lo) isa.rdna:+src-sdwa+)) 1 0))

(defun rdna-dpp-p (f lo)
  "1 when the instruction is VOP1/VOP2/VOPC with a DPP word (not translated)"
  (declare (type u32 f lo))
  (let ((s (ldb (byte 9 0) lo)))
    (if (and (or (= f (gfmt vop1)) (= f (gfmt vop2)) (= f (gfmt vopc)))
             (or (= s isa.rdna:+src-dpp16+) (= s isa.rdna:+src-dpp8+) (= s isa.rdna:+src-dpp8fi+)))
        1 0)))

(defun rdna-sdwa-src (f lo sd i)
  "source I's operand number (9 bits, 256 + a VGPR) of the instruction whose SDWA word is SD, #xFFFF when
   it has none"
  (declare (type u32 f lo sd i))
  (cond ((= (rdna-sdwa-p f lo) 0) #xFFFF)
        ((= i 0) (if (logbitp 23 sd) (ldb (byte 8 0) sd) (+ 256 (ldb (byte 8 0) sd))))
        ((= i 1) (if (logbitp 31 sd) (ldb (byte 8 9) lo) (+ 256 (ldb (byte 8 9) lo))))
        (t #xFFFF)))

(defun rdna-sdwa-mods (f lo sd i)
  "source I's modifiers in SDWA's word SD: 1 ABS, 2 NEG; #xFFFF without SDWA"
  (declare (type u32 f lo sd i))
  (cond ((= (rdna-sdwa-p f lo) 0) #xFFFF)
        ((= i 0) (logior (ldb (byte 1 21) sd) (ash (ldb (byte 1 20) sd) 1)))
        (t (logior (ldb (byte 1 29) sd) (ash (ldb (byte 1 28) sd) 1)))))

(defun rdna-sdwa-sdst (f lo sd)
  "VOPC's destination pair with SDWA (SDST with SD, else VCC, 106); #xFFFF without SDWA"
  (declare (type u32 f lo sd))
  (if (= (rdna-sdwa-p f lo) 0) #xFFFF (if (logbitp 15 sd) (ldb (byte 7 8) sd) 106)))

(defun rdna-sdwa-ok (f lo sd)
  "1 when the SDWA word SD selects whole dwords only (the translator's reading), or there is none"
  (declare (type u32 f lo sd))
  (cond ((= (rdna-sdwa-p f lo) 0) 1)
        ((or (/= (ldb (byte 3 16) sd) 6) (logbitp 19 sd)) 0)
        ((and (/= f (gfmt vop1)) (or (/= (ldb (byte 3 24) sd) 6) (logbitp 27 sd))) 0)
        ((and (/= f (gfmt vopc)) (or (/= (ldb (byte 3 8) sd) 6) (/= (ldb (byte 3 13) sd) 0))) 0)
        (t 1)))

;;; ---- the walk: which SGPRs the vector unit writes, which scalar opcodes read what ---------------------

(defun rdna-valu-sdst (f lo tail)
  "the SGPR (pair) the vector instruction F LO writes (a compare's or a carry's lane mask, v_readlane's
   value), 255 for none"
  (declare (type u32 f lo tail))
  (cond ((= f (gfmt vopc)) (if (= (rdna-sdwa-p f lo) 1) (rdna-sdwa-sdst f lo tail) 106))
        ((= f (gfmt vop2)) (let ((o (ldb (byte 6 25) lo))) (if (and (>= o 40) (<= o 42)) 106 255)))
        ((= f (gfmt vop1)) (if (= (ldb (byte 8 9) lo) 2) (ldb (byte 8 17) lo) 255))
        ((= f (gfmt vop3b)) (ldb (byte 7 8) lo))
        ((= f (gfmt vop3a)) (let ((o (rdna-vop3-op lo))) (if (or (< o 256) (= o 864) (= o #x182)) (ldb (byte 8 0) lo) 255)))
        (t 255)))

(defmacro define-rdna-salu-info ()
  (let ((cases nil))
    (dolist (o (rdnaspv-sem-ops '("sop2" "sop1" "sopk" "sopc")))
      (destructuring-bind (i name width body) o
        (declare (ignore name))
        (push `(,i ,(logior 1 (if (= width 64) 2 0) (if (rdnaspv-mentions body "RDNA-SET-SCC") 4 0)
                            (if (rdnaspv-mentions body "RDNA-SCC") 8 0) (if (rdnaspv-mentions body "RDNA-EXEC") 16 0)
                            (if (rdnaspv-mentions body "RDNA-SET-EXEC") 32 0) (if (rdnaspv-mentions body "RDNA-VCC") 64 0)))
              cases)))
    `(defun rdna-salu-info (op)
       "the scalar opcode index OP's semantics: 1 it has one, 2 its operands are 64-bit, 4 it writes SCC, 8 it
        reads SCC, 16 it reads EXEC, 32 it writes EXEC, 64 it reads VCC; 0 none"
       (declare (type s32 op))
       (case op ,@(nreverse cases) (otherwise 0)))))
(define-rdna-salu-info)

(defun rdna-ngg-walk-start (sgpr nuser)
  "the NGG vertex stage's SGPRs before the walk: NUSER user SGPRs already in SGPR 0.. move to s8 on, s3 the
   merged wave info (a full wave of 64 vertices and 64 primitives, one wave: *unverified*), EXEC all lanes"
  (declare (type (simple-array (unsigned-byte 32) (128)) sgpr) (type u32 nuser))
  (let ((i nuser))
    (declare (type u32 i))
    (loop while (> i 0) do (setq i (- i 1)) (setf (aref sgpr (+ 8 i)) (aref sgpr i))))
  (dotimes (i 8) (setf (aref sgpr i) 0))
  (setf (aref sgpr 2) (ash 64 12) (aref sgpr 3) (logior 64 (ash 64 8) (ash 1 28)))
  nil)

;; the translator's start of an NGG vertex stage (expanded in amdspvt.lisp, where the GX- functions are):
;; the SGPRs the walk started with, EXEC this lane, v5 := INDEX, v8 := 0
(defmacro rdna-ngg-start (x index nuser)
  `(progn
     (dotimes (i ,nuser) (gx-write-sgpr ,x (+ 8 i) (gx-table ,x i)))
     (gx-write-sgpr ,x 2 (gx-c ,x (ash 64 12)))
     (gx-write-sgpr ,x 3 (gx-c ,x (logior 64 (ash 64 8) (ash 1 28))))
     (gx-write-sgpr ,x 126 (gx-c ,x 1))
     (gx-write-vgpr ,x 5 ,index)
     (gx-write-vgpr ,x 8 (gx-c ,x 0))
     nil))

;; RDNA's: a 64-bit opcode on 64-bit values (S0, S1, D, EXEC whole); SGPR_NULL's writes dropped (GW-SET)
(defmacro define-rdna-walk-salu ()
  (let ((branches nil))
    (dolist (o (rdnaspv-sem-ops '("sop2" "sop1" "sopk" "sopc")))
      (destructuring-bind (index name width sem-body) o
        (declare (ignore name))
        (let ((wide (= width 64)) (body (gw-bound-shifts sem-body)))
          (push `(,index
                  (let ((nd ,(if wide '(logior d (ash dh 32)) 'd)) (nscc scc) (nexec ex))
                    (declare (type u64 nd nexec) (type u32 nscc))
                    (macrolet ((isa.rdna::rdna-s (i) (if (= i 0) ',(if wide '(logior s0 (ash s0h 32)) 's0)
                                                         ',(if wide '(logior s1 (ash s1h 32)) 's1)))
                               (isa.rdna::rdna-scc () 'scc)
                               (isa.rdna::rdna-exec () 'ex)
                               (isa.rdna::rdna-vcc () '(logand (aref (gw-sgpr w) 106) 1))
                               (isa.rdna::rdna-simm16 () '(ldb (byte 16 0) lo))
                               (isa.rdna::rdna-k () 0)
                               (isa.rdna::rdna-lane (v) v)
                               (isa.rdna::rdna-d (&optional (v nil vp)) (if vp `(setq nd ,v) ',(if wide '(logior d (ash dh 32)) 'd)))
                               (isa.rdna::rdna-set-scc (v) `(setq nscc ,v))
                               (isa.rdna::rdna-set-vcc (v) `(progn ,v nil))
                               (isa.rdna::rdna-set-exec (v) `(setq nexec ,v)))
                      ,@body)
                    (unless (= nexec ex)
                      (setf (aref (gw-sgpr w) 126) (ldb (byte 32 0) nexec) (aref (gw-sgpr w) 127) (ldb (byte 32 32) nexec)))
                    (when (has-d)
                      (gw-set w dst (ldb (byte 32 0) nd))
                      ,@(when wide '((gw-set w (+ dst 1) (ldb (byte 32 32) nd)))))
                    (setf (gw-scc w) nscc)))
                branches))))
    `(defun gw-salu-rdna (w op lo s0 s1 s0h s1h dst d dh)
       "run RDNA's scalar opcode OP (index) as GW-SALU does GCN's, 64-bit operands whole -> 1, or 0 when it
        has no semantics"
       (declare (type gcn-walk w) (type s32 op) (type u32 lo s0 s1 s0h s1h dst d dh)
                (ignorable lo s0 s1 s0h s1h d dh))
       (let ((scc (gw-scc w)) (ex (logior (aref (gw-sgpr w) 126) (ash (aref (gw-sgpr w) 127) 32))))
         (declare (type u32 scc) (type u64 ex) (ignorable scc ex))
         (macrolet ((has-d () '(< dst 128)))
           (case op
             ,@(nreverse branches)
             (otherwise (return-from gw-salu-rdna 0)))))
       1)))

(defun rdna-decode* (lo hi) (declare (type u32 lo hi)) (isa.rdna:rdna-decode lo hi))
(defun rdna-dwords* (lo hi) (declare (type u32 lo hi)) (isa.rdna:rdna-insn-dwords lo hi))

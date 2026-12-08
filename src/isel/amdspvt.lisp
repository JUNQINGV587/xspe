;;;; amdspvt.lisp - AMD's shader programs -> SPIR-V at a draw: the scalar walk, the translator, the stage interfaces.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The run-time part of the AMD/SPIR-V pairs (amdspv.lisp generates the lane
;;;; emitter from the semantics), GCN's (gfx7) and RDNA's (gfx10) alike: the
;;;; walk, the lane emitter and the structured control flow read an
;;;; instruction through the ISA's own part (gcnspv.lisp, rdnaspv.lisp: its
;;;; families, fields, descriptors; AMD-ISA-CASE picks it by GW-ISA, GX-ISA).
;;;; A draw's program is translated in two steps, both at the draw:
;;;;
;;;;   walk       the scalar unit's part run on the CPU (GCN-WALK): the user
;;;;              SGPRs (SPI_SHADER_USER_DATA_*), the SALU opcodes (their
;;;;              generated semantics, evaluated: DEFINE-GCN-WALK-SALU), the
;;;;              scalar loads from guest memory (s_load_*, s_buffer_load_*),
;;;;              the scalar branches, the fetch shader's call and return
;;;;              (s_swappc_b64, s_setpc_b64: followed, so the fetch shader
;;;;              is inlined). It gives the trace of instructions run, the
;;;;              values each scalar load read (the draw's table), and the
;;;;              descriptors each vector memory instruction uses (V#, with
;;;;              their formats) and each image sample (T#, S#).
;;;;   translate  the trace into a module (GCNSPV-TRANSLATE): one invocation
;;;;              per lane, every SGPR and VGPR a Private u32 (made on first
;;;;              use), SCC a bool; ALU opcodes by the generated emitter
;;;;              (gcnspv.lisp), the rest here. The module depends on the
;;;;              trace and the formats only (GW-HASH): what a scalar load
;;;;              reads comes from the table at each draw.
;;;;
;;;; A draw's data (set 1, binding 2: a storage buffer of u32 at a dynamic
;;;; offset, host-vkp-bind-gcn): dwords 0..2047 the vertex stage's table,
;;;; 2048..4095 the fragment stage's: [0..15] the user SGPRs, then a slot
;;;; per scalar load (its dwords) and per vector memory instruction (the
;;;; byte offset of its buffer in this data); the buffers from dword 4096
;;;; (src/isel/pm4vk.lisp copies them from guest memory). RDNA's tables
;;;; keep 32 user SGPRs ([0..31]) and a slot per scalar ALU instruction
;;;; whose operands the walk knows (RDNA's SCALAR VALUES below).
;;;;
;;;; RDNA's scalar values. GCN's scalar ALU opcodes are translated as the
;;;; vector ones are, per invocation, their 64-bit ones dword by dword (lane
;;;; masks). RDNA's 64-bit ones are read as 64-bit values (src/isa/rdna/sem.lisp)
;;;; and its programs compute addresses and descriptors with them (s_bfe_u64,
;;;; s_lshl4_add_u32): what the walk computed from values it knows (user
;;;; data, loads, constants; not EXEC or VCC as a compare or the start left
;;;; them, nor what a vector instruction wrote: GW-VARY) the module takes
;;;; from the table (D, D's high dword, SCC, EXEC); the rest is per
;;;; invocation as GCN's.
;;;;
;;;; Control flow: the walk follows uniform branches (SCC of the scalar
;;;; unit's own values, s_branch: a uniform loop is unrolled); a branch on
;;;; EXEC or VCC (s_cbranch_execz ...) is per invocation: forward a selection
;;;; around what it skips (an s_branch over its target's code: the else) or a
;;;; break out of the loop it is in, back a loop's latch. The trace's
;;;; branches are marked so (GW-KIND) and the translator rebuilds SPIR-V's
;;;; structured constructs from them ("structured control flow" below).
;;;;
;;;; Stage interface:
;;;;   vertex     v0 = VertexIndex; exp pos0 -> Position; exp param N -> location N
;;;;              (RDNA: the NGG start of rdnaspv.lisp, RDNA-NGG-START; exp prim not translated)
;;;;   fragment   VGPRs as SPI_PS_INPUT_ENA lays them out (the barycentrics
;;;;              unused, the position from FragCoord); v_interp_p2/mov of
;;;;              attribute N, channel c -> location SPI_PS_INPUT_CNTL_N's
;;;;              OFFSET (or its default), component c; exp mrt N ->
;;;;              colour target N (compressed: two halves per VGPR), exp mrtz
;;;;              -> FragDepth
;;;;   textures   image_sample* of the k-th sampled image -> set 0 binding k
;;;;              (fragment), 16 + k (vertex)

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(gcn-walk make-gcn-walk gw-n gw-hash gw-failed gw-table gw-tn gw-nbuf gw-buf-addr gw-buf-bytes gw-buf-slot
            gw-nimg gw-img gw-img-shadow gw-stage gw-why gcn-walk-program gw-buf-wr gw-nsto gw-sto gw-sto-wr gw-sgpr
            gcn-xl make-gcn-xl gx-words gx-count gx-failed gx-sh gcnspv-translate amdspv-lane gw-isa gx-isa
            +amd-gfx7+ +amd-gfx10+ amd-user-sgprs
            +gcn-table-dwords+ +gcn-data-buffers+ +gcn-rect-indices+ gx-rect)))

(defconstant +gcn-table-dwords+ 2048)      ; one stage's table
(defconstant +gcn-data-buffers+ 4096)      ; the first dword of the buffers in a draw's data

;;; ---- the ISAs' readings ------------------------------------------------------------------------------

(defun amd-user-sgprs (isa)
  "the user SGPRs at the start of a stage's table"
  (declare (type u8 isa) (ignorable isa))
  (amd-isa-case isa 16 32))

(defun amd-afmt (isa lo hi)
  "the shared family (GFMT) of the instruction LO HI"
  (declare (type u8 isa) (type u32 lo hi) (ignorable isa hi))
  (amd-isa-case isa (gcn-afmt lo) (rdna-afmt lo hi)))

(defun amd-decode (isa lo hi)
  "the opcode index (the ISA's table's) of LO HI, -1 for none"
  (declare (type u8 isa) (type u32 lo hi) (ignorable isa))
  (amd-isa-case isa (gcn-decode* lo hi) (rdna-decode* lo hi)))

(defun amd-dwords (isa lo hi)
  "the dwords of the instruction LO HI with its literal (or extension word)"
  (declare (type u8 isa) (type u32 lo hi) (ignorable isa hi))
  (amd-isa-case isa (gcn-insn-dwords lo) (rdna-dwords* lo hi)))

(defun amd-tail (isa at lo hi)
  "the instruction at AT's literal (RDNA: or its SDWA or DPP word), 0 for none"
  (declare (type u8 isa) (type u32 at lo hi) (ignorable isa hi))
  (amd-isa-case isa (gcn-literal at lo) (rdna-tail-word at lo hi)))

;;; ---- the walk ---------------------------------------------------------------------------------------

(defmacro gw-max () 1024)

(defstruct (gcn-walk (:conc-name gw-))
  (stage 0 :type u8)                    ; 0 vertex, 1 fragment, 2 compute
  (isa 0 :type u8)                      ; +amd-gfx7+, +amd-gfx10+
  ;; RDNA: the SGPRs whose values the walk does not know (a lane mask EXEC or a compare left, what a
  ;; vector instruction wrote), SCC likewise
  (vary (make-array 128 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (128)))
  (scc-vary 0 :type u32)
  (sgpr (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (128)))
  (scc 0 :type u32)
  (n 0 :type u32)                       ; the trace: instructions run, in order
  (addr (make-array 1024 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (1024)))
  (slot (make-array 1024 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (1024)))
  ;; each entry's role in the control flow (+gw-plain+ ...; the branches' targets in SLOT)
  (kind (make-array 1024 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (1024)))
  ;; the per-lane forward branches not reached yet: their targets, innermost last
  (open (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (16)))
  (nopen 0 :type u32)
  (table (make-array 2048 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (2048)))
  (tn 16 :type u32)                     ; the next free table dword
  ;; buffers the vector memory instructions read: address, bytes, the table slot of its offset, format
  (nbuf 0 :type u32)
  (buf-addr (make-array 32 :element-type '(unsigned-byte 64) :initial-element 0) :type (simple-array (unsigned-byte 64) (32)))
  (buf-bytes (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (32)))
  (buf-slot (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (32)))
  (buf-wr (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (32)))     ; stored to
  ;; each trace entry's buffer format (vector memory instructions): dfmt nfmt<<4 stride<<8
  (vfmt (make-array 1024 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (1024)))
  ;; storage images (image_load*, image_store*: compute): their T#s, 8 dwords each; stored to
  (nsto 0 :type u32)
  (sto (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (32)))
  (sto-wr (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (4)))
  ;; images: T# (8 dwords) and S# (4) per sample, 12 dwords each
  (nimg 0 :type u32)
  (img (make-array 192 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (192)))
  (img-shadow (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (16)))
  (hash 0 :type u64)
  (failed 0 :type u32)
  (why 0 :type u32))                    ; 1 too long, 2 a load outside, 3 too many buffers, 4 branches nested
                                        ; too deep, 5 no endpgm, 6 an unknown opcode

;; the trace entries' roles (GW-KIND): a branch per lane (on VCC or EXEC) forward is a selection
;; around what it skips (or a break out of the loop it is in); an s_branch over the code such a
;; branch's target starts is the else of that selection; a branch back (per lane, or an s_branch back
;; out of whose body a per-lane branch breaks) is a loop's latch. A uniform branch (SCC, s_branch) is
;; followed by the walk: a uniform loop is unrolled.
(defconstant +gw-plain+ 0)
(defconstant +gw-select+ 1)             ; s_cbranch_vcc*/exec* forward; SLOT its target
(defconstant +gw-else+ 2)               ; s_branch over the else; SLOT where the selection joins
(defconstant +gw-latch+ 3)              ; a loop's branch back; SLOT the loop's header
(defconstant +gw-followed+ 4)           ; a uniform branch the walk followed (or not): nothing to translate

(defun gw-mix (w v)
  (declare (type gcn-walk w) (type u64 v))
  (setf (gw-hash w) (wrap 64 (* (logxor (gw-hash w) v) #x100000001B3)))
  nil)

(defun gw-src (w src at lo hi)
  "a scalar source operand's value (8 bits; 255 the literal after the instruction at AT of DWORDS)"
  (declare (type gcn-walk w) (type u32 src at lo hi) (ignorable hi))
  (cond ((= src 125) (amd-isa-case (gw-isa w) (aref (gw-sgpr w) 125) 0))   ; RDNA: SGPR_NULL
        ((< src 128) (aref (gw-sgpr w) src))
        ((= src 128) 0)
        ((<= src 192) (- src 128))
        ((<= src 208) (wrap 32 (- 192 src)))
        ((= src 240) #x3F000000) ((= src 241) #xBF000000) ((= src 242) #x3F800000) ((= src 243) #xBF800000)
        ((= src 244) #x40000000) ((= src 245) #xC0000000) ((= src 246) #x40800000) ((= src 247) #xC0800000)
        ((= src 248) (amd-isa-case (gw-isa w) 0 #x3E22F983))                    ; RDNA: 1/(2 pi)
        ((= src 253) (gw-scc w))
        ((= src 255) (amd-tail (gw-isa w) at lo hi))
        (t 0)))

(defun gw-src-hi (w src)
  "the high dword of a 64-bit scalar source"
  (declare (type gcn-walk w) (type u32 src))
  (cond ((< src 127) (aref (gw-sgpr w) (+ src 1)))
        ((and (>= src 193) (<= src 208)) #xFFFFFFFF)
        (t 0)))

(defun gw-set (w d v)
  (declare (type gcn-walk w) (type u32 d v))
  (when (and (< d 128) (amd-isa-case (gw-isa w) t (/= d 125)))
    (setf (aref (gw-sgpr w) d) v))
  nil)

;; the SALU opcodes' semantics evaluated on the walk's values: each 64-bit opcode dword by dword, as
;; the translator does. A shift by a variable count is GW-ASH (bounded: the count from a field of up
;; to 7 bits would make the evaluator's integers 128 bits and more)
(defun gw-ash (a n)
  (declare (type u64 a) (type s32 n))
  (cond ((>= n 64) 0) ((<= n -64) 0) ((>= n 0) (wrap 64 (ash a n))) (t (ash a n))))

(defmacro define-amd-walk-salu ()
  `(progn ,@(when (member :gcn *amdspv-isas*) '((define-gcn-walk-salu)))
          ,@(when (member :rdna *amdspv-isas*) '((define-rdna-walk-salu)))))
(define-amd-walk-salu)

(defun gw-salu-any (w op lo s0 s1 s0h s1h dst d dh)
  "the ISA's scalar opcode OP run (GW-SALU, GW-SALU-RDNA) -> 1, or 0 when it has no semantics"
  (declare (type gcn-walk w) (type s32 op) (type u32 lo s0 s1 s0h s1h dst d dh))
  (amd-isa-case (gw-isa w) (gw-salu w op lo s0 s1 s0h s1h dst d dh) (gw-salu-rdna w op lo s0 s1 s0h s1h dst d dh)))

(defun gw-push (w at slot)
  (declare (type gcn-walk w) (type u32 at slot))
  (when (>= (gw-n w) (gw-max))
    (setf (gw-failed w) 1 (gw-why w) 1)
    (return-from gw-push nil))
  (setf (aref (gw-addr w) (gw-n w)) at (aref (gw-slot w) (gw-n w)) slot (aref (gw-kind w) (gw-n w)) +gw-plain+
        (gw-n w) (+ (gw-n w) 1))
  nil)

(defun gw-mark (w kind)
  "the last entry pushed is a branch of KIND"
  (declare (type gcn-walk w) (type u8 kind))
  (when (> (gw-n w) 0)
    (setf (aref (gw-kind w) (- (gw-n w) 1)) kind)
    (gw-mix w (+ kind 16)))
  nil)

(defun gw-breaks-past (w pc)
  "1 when a per-lane branch not reached yet goes past PC (out of a loop whose latch is at PC)"
  (declare (type gcn-walk w) (type u32 pc))
  (dotimes (i (gw-nopen w) 0)
    (when (> (aref (gw-open w) i) pc) (return-from gw-breaks-past 1))))

(defun gw-buffer (w v0 v1 v2 v3 fmt store)
  "a buffer of the V# V0..V3 read (STORE 1: written) with format FMT -> its table slot. The buffers at
   one address are one (the largest size): what one instruction stores, another reads"
  (declare (type gcn-walk w) (type u32 v0 v1 v2 v3 fmt store) (ignorable v3))
  (let* ((stride (ldb (byte 14 16) v1)) (n (gw-nbuf w)) (slot (gw-tn w))
         (address (logior v0 (ash (ldb (byte 16 0) v1) 32)))
         (bytes (min (* 4 1024 1024) (if (= stride 0) v2 (* stride v2)))))
    (declare (type u64 address) (type u32 stride n slot bytes))
    (setf (aref (gw-vfmt w) (min (gw-n w) 1023)) (logior fmt (ash stride 8)))
    (gw-mix w (logior fmt (ash stride 16) (ash store 31)))
    (dotimes (i n)
      (when (= (aref (gw-buf-addr w) i) address)
        (setf (aref (gw-buf-bytes w) i) (max bytes (aref (gw-buf-bytes w) i))
              (aref (gw-buf-wr w) i) (logior store (aref (gw-buf-wr w) i)))
        (return-from gw-buffer (aref (gw-buf-slot w) i))))
    (when (or (>= n 32) (>= slot +gcn-table-dwords+))
      (setf (gw-failed w) 1 (gw-why w) 3)
      (return-from gw-buffer 0))
    (setf (aref (gw-buf-addr w) n) address (aref (gw-buf-bytes w) n) bytes (aref (gw-buf-slot w) n) slot
          (aref (gw-buf-wr w) n) store (gw-nbuf w) (+ n 1) (gw-tn w) (+ slot 1))
    slot))

(defun gw-storage (w r store)
  "the storage image of the T# in s[R..R+7] (STORE 1: written) -> its number"
  (declare (type gcn-walk w) (type u32 r store))
  (let ((n (gw-nsto w)) (k 0))
    (declare (type u32 n k))
    (setq k n)
    (dotimes (j n)
      (when (and (= k n) (dotimes (i 8 t) (unless (= (aref (gw-sto w) (+ (* 8 j) i)) (aref (gw-sgpr w) (+ r i))) (return nil))))
        (setq k j)))
    (when (= k n)
      (when (>= n 4) (setf (gw-failed w) 1 (gw-why w) 3) (return-from gw-storage 0))
      (dotimes (i 8) (setf (aref (gw-sto w) (+ (* 8 n) i)) (aref (gw-sgpr w) (+ r i))))
      (setf (aref (gw-sto-wr w) n) 0 (gw-nsto w) (+ n 1)))
    (setf (aref (gw-sto-wr w) k) (logior store (aref (gw-sto-wr w) k)))
    ;; the module depends on the image's number and type, its format (DATA_FORMAT, NUM_FORMAT)
    (gw-mix w (logior k (ash store 4) (ash (ldb (byte 4 28) (aref (gw-sgpr w) (+ r 3))) 8)
                      (ash (ldb (byte 10 20) (aref (gw-sgpr w) (+ r 1))) 12)))
    k))

(defun gw-vary-of (w src wide)
  "1 when the scalar operand SRC (and its high dword when WIDE) is not known to the walk (RDNA)"
  (declare (type gcn-walk w) (type u32 src wide))
  (cond ((= src 125) 0)
        ((< src 127) (logior (aref (gw-vary w) src) (if (= wide 1) (aref (gw-vary w) (+ src 1)) 0)))
        ((= src 127) (aref (gw-vary w) 127))
        ((or (= src 251) (= src 252)) 1)              ; VCCZ, EXECZ
        ((= src 253) (gw-scc-vary w))
        (t 0)))

(defun gw-rdna-salu (w op lo s0 s1 dst pc)
  "RDNA's scalar ALU instruction (opcode index OP, operands S0 S1, destination DST; 128 none) after the
   walk ran it: what it wrote is known or not (GW-VARY); a known result into a table slot of 5 dwords (D,
   D's high dword, SCC, EXEC, EXEC's high dword) that the last trace entry takes -> 1, or 0 when the
   table is full"
  (declare (type gcn-walk w) (type s32 op) (type u32 lo s0 s1 dst pc) (ignorable lo pc))
  (let* ((info (amd-isa-case (gw-isa w) 0 (rdna-salu-info op))) (wide (if (logbitp 1 info) 1 0))
         (v (logior (if (logbitp 0 info) 0 1) (gw-vary-of w s0 wide) (gw-vary-of w s1 wide)
                    (if (and (logbitp 3 info) (= (gw-scc-vary w) 1)) 1 0)
                    (if (logbitp 4 info) (logior (aref (gw-vary w) 126) (aref (gw-vary w) 127)) 0)
                    (if (logbitp 6 info) (aref (gw-vary w) 106) 0))))
    (declare (type u32 info wide v))
    (when (< dst 128)
      (setf (aref (gw-vary w) dst) v)
      (when (and (= wide 1) (< dst 127)) (setf (aref (gw-vary w) (+ dst 1)) v)))
    (when (logbitp 2 info) (setf (gw-scc-vary w) v))
    (when (logbitp 5 info) (setf (aref (gw-vary w) 126) v (aref (gw-vary w) 127) v))
    (gw-mix w (+ v 32))
    (when (= v 0)
      (let ((slot (gw-tn w)))
        (declare (type u32 slot))
        (when (> (+ slot 5) +gcn-table-dwords+) (setf (gw-failed w) 1 (gw-why w) 1) (return-from gw-rdna-salu 0))
        (setf (aref (gw-table w) slot) (if (< dst 128) (aref (gw-sgpr w) dst) 0)
              (aref (gw-table w) (+ slot 1)) (if (< dst 127) (aref (gw-sgpr w) (+ dst 1)) 0)
              (aref (gw-table w) (+ slot 2)) (gw-scc w)
              (aref (gw-table w) (+ slot 3)) (aref (gw-sgpr w) 126)
              (aref (gw-table w) (+ slot 4)) (aref (gw-sgpr w) 127)
              (gw-tn w) (+ slot 5)
              (aref (gw-slot w) (- (gw-n w) 1)) slot))))
  1)

(defun gcn-walk-program (w address)
  "walk the program at ADDRESS with the user SGPRs already in W's registers and table -> 1, or 0 (gw-why)"
  (declare (type gcn-walk w) (type u32 address))
  (setf (gw-n w) 0 (gw-tn w) (amd-user-sgprs (gw-isa w)) (gw-nbuf w) 0 (gw-nimg w) 0 (gw-nsto w) 0 (gw-failed w) 0
        (gw-why w) 0 (gw-scc w) 0 (gw-nopen w) 0 (gw-scc-vary w) 0
        (gw-hash w) #xCBF29CE484222325
        (aref (gw-sgpr w) 126) 1 (aref (gw-sgpr w) 127) 0 (aref (gw-sgpr w) 106) 0 (aref (gw-sgpr w) 107) 0)
  (dotimes (i 128) (setf (aref (gw-vary w) i) 0))
  (setf (aref (gw-vary w) 126) 1 (aref (gw-vary w) 127) 1)
  (gw-mix w (gw-stage w))
  (let ((pc address) (steps 0) (isa (gw-isa w)))
    (declare (type u32 pc steps) (type u8 isa))
    (loop
      (when (or (= (gw-failed w) 1) (>= steps 4096))
        (when (>= steps 4096) (setf (gw-why w) 5))
        (return-from gcn-walk-program 0))
      (setq steps (+ steps 1))
      (let* ((lo (mem-read 32 pc :le)) (hi (mem-read 32 (+ pc 4) :le))
             (op (amd-decode isa lo hi)) (f (amd-afmt isa lo hi))
             (size (amd-dwords isa lo hi)) (next (wrap 32 (+ pc (* 4 size)))) (slot 0))
        (declare (type u32 lo hi size next slot f) (type s32 op))
        ;; the per-lane branches that land here are joined
        (loop while (and (> (gw-nopen w) 0) (= (aref (gw-open w) (- (gw-nopen w) 1)) pc))
              do (setf (gw-nopen w) (- (gw-nopen w) 1)))
        (gw-mix w lo)
        (dotimes (i (- size 1)) (gw-mix w (mem-read 32 (+ pc (* 4 (+ i 1))) :le)))
        (cond
          ((and (< op 0) (/= f (gfmt exp))) (setf (gw-failed w) 1 (gw-why w) 6) (return-from gcn-walk-program 0))   ; EXP has no opcode
          ;; scalar loads: their values into the table
          ((= f (gfmt smem))
           (let* ((o (amd-isa-case isa (gcn-smem-op lo) (rdna-smem-op lo)))
                  (n (case (logand o 7) (0 1) (1 2) (2 4) (3 8) (otherwise 16)))
                  (base (amd-isa-case isa (gcn-smem-base lo) (rdna-smem-base lo)))
                  (dst (amd-isa-case isa (gcn-smem-dst lo) (rdna-smem-dst lo)))
                  (off (amd-isa-case isa (gcn-smem-offset lo (gcn-literal pc lo) (gw-sgpr w)) (rdna-smem-offset hi (gw-sgpr w))))
                  (at (wrap 32 (+ (aref (gw-sgpr w) base) off))))
             (declare (type u32 o n base dst off at))
             (if (> o 12)
                 (setq slot 0)            ; s_dcache_inv, s_memtime: nothing to load
                 (progn
                   (when (> (+ (gw-tn w) n) +gcn-table-dwords+)
                     (setf (gw-failed w) 1 (gw-why w) 1) (return-from gcn-walk-program 0))
                   (setq slot (gw-tn w))
                   ;; AT is taken before the loads: the destination may be the base's own SGPRs
                   ;; (s_buffer_load_dwordx4 s[0:3], s[0:3]); s_buffer_load reads from the V#'s base
                   ;; (its dword 0) with no range check
                   (dotimes (i n)
                     (let ((v (mem-read 32 (wrap 32 (+ at (* 4 i))) :le)))
                       (setf (aref (gw-table w) (+ slot i)) v)
                       (gw-set w (+ dst i) v)
                       (when (< (+ dst i) 128) (setf (aref (gw-vary w) (+ dst i)) 0))))
                   (setf (gw-tn w) (+ slot n))))
             (gw-push w pc slot)
             (setq pc next)))
          ((= f (gfmt sopp))
           (let ((o (ldb (byte 7 16) lo)) (target (wrap 32 (+ pc 4 (* 4 (sext 16 (ldb (byte 16 0) lo)))))))
             (declare (type u32 o target))
             (gw-push w pc target)
             (cond ((= o 1) (return-from gcn-walk-program (if (= (gw-failed w) 0) 1 0)))
                   ((= o 2)
                    (let ((top (if (> (gw-nopen w) 0) (aref (gw-open w) (- (gw-nopen w) 1)) 0)))
                      (declare (type u32 top))
                      (cond ((and (> target pc) (= top next) (> target next))
                             ;; over the code the innermost per-lane branch goes to: its else, joining at TARGET
                             (gw-mark w +gw-else+)
                             (setf (aref (gw-open w) (- (gw-nopen w) 1)) target)
                             (setq pc next))
                            ((and (<= target pc) (= (gw-breaks-past w pc) 1))
                             ;; back, with lanes leaving the body: a loop per lane
                             (gw-mark w +gw-latch+)
                             (setq pc next))
                            (t (gw-mark w +gw-followed+) (setq pc target)))))
                   ((or (= o 4) (= o 5))
                    (gw-mark w +gw-followed+)
                    (if (= (gw-scc w) (- o 4)) (setq pc target) (setq pc next)))
                   ((and (>= o 6) (<= o 9))
                    ;; on EXEC or VCC: per lane; forward a selection (or a break), back a loop
                    (if (<= target pc)
                        (gw-mark w +gw-latch+)
                        (progn
                          (when (>= (gw-nopen w) 16)
                            (setf (gw-failed w) 1 (gw-why w) 4) (return-from gcn-walk-program 0))
                          (gw-mark w +gw-select+)
                          (setf (aref (gw-open w) (gw-nopen w)) target (gw-nopen w) (+ (gw-nopen w) 1))))
                    (setq pc next))
                   (t (setq pc next)))))
          ((= f (gfmt sop1))
           (let* ((o (ldb (byte 8 8) lo)) (s (ldb (byte 8 0) lo)) (d (ldb (byte 7 16) lo)))
             (declare (type u32 o s d))
             (gw-push w pc 0)
             (cond ((= o 31) (gw-set w d next) (gw-set w (+ d 1) 0) (setq pc next))                ; s_getpc_b64
                   ((= o 33) (let ((to (aref (gw-sgpr w) s)))                                        ; s_swappc_b64
                               (gw-set w d next) (gw-set w (+ d 1) 0) (setq pc to)))
                   ((= o 32) (setq pc (aref (gw-sgpr w) s)))                                         ; s_setpc_b64
                   (t (let ((done (gw-salu-any w op lo (gw-src w s pc lo hi) 0 (gw-src-hi w s) 0 d
                                               (if (< d 128) (aref (gw-sgpr w) d) 0) (if (< d 127) (aref (gw-sgpr w) (+ d 1)) 0))))
                        (declare (type u32 done) (ignorable done))
                        (amd-isa-case isa nil (gw-rdna-salu w op lo (if (= done 1) s 251) 128 d pc)))
                      (setq pc next)))))
          ((or (= f (gfmt sop2)) (= f (gfmt sopc)) (= f (gfmt sopk)))
           (let* ((k (= f (gfmt sopk))) (c (= f (gfmt sopc)))
                  (d (if c 128 (ldb (byte 7 16) lo)))
                  (s0 (ldb (byte 8 0) lo)) (s1 (ldb (byte 8 8) lo)))
             (declare (type u32 d s0 s1))
             (gw-push w pc 0)
             (let ((done (gw-salu-any w op lo (if k 0 (gw-src w s0 pc lo hi)) (if k 0 (gw-src w s1 pc lo hi))
                                      (if k 0 (gw-src-hi w s0)) (if k 0 (gw-src-hi w s1)) d
                                      (if (< d 128) (aref (gw-sgpr w) d) 0) (if (< d 127) (aref (gw-sgpr w) (+ d 1)) 0))))
               (declare (type u32 done) (ignorable done))
               ;; SOPK reads its destination (s_addk, s_cmpk)
               (amd-isa-case isa nil (gw-rdna-salu w op lo (if (= done 1) (if k (if c 128 d) s0) 251) (if k 128 s1) d pc)))
             (setq pc next)))
          ;; vector memory: the buffer each reads, its format; images: their descriptors
          ((or (= f (gfmt mubuf)) (= f (gfmt mtbuf)))
           (let* ((r (* 4 (ldb (byte 5 16) hi)))
                  (v0 (aref (gw-sgpr w) r)) (v1 (aref (gw-sgpr w) (+ r 1))) (v2 (aref (gw-sgpr w) (+ r 2)))
                  (v3 (aref (gw-sgpr w) (+ r 3)))
                  (fmt (if (= f (gfmt mtbuf))
                           (amd-isa-case isa (gcn-mtbuf-fmt lo) (rdna-mtbuf-fmt lo))
                           (amd-isa-case isa (gcn-vsharp-fmt v3) (rdna-vsharp-fmt v3))))
                  (o (if (= f (gfmt mtbuf)) (amd-isa-case isa (gcn-mtbuf-op lo hi) (rdna-mtbuf-op lo hi)) (ldb (byte 7 18) lo)))
                  (store (if (or (and (>= o 4) (<= o 7)) (and (/= f (gfmt mtbuf)) (>= o 24) (<= o 31))) 1 0)))
             (declare (type u32 r v0 v1 v2 v3 fmt o store))
             (gw-push w pc (gw-buffer w v0 v1 v2 v3 fmt store))
             (setq pc next)))
          ((and (= f (gfmt mimg)) (= (ldb (byte 7 18) lo) 14))
           ;; image_get_resinfo: the T#'s sizes into the table (width, height, depth or slices, levels),
           ;; the translator shifts them by the lane's level
           (let* ((r (* 4 (ldb (byte 5 16) hi))) (ty (ldb (byte 4 28) (aref (gw-sgpr w) (+ r 3)))) (slot (gw-tn w)))
             (declare (type u32 r ty slot))
             (when (> (+ slot 4) +gcn-table-dwords+) (setf (gw-failed w) 1 (gw-why w) 1) (return-from gcn-walk-program 0))
             (dotimes (i 4)
               (setf (aref (gw-table w) (+ slot i))
                     (amd-isa-case isa (gcn-tsharp-size (gw-sgpr w) r i) (rdna-tsharp-size (gw-sgpr w) r i))))
             (setf (gw-tn w) (+ slot 4))
             (gw-mix w (ash ty 8))
             (gw-push w pc slot)
             (setq pc next)))
          ((and (= f (gfmt mimg)) (< (ldb (byte 7 18) lo) 16))
           ;; image_load*, image_store*: a storage image (no sampler)
           (let ((o (ldb (byte 7 18) lo)))
             (declare (type u32 o))
             (gw-push w pc (gw-storage w (* 4 (ldb (byte 5 16) hi)) (if (and (>= o 8) (<= o 13)) 1 0)))
             (setq pc next)))
          ((= f (gfmt mimg))
           ;; the T# and S# as an image of the draw: one per different pair (and depth compare or not)
           (let* ((r (* 4 (ldb (byte 5 16) hi))) (s (* 4 (ldb (byte 5 21) hi))) (n (gw-nimg w))
                  (o (ldb (byte 7 18) lo)) (shadow (if (and (>= o 40) (<= o 47)) 1 0)))
             (declare (type u32 r s n o shadow))
             (when (>= n 16) (setf (gw-failed w) 1 (gw-why w) 3) (return-from gcn-walk-program 0))
             (dotimes (i 8) (setf (aref (gw-img w) (+ (* 12 n) i)) (aref (gw-sgpr w) (+ r i))))
             (dotimes (i 4) (setf (aref (gw-img w) (+ (* 12 n) 8 i)) (aref (gw-sgpr w) (+ s i))))
             (setf (aref (gw-img-shadow w) n) shadow)
             (let ((same n))
               (declare (type u32 same))
               (dotimes (k n)
                 (when (and (= same n) (= (aref (gw-img-shadow w) k) shadow)
                            (dotimes (i 12 t)
                              (unless (= (aref (gw-img w) (+ (* 12 k) i)) (aref (gw-img w) (+ (* 12 n) i)))
                                (return nil))))
                   (setq same k)))
               (when (= same n) (setf (gw-nimg w) (+ n 1)))
               ;; the module depends on the image's type (its dimensionality)
               (gw-mix w (logior same (ash (ldb (byte 4 28) (aref (gw-img w) (+ (* 12 same) 3))) 8)))
               (gw-push w pc same))
             (setq pc next)))
          (t
           ;; VALU, VINTRP, EXP, DS: the scalar unit only sees a VOP3/VOPC compare's lane bits in its own
           ;; registers (RDNA: not known to the walk)
           (amd-isa-case isa nil
                         (let ((d (rdna-valu-sdst f lo (rdna-tail-word pc lo hi))))
                           (declare (type u32 d))
                           (when (< d 127) (setf (aref (gw-vary w) d) 1 (aref (gw-vary w) (+ d 1)) 1))))
           (gw-push w pc 0)
           (setq pc next))))))
  1)

;;; ---- the translator's registers -------------------------------------------------------------------

(defmacro define-gx-var (name accessor)
  `(defun ,name (x i)
     (declare (type gcn-xl x) (type u32 i))
     (when (= (aref (,accessor x) i) 0)
       (setf (aref (,accessor x) i)
             (isa.spirv::spv-op-in (gx-m x) :types OpVariable (gx-p-priv-u32 x) :new 'Private (gx-c x 0))))
     (aref (,accessor x) i)))
(define-gx-var gx-svar gx-sgpr-var)
(define-gx-var gx-vvar gx-vgpr-var)

(defun gx-sgpr (x i)
  "SGPR I's value (u32 id)"
  (declare (type gcn-xl x) (type u32 i))
  (isa.spirv:spv-op (gx-m x) OpLoad (gx-tu x) :new (gx-svar x (logand i 127))))


(defun gx-write-sgpr (x i v)
  (declare (type gcn-xl x) (type u32 i v))
  (when (and (< i 128) (amd-isa-case (gx-isa x) t (/= i 125)))        ; RDNA: SGPR_NULL's writes dropped
    (isa.spirv:spv-op (gx-m x) OpStore (gx-svar x i) v))
  nil)

(defun gx-vgpr-get (x i)
  (declare (type gcn-xl x) (type u32 i))
  (isa.spirv:spv-op (gx-m x) OpLoad (gx-tu x) :new (gx-vvar x (logand i 255))))

(defun gx-lane-of (x v)
  "this lane's bit of the lane mask V (u32 id: bit 0) as a bool"
  (declare (type gcn-xl x) (type u32 v))
  (gx-b-of-u x (isa.spirv:spv-op (gx-m x) OpBitwiseAnd (gx-tu x) :new v (gx-c x 1))))

(defun gx-lane (x i)
  "this lane's bit of the mask in SGPR I (VCC 106, EXEC 126)"
  (declare (type gcn-xl x) (type u32 i))
  (gx-lane-of x (gx-sgpr x i)))

(defun gx-scc (x)
  (declare (type gcn-xl x))
  (when (= (gx-scc-id x) 0)
    (setf (gx-scc-id x) (isa.spirv::spv-op-in (gx-m x) :types OpVariable (isa.spirv::sps-p-priv-bool (gx-sh x)) :new 'Private
                                    (gx-bool x 0))))
  (isa.spirv:spv-op (gx-m x) OpLoad (gx-tb x) :new (gx-scc-id x)))


(defun gx-write-scc (x b)
  (declare (type gcn-xl x) (type u32 b))
  (gx-scc x)
  (isa.spirv:spv-op (gx-m x) OpStore (gx-scc-id x) b)
  nil)

(defun gx-write-vgpr (x i v)
  "VGPR I := V where the lane's EXEC bit is set"
  (declare (type gcn-xl x) (type u32 i v))
  (let ((old (gx-vgpr-get x i)))
    (isa.spirv:spv-op (gx-m x) OpStore (gx-vvar x (logand i 255))
            (isa.spirv:spv-op (gx-m x) OpSelect (gx-tu x) :new (gx-lane x 126) v old)))
  nil)

;;; ---- operands ---------------------------------------------------------------------------------------

(defun gx-operand (x src half)
  "the value of a 9-bit source operand (u32 id); HALF 1: a 64-bit operand's high dword"
  (declare (type gcn-xl x) (type u32 src half))
  (cond ((>= src 256) (gx-vgpr-get x (- src 256)))
        ((and (= src 125) (= half 0)) (amd-isa-case (gx-isa x) (gx-sgpr x 125) (gx-c x 0)))   ; RDNA: SGPR_NULL
        ((< src 128) (gx-sgpr x (+ src half)))
        ((= half 1) (gx-c x (if (and (>= src 193) (<= src 208)) #xFFFFFFFF 0)))
        ((= src 128) (gx-c x 0))
        ((<= src 192) (gx-c x (- src 128)))
        ((<= src 208) (gx-c x (wrap 32 (- 192 src))))
        ((and (>= src 240) (<= src 247))
         (gx-c x (case src (240 #x3F000000) (241 #xBF000000) (242 #x3F800000) (243 #xBF800000)
                   (244 #x40000000) (245 #xC0000000) (246 #x40800000) (otherwise #xC0800000))))
        ((= src 251) (gx-u-of-b x (isa.spirv:spv-op (gx-m x) OpLogicalNot (gx-tb x) :new (gx-lane x 106))))   ; VCCZ
        ((= src 252) (gx-u-of-b x (isa.spirv:spv-op (gx-m x) OpLogicalNot (gx-tb x) :new (gx-lane x 126))))   ; EXECZ
        ((= src 248) (gx-c x (amd-isa-case (gx-isa x) 0 #x3E22F983)))                          ; RDNA: 1/(2 pi)
        ((= src 253) (gx-u-of-b x (gx-scc x)))
        ((= src 255) (gx-c x (gx-literal x)))
        (t (gx-c x 0))))

(defun gx-src-field (x i)
  "the operand number of source I of the instruction being translated"
  (declare (type gcn-xl x) (type u32 i))
  (let* ((f (gx-fmt x)) (lo (gx-lo x)) (hi (gx-hi x))
         (sdwa (amd-isa-case (gx-isa x) #xFFFF (rdna-sdwa-src f lo (gx-literal x) i))))
    (declare (type u32 f lo hi sdwa))
    (cond ((/= sdwa #xFFFF) sdwa)                     ; RDNA: SDWA's sources
          ((or (= f (gfmt vop2)) (= f (gfmt vopc)))
           (if (= i 0) (ldb (byte 9 0) lo) (+ 256 (ldb (byte 8 9) lo))))
          ((= f (gfmt vop1)) (ldb (byte 9 0) lo))
          ((or (= f (gfmt vop3a)) (= f (gfmt vop3b)))
           (case i (0 (ldb (byte 9 0) hi)) (1 (ldb (byte 9 9) hi)) (otherwise (ldb (byte 9 18) hi))))
          ((or (= f (gfmt sop2)) (= f (gfmt sopc))) (if (= i 0) (ldb (byte 8 0) lo) (ldb (byte 8 8) lo)))
          ((= f (gfmt sop1)) (ldb (byte 8 0) lo))
          (t 128))))

(defun gx-src (x i half)
  "source I (u32 id)"
  (declare (type gcn-xl x) (type u32 i half))
  (if (and (= (gx-fmt x) (gfmt vop2)) (= i 2))
      (gx-vgpr-get x (ldb (byte 8 17) (gx-lo x)))            ; v_mac's accumulator
      (gx-operand x (gx-src-field x i) half)))

(defun gx-srcf (x i)
  "source I as a float (f32 id), VOP3's abs and neg applied"
  (declare (type gcn-xl x) (type u32 i))
  (let ((v (gx-f-of-u x (gx-src x i 0))) (vop3 (= (gx-fmt x) (gfmt vop3a)))
        (mods (amd-isa-case (gx-isa x) #xFFFF (rdna-sdwa-mods (gx-fmt x) (gx-lo x) (gx-literal x) i))))
    (declare (type u32 mods))
    (unless (= mods #xFFFF)                           ; RDNA: SDWA's ABS and NEG
      (when (logbitp 0 mods) (setq v (gx-ext x "FABS" (gx-tf x) v)))
      (when (logbitp 1 mods) (setq v (isa.spirv:spv-op (gx-m x) OpFNegate (gx-tf x) :new v)))
      (return-from gx-srcf v))
    (when (and vop3 (logbitp i (ldb (byte 3 8) (gx-lo x))))
      (setq v (gx-ext x "FABS" (gx-tf x) v)))
    (when (and (or vop3 (= (gx-fmt x) (gfmt vop3b))) (logbitp i (ldb (byte 3 29) (gx-hi x))))
      (setq v (isa.spirv:spv-op (gx-m x) OpFNegate (gx-tf x) :new v)))
    v))

(defun gx-dold (x half)
  "the destination's value before (v_mac_f32's D, s_cmov's)"
  (declare (type gcn-xl x) (type u32 half))
  (let ((f (gx-fmt x)) (lo (gx-lo x)))
    (cond ((or (= f (gfmt vop2)) (= f (gfmt vop1))) (gx-vgpr-get x (ldb (byte 8 17) lo)))
          ((or (= f (gfmt vop3a)) (= f (gfmt vop3b))) (gx-vgpr-get x (ldb (byte 8 0) lo)))
          (t (gx-sgpr x (+ (ldb (byte 7 16) lo) half))))))

(defun gx-compare-p (x)
  (declare (type gcn-xl x))
  (or (= (gx-fmt x) (gfmt vopc))
      (and (or (= (gx-fmt x) (gfmt vop3a)) (= (gx-fmt x) (gfmt vop3b)))
           (< (amd-isa-case (gx-isa x) (gcn-vop3-op (gx-lo x)) (rdna-vop3-op (gx-lo x))) 256))))

(defun gx-vcc-in (x)
  "the lane's bit of the mask an opcode reads as VCC: VOP3's S2 (v_cndmask_b32's, a carry's in), else VCC"
  (declare (type gcn-xl x))
  (if (or (= (gx-fmt x) (gfmt vop3a)) (= (gx-fmt x) (gfmt vop3b)))
      (gx-lane-of x (gx-operand x (ldb (byte 9 18) (gx-hi x)) 0))
      (gx-lane x 106)))

(defun gx-write-d (x v bool half)
  "the destination := V (u32 id, or a bool id when BOOL: a compare's lane bit)"
  (declare (type gcn-xl x) (type u32 v bool half))
  (let ((f (gx-fmt x)) (lo (gx-lo x)))
    (cond ((gx-compare-p x)
           ;; the lane's bit, cleared where EXEC's is: VCC (VOPC) or VOP3's SGPR pair
           (let* ((b (if (= bool 1) v (gx-b-of-u x v)))
                  (bit (gx-u-of-b x (isa.spirv:spv-op (gx-m x) OpLogicalAnd (gx-tb x) :new b (gx-lane x 126))))
                  (sd (amd-isa-case (gx-isa x) #xFFFF (rdna-sdwa-sdst f lo (gx-literal x))))
                  (d (cond ((/= sd #xFFFF) sd) ((= f (gfmt vopc)) 106) (t (ldb (byte 8 0) lo)))))
             (gx-write-sgpr x d bit)
             (gx-write-sgpr x (+ d 1) (gx-c x 0))))
          ((or (= f (gfmt vop2)) (= f (gfmt vop1)))
           (gx-write-vgpr x (ldb (byte 8 17) lo) (if (= bool 1) (gx-u-of-b x v) v)))
          ((or (= f (gfmt vop3a)) (= f (gfmt vop3b)))
           (let ((r (if (= bool 1) (gx-u-of-b x v) v)))
             ;; VOP3a's output modifier (OMOD [60:59]: 1 x2, 2 x4, 3 /2), then its clamp (to [0, 1]), on a
             ;; float result (the order of shadPS4's frontend/translate/translate.cpp SetDst [SHADPS4])
             (let ((omod (ldb (byte 2 27) (gx-hi x))))
               (when (and (= f (gfmt vop3a)) (= bool 0) (/= omod 0))
                 (setq r (gx-u-of-f x (isa.spirv:spv-op (gx-m x) OpFMul (gx-tf x) :new (gx-f-of-u x r)
                                                        (gx-cf x (case omod (1 #x40000000) (2 #x40800000)
                                                                   (otherwise #x3F000000))))))))
             (when (and (= f (gfmt vop3a)) (= (amd-isa-case (gx-isa x) (gcn-vop3-clamp lo) (rdna-vop3-clamp lo)) 1))
               (setq r (gx-u-of-f x (gx-ext x "FCLAMP" (gx-tf x) (gx-f-of-u x r)
                                                          (gx-cf x 0) (gx-cf x #x3F800000)))))
             (gx-write-vgpr x (ldb (byte 8 0) lo) r)))
          (t (gx-write-sgpr x (+ (ldb (byte 7 16) lo) half) (if (= bool 1) (gx-u-of-b x v) v)))))
  nil)

(defun gx-write-vcc (x b)
  "a carry: VCC (VOP2) or VOP3b's SDST pair"
  (declare (type gcn-xl x) (type u32 b))
  (let ((d (if (= (gx-fmt x) (gfmt vop3b)) (ldb (byte 7 8) (gx-lo x)) 106)))
    (gx-write-sgpr x d (gx-u-of-b x (isa.spirv:spv-op (gx-m x) OpLogicalAnd (gx-tb x) :new b (gx-lane x 126))))
    (gx-write-sgpr x (+ d 1) (gx-c x 0)))
  nil)

;; carries and overflows of 32-bit sums (the core's carry-out, borrow-out, add-/sub-overflow), as bools
(defun gx-carry-out (x a b &optional (c 0))
  (declare (type gcn-xl x) (type u32 a b c))
  (let* ((m (gx-m x)) (s (isa.spirv:spv-op m OpIAdd (gx-tu x) :new a b))
         (c1 (isa.spirv:spv-op m OpULessThan (gx-tb x) :new s a)))
    (if (= c 0) c1
        (let ((t2 (isa.spirv:spv-op m OpIAdd (gx-tu x) :new s (gx-u-of-b x (gx-b-of-u x c)))))
          (isa.spirv:spv-op m OpLogicalOr (gx-tb x) :new c1 (isa.spirv:spv-op m OpULessThan (gx-tb x) :new t2 s))))))
(defun gx-borrow-out (x a b &optional (c 0))
  (declare (type gcn-xl x) (type u32 a b c))
  (let* ((m (gx-m x)) (b1 (isa.spirv:spv-op m OpULessThan (gx-tb x) :new a b)))
    (if (= c 0) b1
        (isa.spirv:spv-op m OpLogicalOr (gx-tb x) :new b1
                (isa.spirv:spv-op m OpULessThan (gx-tb x) :new (isa.spirv:spv-op m OpISub (gx-tu x) :new a b) (gx-u-of-b x (gx-b-of-u x c)))))))
(defun gx-add-overflow (x a b)
  (declare (type gcn-xl x) (type u32 a b))
  (let* ((m (gx-m x)) (r (isa.spirv:spv-op m OpIAdd (gx-tu x) :new a b))
         (o (isa.spirv:spv-op m OpBitwiseAnd (gx-tu x) :new (isa.spirv:spv-op m OpBitwiseXor (gx-tu x) :new a r)
                    (isa.spirv:spv-op m OpBitwiseXor (gx-tu x) :new b r))))
    (isa.spirv:spv-op m OpSLessThan (gx-tb x) :new o (gx-c x 0))))
(defun gx-sub-overflow (x a b)
  (declare (type gcn-xl x) (type u32 a b))
  (let* ((m (gx-m x)) (r (isa.spirv:spv-op m OpISub (gx-tu x) :new a b))
         (o (isa.spirv:spv-op m OpBitwiseAnd (gx-tu x) :new (isa.spirv:spv-op m OpBitwiseXor (gx-tu x) :new a b)
                    (isa.spirv:spv-op m OpBitwiseXor (gx-tu x) :new a r))))
    (isa.spirv:spv-op m OpSLessThan (gx-tb x) :new o (gx-c x 0))))

(defmacro define-amd-lanes ()
  `(progn ,@(when (member :gcn *amdspv-isas*) '((define-amdspv-lanes gcnspv :gcn)))
          ,@(when (member :rdna *amdspv-isas*) '((define-amdspv-lanes rdnaspv :rdna)))))
(define-amd-lanes)

(defun amdspv-lane (x op)
  "the lane emitter of X's ISA for opcode index OP -> 1, or 0 when it has no semantics covered"
  (declare (type gcn-xl x) (type s32 op))
  (amd-isa-case (gx-isa x) (gcnspv-lane x op) (rdnaspv-lane x op)))

(declaim (type (simple-array u32 (4)) *gx-c4*))
(defparameter *gx-c4* (make-array 4 :element-type 'u32 :initial-element 0))

;;; ---- structured control flow ------------------------------------------------------------------------
;;;
;;; The walk's trace is in program order with each branch's role marked (+gw-select+ ...); SPIR-V
;;; wants its control flow structured (selections and loops with their merge blocks declared). The
;;; constructs are recovered from the trace the way shadPS4's structurizer recovers them from GCN
;;; (src/shader_recompiler/frontend/structured_control_flow.cpp [SHADPS4], itself after yuzu's):
;;; a forward conditional goto becomes an if around what it skips, an s_branch over the target's
;;; code its else, a backward goto the loop around its target..latch, a forward goto out of that
;;; loop a break; the goto-elimination transformations of Erosa and Hendren [ERH94] (moving a goto
;;; outward or inward until it is a sibling of its label) are what shadPS4 applies to the general
;;; case. Here only the forms a compiler emits are taken (the nesting checked: anything else fails the
;;; translation, gx-failed #x10000 + why); the goto movements are not done.
;;;
;;; [ERH94] A. M. Erosa and L. J. Hendren, "Taming Control Flow: A Structured Approach to Eliminating
;;;         Goto Statements", ICCL 1994 (docs/refs.md), as shadPS4's structured_control_flow.cpp cites it.
;;;
;;; A loop's latch also counts its iterations and leaves after 2^16 (a GPU that never returns from a
;;; draw is lost to the device; what the lane-local model misreads must not hang it).

(defmacro gx-loop-cap () 65536)
(defconstant +gx-sel+ 0)
(defconstant +gx-loop+ 1)

(declaim (type (simple-array u32 (1024)) *gx-end* *gx-latch-of*)
         (type (simple-array u32 (16)) *gx-c-kind* *gx-c-end* *gx-c-merge* *gx-c-else* *gx-c-cont* *gx-c-head*
               *gx-c-has-else* *gx-c-count*))
(defparameter *gx-end* (make-array 1024 :element-type 'u32 :initial-element 0))       ; where a branch's construct ends
(defparameter *gx-latch-of* (make-array 1024 :element-type 'u32 :initial-element 0))  ; a loop header's latch + 1
(defparameter *gx-c-kind* (make-array 16 :element-type 'u32 :initial-element 0))      ; the open constructs
(defparameter *gx-c-end* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *gx-c-merge* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *gx-c-else* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *gx-c-cont* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *gx-c-head* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *gx-c-has-else* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *gx-c-count* (make-array 16 :element-type 'u32 :initial-element 0))

(defun gx-find-after (w i address)
  "the first trace index after I at ADDRESS, or the trace's length"
  (declare (type gcn-walk w) (type u32 i address))
  (let ((k (+ i 1)))
    (declare (type u32 k))
    (loop while (and (< k (gw-n w)) (/= (aref (gw-addr w) k) address)) do (setq k (+ k 1)))
    k))

(defun gx-plan (w)
  "each branch's construct: *GX-END* of selections and elses, *GX-LATCH-OF* of loop headers -> 0, or why it
   is not structured (1 a latch whose header is not in the trace, 2 two latches of one header)"
  (declare (type gcn-walk w))
  (dotimes (k (gw-n w)) (setf (aref *gx-latch-of* k) 0 (aref *gx-end* k) 0))
  (dotimes (k (gw-n w))
    (let ((kind (aref (gw-kind w) k)) (target (aref (gw-slot w) k)))
      (cond ((or (= kind +gw-select+) (= kind +gw-else+))
             (setf (aref *gx-end* k) (gx-find-after w k target)))
            ((= kind +gw-latch+)
             (let ((h k))
               (declare (type u32 h))
               (loop while (and (> h 0) (/= (aref (gw-addr w) (- h 1)) target)) do (setq h (- h 1)))
               (when (= h 0) (return-from gx-plan 1))
               (setq h (- h 1))
               (unless (= (aref *gx-latch-of* h) 0) (return-from gx-plan 2))
               (setf (aref *gx-latch-of* h) (+ k 1)))))))
  0)

(defun gx-lane-taken (x o)
  "whether the per-lane branch s_cbranch_* (SOPP opcode O: 6 vccz, 7 vccnz, 8 execz, 9 execnz; 2 s_branch)
   is taken for this lane (a bool id)"
  (declare (type gcn-xl x) (type u32 o))
  (if (= o 2)
      (gx-bool x 1)
      (let ((c (if (<= o 7) (gx-lane x 106) (gx-lane x 126))))
        (if (or (= o 6) (= o 8)) (isa.spirv:spv-op (gx-m x) OpLogicalNot (gx-tb x) :new c) c))))

(defun gx-close (x depth)
  "end the innermost construct (a selection) at DEPTH"
  (declare (type gcn-xl x) (type u32 depth))
  (let ((sh (gx-sh x)) (d (- depth 1)))
    (declare (type u32 d))
    (when (= (aref *gx-c-has-else* d) 0)
      (isa.spirv::sps-branch sh (aref *gx-c-else* d))
      (isa.spirv::sps-label sh (aref *gx-c-else* d)))
    (isa.spirv::sps-branch sh (aref *gx-c-merge* d))
    (isa.spirv::sps-label sh (aref *gx-c-merge* d)))
  nil)

(defun gx-open (x kind end)
  "a new construct of KIND ending at trace index END; its labels made -> its depth index"
  (declare (type gcn-xl x) (type u32 kind end))
  (let ((d (gx-depth x)) (m (gx-m x)))
    (declare (type u32 d))
    (setf (aref *gx-c-kind* d) kind (aref *gx-c-end* d) end (aref *gx-c-has-else* d) 0
          (aref *gx-c-merge* d) (isa.spirv::spv-id m) (aref *gx-c-else* d) (isa.spirv::spv-id m)
          (aref *gx-c-cont* d) (isa.spirv::spv-id m) (aref *gx-c-head* d) (isa.spirv::spv-id m)
          (gx-depth x) (+ d 1))
    d))

(defun gx-innermost-loop (x)
  "the depth index of the innermost open loop + 1, 0 for none"
  (declare (type gcn-xl x))
  (let ((d (gx-depth x)))
    (declare (type u32 d))
    (loop while (and (> d 0) (/= (aref *gx-c-kind* (- d 1)) +gx-loop+)) do (setq d (- d 1)))
    d))

(defun gx-branch (x w k o)
  "the per-lane branch at trace index K (SOPP opcode O) as its construct -> 0, or why not (3 nested
   wrongly, 4 too deep, 5 an else with no selection, 6 a latch out of its loop)"
  (declare (type gcn-xl x) (type gcn-walk w) (type u32 k o))
  (let* ((sh (gx-sh x)) (m (gx-m x)) (kind (aref (gw-kind w) k)) (end (aref *gx-end* k)) (depth (gx-depth x))
         (top (if (> depth 0) (- depth 1) 0)))
    (declare (type u32 kind end depth top))
    (cond
      ((= kind +gw-else+)
       (when (or (= depth 0) (/= (aref *gx-c-kind* top) +gx-sel+) (= (aref *gx-c-has-else* top) 1)
                 (/= (aref *gx-c-end* top) (+ k 1)))
         (return-from gx-branch 5))
       (isa.spirv::sps-branch sh (aref *gx-c-merge* top))
       (isa.spirv::sps-label sh (aref *gx-c-else* top))
       (setf (aref *gx-c-has-else* top) 1 (aref *gx-c-end* top) end))
      ((= kind +gw-select+)
       (let ((l (gx-innermost-loop x)))
         (declare (type u32 l))
         (cond
           ((or (= depth 0) (<= end (aref *gx-c-end* top)))
            (when (>= depth 16) (return-from gx-branch 4))
            ;; skip to the target where the branch is taken: run the block where it is not
            (let ((d (gx-open x +gx-sel+ end)))
              (isa.spirv::sps-if sh (isa.spirv:spv-op m OpLogicalNot (gx-tb x) :new (gx-lane-taken x o))
                                 (aref *gx-c-head* d) (aref *gx-c-else* d) (aref *gx-c-merge* d))
              (isa.spirv::sps-label sh (aref *gx-c-head* d))))
           ((and (> l 0) (= end (+ (aref *gx-c-end* (- l 1)) 1)))
            ;; to the instruction after the loop's latch: a break
            (let ((rest (isa.spirv::spv-id m)))
              (isa.spirv::sps-if sh (gx-lane-taken x o) (aref *gx-c-merge* (- l 1)) rest rest)
              (isa.spirv::sps-label sh rest)))
           (t (return-from gx-branch 3)))))
      ((= kind +gw-latch+)
       (when (or (= depth 0) (/= (aref *gx-c-kind* top) +gx-loop+) (/= (aref *gx-c-end* top) k))
         (return-from gx-branch 6))
       (let* ((cont (aref *gx-c-cont* top)) (count (aref *gx-c-count* top)) (tu (gx-tu x)))
         (isa.spirv::sps-branch sh cont)
         (isa.spirv::sps-label sh cont)
         (let ((n (isa.spirv:spv-op m OpIAdd tu :new (isa.spirv:spv-op m OpLoad tu :new count) (gx-c x 1))))
           (isa.spirv:spv-op m OpStore count n)
           (isa.spirv:spv-op m OpBranchConditional
                             (isa.spirv:spv-op m OpLogicalAnd (gx-tb x) :new (gx-lane-taken x o)
                                               (isa.spirv:spv-op m OpULessThan (gx-tb x) :new n (gx-c x (gx-loop-cap))))
                             (aref *gx-c-head* top) (aref *gx-c-merge* top))
           (setf (isa.spirv::sps-closed sh) 1))
         (isa.spirv::sps-label sh (aref *gx-c-merge* top))
         (setf (gx-depth x) top))))
    0))

(defun gx-loop-head (x latch)
  "a loop whose latch is at trace index LATCH starts here"
  (declare (type gcn-xl x) (type u32 latch))
  (let* ((sh (gx-sh x)) (m (gx-m x)) (d (gx-open x +gx-loop+ latch)) (body (isa.spirv::spv-id m))
         (count (isa.spirv::spv-op-in m :types OpVariable (gx-p-priv-u32 x) :new 'Private (gx-c x 0))))
    (setf (aref *gx-c-count* d) count)
    (isa.spirv:spv-op m OpStore count (gx-c x 0))
    (isa.spirv::sps-branch sh (aref *gx-c-head* d))
    (isa.spirv::sps-label sh (aref *gx-c-head* d))
    (isa.spirv:spv-op m OpLoopMerge (aref *gx-c-merge* d) (aref *gx-c-cont* d) 'None)
    (isa.spirv::sps-branch sh body)
    (isa.spirv::sps-label sh body))
  nil)

;;; ---- the draw's data, the interface ---------------------------------------------------------------

(defun gx-data (x)
  "set 1 binding 2: struct { uint d[]; } (BufferBlock, Uniform)"
  (declare (type gcn-xl x))
  (when (= (gx-data-var x) 0)
    (let* ((m (gx-m x)) (rt (isa.spirv:spv-op m OpTypeRuntimeArray :new (gx-tu x)))
           (st (isa.spirv:spv-op m OpTypeStruct :new rt))
           (ptr (isa.spirv:spv-op m OpTypePointer :new 'Uniform st))
           (var (isa.spirv::spv-op-in m :types OpVariable ptr :new 'Uniform)))
      (isa.spirv:spv-op m OpDecorate rt 'ArrayStride 4)
      (isa.spirv:spv-op m OpMemberDecorate st 0 'Offset 0)
      (unless (= (gx-stage x) 2)                   ; a compute stage stores to its buffers
        (isa.spirv:spv-op m OpMemberDecorate st 0 'NonWritable))
      (isa.spirv:spv-op m OpDecorate st 'BufferBlock)
      (isa.spirv:spv-op m OpDecorate var 'DescriptorSet 1)
      (isa.spirv:spv-op m OpDecorate var 'Binding 2)
      (setf (gx-data-var x) var (gx-p-uni-u32 x) (isa.spirv:spv-op m OpTypePointer :new 'Uniform (gx-tu x)))))
  (gx-data-var x))

(defun gx-word (x index)
  "dword INDEX (a u32 id) of the draw's data"
  (declare (type gcn-xl x) (type u32 index))
  (let ((m (gx-m x)) (data (gx-data x)))           ; the variable (and its pointer type) first
    (isa.spirv:spv-op m OpLoad (gx-tu x) :new
            (isa.spirv:spv-op m OpAccessChain (gx-p-uni-u32 x) :new data (gx-c x 0) index))))

(defun gx-word-store (x index v)
  "dword INDEX (a u32 id) of the draw's data := V (compute)"
  (declare (type gcn-xl x) (type u32 index v))
  (let ((m (gx-m x)) (data (gx-data x)))
    (isa.spirv:spv-op m OpStore (isa.spirv:spv-op m OpAccessChain (gx-p-uni-u32 x) :new data (gx-c x 0) index) v)
    nil))

(defun gx-if-lane (x)
  "open a selection on this lane's EXEC bit (a memory store is made only where it is set) -> its merge
   label, for GX-END-IF"
  (declare (type gcn-xl x))
  (let* ((sh (gx-sh x)) (m (gx-m x)) (then (isa.spirv::spv-id m)) (merge (isa.spirv::spv-id m)))
    (isa.spirv::sps-if sh (gx-lane x 126) then merge merge)
    (isa.spirv::sps-label sh then)
    merge))

(defun gx-end-if (x merge)
  (declare (type gcn-xl x) (type u32 merge))
  (isa.spirv::sps-branch (gx-sh x) merge)
  (isa.spirv::sps-label (gx-sh x) merge)
  nil)

(defun gx-table (x k)
  "dword K of this stage's table"
  (declare (type gcn-xl x) (type u32 k))
  (gx-word x (gx-c x (+ k (if (= (gx-stage x) 1) +gcn-table-dwords+ 0)))))

(defun gx-slot-in (x slot kind index interp)
  "interface input SLOT as KIND (a shade-slot code) INDEX with INTERP -> its vec4 id"
  (declare (type gcn-xl x) (type u8 slot kind index interp))
  (let ((f (isa.spirv::sps-iface (gx-sh x))))
    (when (= (aref (isa.spirv::sps-in-var (gx-sh x)) slot) 0)
      (setf (aref (sif-in-kind f) slot) kind (aref (sif-in-index f) slot) index (aref (sif-in-interp f) slot) interp)))
  (isa.spirv::sps-input (gx-sh x) slot))

(defun gx-component (x v k)
  (declare (type gcn-xl x) (type u32 v k))
  (isa.spirv:spv-op (gx-m x) OpCompositeExtract (gx-tf x) :new v k))

(defun gx-export (x)
  "exp: a position, a parameter, a colour target or depth from up to four VGPRs"
  (declare (type gcn-xl x))
  (let* ((lo (gx-lo x)) (hi (gx-hi x)) (tgt (ldb (byte 6 4) lo)) (en (ldb (byte 4 0) lo)) (compr (ldb (byte 1 10) lo))
         (sh (gx-sh x)) (f (isa.spirv::sps-iface sh)) (m (gx-m x))
         (c *gx-c4*))
    (declare (type u32 lo hi tgt en compr))
    (if (= compr 1)
        ;; two halves in each of VSRC0 and VSRC1
        (dotimes (i 2)
          (let ((h (gx-ext x "UNPACKHALF2X16" (isa.spirv::sps-t-v2f32 sh)
                                        (gx-vgpr-get x (ldb (byte 8 (* 8 i)) hi)))))
            (setf (aref c (* 2 i)) (isa.spirv:spv-op m OpCompositeExtract (gx-tf x) :new h 0)
                  (aref c (+ 1 (* 2 i))) (isa.spirv:spv-op m OpCompositeExtract (gx-tf x) :new h 1))))
        (dotimes (i 4)
          (setf (aref c i) (if (logbitp i en) (gx-f-of-u x (gx-vgpr-get x (ldb (byte 8 (* 8 i)) hi)))
                               (gx-cf x (if (= i 3) #x3F800000 0))))))
    (let ((v (isa.spirv:spv-op m OpCompositeConstruct (isa.spirv::sps-t-v4f32 sh) :new (aref c 0) (aref c 1) (aref c 2) (aref c 3)))
          (slot 32) (kind 0) (index 0))
      (declare (type u32 slot kind index))
      (cond ((amd-isa-case (gx-isa x) nil (= tgt 20)))  ; RDNA: the primitive's export (Vulkan assembles them)
            ((and (>= tgt 12) (<= tgt 15))
             (setq slot (if (= tgt 12) 0 31) kind (gfx-code shade-slot position)))
            ((and (>= tgt 32) (<= tgt 61)) (setq slot (- tgt 31) kind (gfx-code shade-slot varying) index (- tgt 32)))
            ((<= tgt 7) (setq slot tgt kind (gfx-code shade-slot color) index tgt))
            ((= tgt 8) (setq slot 8 kind (gfx-code shade-slot depth))))
      (when (and (< slot 31) (/= kind 0))
        (setf (aref (sif-out-kind f) slot) kind (aref (sif-out-index f) slot) index)
        (if (= (gx-rect x) 1)
            (let ((i (+ slot (* 32 (gx-rect-pass x)))))
              (when (= (aref (gx-rect-var x) i) 0)
                (setf (aref (gx-rect-var x) i)
                      (isa.spirv::sps-private-init sh (isa.spirv::sps-p-priv-v4f32 sh) (isa.spirv::sps-splat sh 0.0))))
              (setf (gx-rect-used x) (logior (gx-rect-used x) (ash 1 slot)))
              (isa.spirv:spv-op m OpStore (aref (gx-rect-var x) i) v))
            (isa.spirv::sps-output sh slot v)))))
  nil)

(defun gx-interp (x)
  "v_interp_p1/p2/mov: the attribute's channel, interpolated by the rasterizer. Attribute N is
   what SPI_PS_INPUT_CNTL_N says [SHADPS4] (regs_shader.h PsInputControl): the vertex stage's
   parameter OFFSET [4:0] (its location), or with DEFAULT [5] the constant DEFAULT_VAL [9:8]
   ((0,0,0,0) (0,0,0,1) (1,1,1,0) (1,1,1,1)); FLAT_SHADE [10] flat"
  (declare (type gcn-xl x))
  (let* ((lo (gx-lo x)) (op (ldb (byte 2 16) lo)) (attr (ldb (byte 6 10) lo)) (chan (ldb (byte 2 8) lo))
         (d (ldb (byte 8 18) lo)) (cntl (if (< attr 32) (aref (gx-ps-cntl x) attr) 0))
         (loc (ldb (byte 5 0) cntl)))
    (declare (type u32 lo op attr chan d cntl loc))
    (cond ((= op 0))                                    ; p1: the p2 that follows gives the value
          ((= (ldb (byte 1 5) cntl) 1)
           (let ((dv (ldb (byte 2 8) cntl)))
             (gx-write-vgpr x d (gx-c x (if (if (= chan 3) (logbitp 0 dv) (logbitp 1 dv)) #x3F800000 0)))))
          ((< loc 31)
           (let ((v (gx-slot-in x loc (gfx-code shade-slot varying) loc
                                (if (or (= op 2) (= (ldb (byte 1 10) cntl) 1))
                                    (gfx-code shade-interp flat) (gfx-code shade-interp smooth)))))
             (gx-write-vgpr x d (gx-u-of-f x (gx-component x v chan)))))))
  nil)

(defun gx-buffer-load (x w k slot)
  "MUBUF/MTBUF loads of the buffer at table SLOT (trace entry K): buffer_load_format_*,
   tbuffer_load_format_*, buffer_load_dword*; the stores (compute): buffer_store_dword*, and the
   format stores of 32-bit components"
  (declare (type gcn-xl x) (type gcn-walk w) (type u32 k slot))
  (let* ((lo (gx-lo x)) (hi (gx-hi x)) (m (gx-m x)) (mt (= (gx-fmt x) (gfmt mtbuf)))
         (op (if mt (amd-isa-case (gx-isa x) (gcn-mtbuf-op lo hi) (rdna-mtbuf-op lo hi)) (ldb (byte 7 18) lo)))
         (fmt (aref (gw-vfmt w) k)) (n 0) (comps 4) (bytes 4) (store 0))
    (declare (type u32 lo hi op fmt n comps bytes store))
    (cond ((and mt (<= op 3)) (setq n (+ op 1)))
          ((and (not mt) (<= op 3)) (setq n (+ op 1)))
          ((and (not mt) (>= op 12) (<= op 15)) (setq n (case op (12 1) (13 2) (14 4) (otherwise 3)) fmt (logior (logand fmt (lognot 255)) (+ 4 (* 7 16)))))
          ((and (>= op 4) (<= op 7) (case (ldb (byte 4 0) fmt) ((4 11 13 14) t) (otherwise nil))) (setq n (- op 3) store 1))
          ((and (not mt) (>= op 28) (<= op 31)) (setq n (case op (28 1) (29 2) (30 4) (otherwise 3)) store 1))
          (t (return-from gx-buffer-load 0)))
    (when (= store 1)
      ;; the dwords of VDATA on, where the lane is active
      (let* ((stride (ldb (byte 14 8) fmt)) (vaddr (ldb (byte 8 0) hi)) (idxen (ldb (byte 1 13) lo))
             (offen (ldb (byte 1 12) lo)) (soff (gx-operand x (ldb (byte 8 24) hi) 0))
             (at (isa.spirv:spv-op m OpIAdd (gx-tu x) :new (gx-table x slot)
                                   (isa.spirv:spv-op m OpIAdd (gx-tu x) :new soff (gx-c x (ldb (byte 12 0) lo))))))
        (declare (type u32 stride vaddr idxen offen soff at))
        (when (= idxen 1)
          (setq at (isa.spirv:spv-op m OpIAdd (gx-tu x) :new at (isa.spirv:spv-op m OpIMul (gx-tu x) :new (gx-vgpr-get x vaddr) (gx-c x stride)))))
        (when (= offen 1)
          (setq at (isa.spirv:spv-op m OpIAdd (gx-tu x) :new at (gx-vgpr-get x (+ vaddr idxen)))))
        (let ((dword (isa.spirv:spv-op m OpShiftRightLogical (gx-tu x) :new at (gx-c x 2))) (d (ldb (byte 8 8) hi))
              (vals *gx-c4*))
          (declare (type u32 dword d))
          (dotimes (i n) (setf (aref vals i) (gx-vgpr-get x (+ d i))))
          (let ((merge (gx-if-lane x)))
            (dotimes (i n)
              (gx-word-store x (isa.spirv:spv-op m OpIAdd (gx-tu x) :new dword (gx-c x i)) (aref vals i)))
            (gx-end-if x merge))))
      (return-from gx-buffer-load 1))
    (let* ((dfmt (ldb (byte 4 0) fmt)) (nfmt (ldb (byte 3 4) fmt)) (stride (ldb (byte 14 8) fmt))
           (vaddr (ldb (byte 8 0) hi)) (idxen (ldb (byte 1 13) lo)) (offen (ldb (byte 1 12) lo))
           (soff (gx-operand x (ldb (byte 8 24) hi) 0))
           (at (isa.spirv:spv-op m OpIAdd (gx-tu x) :new (gx-table x slot)
                       (isa.spirv:spv-op m OpIAdd (gx-tu x) :new soff (gx-c x (ldb (byte 12 0) lo))))))
      (declare (type u32 dfmt nfmt stride vaddr idxen offen soff at))
      (when (= idxen 1)
        (setq at (isa.spirv:spv-op m OpIAdd (gx-tu x) :new at (isa.spirv:spv-op m OpIMul (gx-tu x) :new (gx-vgpr-get x vaddr) (gx-c x stride)))))
      (when (= offen 1)
        (setq at (isa.spirv:spv-op m OpIAdd (gx-tu x) :new at (gx-vgpr-get x (+ vaddr idxen)))))
      (setq comps (case dfmt ((1 2 4) 1) ((3 5 11) 2) ((6 7 13) 3) (otherwise 4))
            bytes (case dfmt ((4 11 13 14) 4) ((2 5 12) 2) (otherwise 1)))
      (let ((dword (isa.spirv:spv-op m OpShiftRightLogical (gx-tu x) :new at (gx-c x 2))) (d (ldb (byte 8 8) hi)))
        (declare (type u32 dword d))
        (dotimes (i n)
          (let ((v (cond ((>= i comps) (if (= nfmt 7) (gx-c x (if (= i 3) #x3F800000 0)) (gx-c x (if (= i 3) 1 0))))
                         ((= bytes 4) (gx-word x (isa.spirv:spv-op m OpIAdd (gx-tu x) :new dword (gx-c x i))))
                         ((and (= bytes 1) (= dfmt 10) (= nfmt 0))
                          ;; 8_8_8_8 unorm
                          (gx-u-of-f x (isa.spirv:spv-op m OpFMul (gx-tf x) :new
                                               (isa.spirv:spv-op m OpConvertUToF (gx-tf x) :new
                                                       (isa.spirv:spv-op m OpBitFieldUExtract (gx-tu x) :new (gx-word x dword)
                                                               (gx-c x (* 8 i)) (gx-c x 8)))
                                               (gx-cf x #x3B808081))))
                         ((and (= bytes 2) (= nfmt 7))
                          (gx-u-of-f x (isa.spirv:spv-op m OpCompositeExtract (gx-tf x) :new
                                               (gx-ext x "UNPACKHALF2X16"
                                                                    (isa.spirv::sps-t-v2f32 (gx-sh x))
                                                                    (gx-word x (isa.spirv:spv-op m OpIAdd (gx-tu x) :new dword (gx-c x (floor i 2)))))
                                               (logand i 1))))
                         (t (return-from gx-buffer-load 0)))))
            (gx-write-vgpr x (+ d i) v)))))
    1))

;; MIMG's samples [AMDCI] 8.2.4 ("Image Opcodes with a Sampler"): VADDR holds, in this order, the
;; offsets (_o), the bias (_b), the depth reference (_c), the derivatives (_d: d/dx then d/dy of each
;; coordinate), the coordinates (1D s; 2D s t; 3D s t r; arrays the slice after them), the level
;; (_l) or the clamp (_cl); DMASK picks the result's components, written to VDATA on.
(defun gx-image (x w slot)
  "image_sample*: the image the walk numbered SLOT -> 1, 0 when not translated (cube maps, offsets, image_load ...)"
  (declare (type gcn-xl x) (type gcn-walk w) (type u32 slot))
  (let* ((lo (gx-lo x)) (hi (gx-hi x)) (m (gx-m x)) (sh (gx-sh x)) (op (ldb (byte 7 18) lo))
         (dmask (ldb (byte 4 8) lo)) (vaddr (ldb (byte 8 0) hi)) (vdata (ldb (byte 8 8) hi))
         (ty (ldb (byte 4 28) (aref (gw-img w) (+ (* 12 slot) 3))))
         (base (if (>= op 40) (- op 40) (- op 32)))            ; the sample's form, as of image_sample
         (shadow (if (>= op 40) 1 0))
         (unit (if (= (gw-stage w) 0) (+ 16 slot) slot))
         (ncoord (case ty ((8 12) 1) ((10) 3) (otherwise 2)))
         (dim (if (= ty 10) (gfx-code shade-dim dim-3d) (gfx-code shade-dim dim-2d)))
         (at vaddr) (bias 0) (ref 0) (lod 0) (dx 0) (dy 0) (kind (gfx-code shade-lod implicit)))
    (declare (type u32 lo hi op dmask vaddr vdata ty base shadow unit ncoord at bias ref lod dx dy) (type u8 dim kind))
    (when (or (< op 32) (> op 47) (= base 2) (= base 3)            ; derivatives given: TODO
              (amd-isa-case (gx-isa x) nil (/= (ldb (byte 2 1) lo) 0)) ; RDNA: NSA's addresses: TODO
              (= ty 11) (and (= (gw-stage w) 0) (>= slot 4)))
      (return-from gx-image 0))
    (macrolet ((next () '(prog1 (gx-f-of-u x (gx-vgpr-get x at)) (setq at (+ at 1))))
               (coords (a b c d) `(isa.spirv:spv-op m OpCompositeConstruct (isa.spirv::sps-t-v4f32 sh) :new ,a ,b ,c ,d)))
      (when (or (= base 5) (= base 6)) (setq bias (next) kind (gfx-code shade-lod bias)))
      (when (= shadow 1) (setq ref (next)))
      (let* ((zero (gx-cf x 0)) (s (next)) (tt (if (>= ncoord 2) (next) zero)) (r (if (>= ncoord 3) (next) zero)))
        (when (or (= ty 12) (= ty 13)) (setq at (+ at 1)))     ; the slice: TODO (layer 0)
        (cond ((= base 4) (setq lod (next) kind (gfx-code shade-lod explicit)))
              ((= base 7) (setq lod zero kind (gfx-code shade-lod explicit))))
        (let* ((c (coords s tt (if (= shadow 1) ref r) zero))
               (v (isa.spirv::sps-sample sh unit dim c kind (if (= kind (gfx-code shade-lod bias)) bias lod) dx dy
                                         (if (= shadow 1) +shade-sample-shadow+ 0)))
               (k 0))
          (declare (type u32 k))
          (dotimes (i 4)
            (when (logbitp i dmask)
              (gx-write-vgpr x (+ vdata k) (gx-u-of-f x (gx-component x v i)))
              (setq k (+ k 1))))))))
  1)

;; image_get_resinfo [AMDCI] 8.2.4: for the level in VADDR, the width, the height, the depth (3D) or the
;; slices (arrays), the levels, as DMASK picks them, to VDATA on. As shadPS4's IMAGE_GET_RESINFO and
;; EmitImageQueryDimensions (vector_memory.cpp, emit_spirv_image.cpp) [SHADPS4], from the T# the walk read
;; (its table slot: the level 0 sizes and the level count): each size >> level, at least 1; a 1D image's
;; height and a 2D one's depth 1 (shadPS4 gives 0 there: the hardware's value is not documented).
(defun gx-resinfo (x slot)
  (declare (type gcn-xl x) (type u32 slot))
  (let* ((lo (gx-lo x)) (hi (gx-hi x)) (m (gx-m x)) (dmask (ldb (byte 4 8) lo))
         (vdata (ldb (byte 8 8) hi)) (level (gx-vgpr-get x (ldb (byte 8 0) hi))) (k 0))
    (declare (type u32 lo hi dmask vdata level k))
    (dotimes (i 4)
      (when (logbitp i dmask)
        (let* ((v (gx-table x (+ slot i)))
               (r (if (= i 3) v
                      (gx-ext x "UMAX" (gx-tu x) (isa.spirv:spv-op m OpShiftRightLogical (gx-tu x) :new v level)
                              (gx-c x 1)))))
          (declare (type u32 v r))
          (gx-write-vgpr x (+ vdata k) r)
          (setq k (+ k 1))))))
  nil)

;;; ---- compute: storage images, LDS, barriers ------------------------------------------------------------
;;;
;;; A compute program [AMDCI] 4 ("Program Flow Control"), 9 ("Data Share Operations"), 8 ("Vector Memory
;;; Operations"), as shadPS4 runs one (shader_recompiler/frontend/translate/translate.cpp's compute
;;; inputs, data_share.cpp, vector_memory.cpp [SHADPS4]): image_load/image_store without a sampler are
;;; storage images (set 0, binding 20 + k: integer coordinates, the T#'s format; the mip level of the
;;; _mip forms not taken: level 0); the LDS a Workgroup array of LDS_SIZE x 128 dwords (an address
;;; beyond it clamped to its last dword); s_barrier a workgroup control barrier.

(defun gx-storage-op (x w slot)
  "image_load, image_load_mip, image_store, image_store_mip of storage image SLOT -> 1, or 0 when not
   translated (another form, no format, an image that is not 1D or 2D)"
  (declare (type gcn-xl x) (type gcn-walk w) (type u32 slot))
  (let* ((lo (gx-lo x)) (hi (gx-hi x)) (m (gx-m x)) (sh (gx-sh x)) (op (ldb (byte 7 18) lo))
         (dmask (ldb (byte 4 8) lo)) (vaddr (ldb (byte 8 0) hi)) (vdata (ldb (byte 8 8) hi))
         (format (if (< slot 4) (aref (gx-sto-format x) slot) 0))
         (ty (if (< slot 4) (ldb (byte 4 28) (aref (gw-sto w) (+ (* 8 slot) 3))) 0))
         (i32 (isa.spirv::sps-t-i32 sh)))
    (declare (type u32 lo hi op dmask vaddr vdata format ty i32))
    (when (or (= format 0) (not (or (= ty 8) (= ty 9))) (not (or (= op 0) (= op 1) (= op 8) (= op 9))))
      (return-from gx-storage-op 0))
    (let ((cx (isa.spirv:spv-op m OpBitcast i32 :new (gx-vgpr-get x vaddr)))
          (cy (if (= ty 9) (isa.spirv:spv-op m OpBitcast i32 :new (gx-vgpr-get x (+ vaddr 1))) (isa.spirv::sps-i32 sh 0)))
          (k 0))
      (declare (type u32 cx cy k))
      (if (<= op 1)
          (let ((v (isa.spirv::sps-image-read sh slot format cx cy)))
            (dotimes (i 4)
              (when (logbitp i dmask)
                (gx-write-vgpr x (+ vdata k) (gx-u-of-f x (gx-component x v i)))
                (setq k (+ k 1)))))
          (let ((c *gx-c4*))
            (dotimes (i 4)
              (setf (aref c i) (if (logbitp i dmask)
                                   (prog1 (gx-f-of-u x (gx-vgpr-get x (+ vdata k))) (setq k (+ k 1)))
                                   (gx-cf x 0))))
            (let ((v (isa.spirv:spv-op m OpCompositeConstruct (isa.spirv::sps-t-v4f32 sh) :new
                                       (aref c 0) (aref c 1) (aref c 2) (aref c 3)))
                  (merge (gx-if-lane x)))
              (isa.spirv::sps-image-write sh slot format cx cy v)
              (gx-end-if x merge))))))
  1)

(declaim (type (simple-array u32 (8)) *gx-lds-vals*))
(defparameter *gx-lds-vals* (make-array 8 :element-type 'u32 :initial-element 0))

(defun gx-lds-at (x address)
  "a pointer to the LDS dword of byte ADDRESS (a u32 id)"
  (declare (type gcn-xl x) (type u32 address))
  (let ((m (gx-m x)))
    (when (= (gx-lds-var x) 0)
      (let* ((arr (isa.spirv:spv-op m OpTypeArray :new (gx-tu x) (gx-c x (gx-lds-dwords x))))
             (ptr (isa.spirv:spv-op m OpTypePointer :new 'Workgroup arr)))
        (setf (gx-lds-var x) (isa.spirv::spv-op-in m :types OpVariable ptr :new 'Workgroup)
              (gx-p-wg-u32 x) (isa.spirv:spv-op m OpTypePointer :new 'Workgroup (gx-tu x)))))
    (isa.spirv:spv-op m OpAccessChain (gx-p-wg-u32 x) :new (gx-lds-var x)
                      (gx-ext x "UMIN" (gx-tu x) (isa.spirv:spv-op m OpShiftRightLogical (gx-tu x) :new address (gx-c x 2))
                              (gx-c x (- (gx-lds-dwords x) 1))))))

(defun gx-lds (x)
  "ds_read*/ds_write* of 1 to 4 dwords, one address or two (offset0, offset1 scaled) -> 1, or 0
   when not translated (atomics, bytes, GDS, no LDS)"
  (declare (type gcn-xl x))
  (let* ((lo (gx-lo x)) (hi (gx-hi x)) (m (gx-m x)) (op (ldb (byte 8 18) lo))
         (off0 (ldb (byte 8 0) lo)) (off1 (ldb (byte 8 8) lo))
         (addr (ldb (byte 8 0) hi)) (d0 (ldb (byte 8 8) hi)) (d1 (ldb (byte 8 16) hi)) (vdst (ldb (byte 8 24) hi))
         ;; read 0 / write 1, dwords an element, elements (2: offset0 and offset1 apart), their unit
         (write 0) (dw 1) (two 0) (unit 4))
    (declare (type u32 lo hi op off0 off1 addr d0 d1 vdst write dw two unit))
    (when (or (= (ldb (byte 1 17) lo) 1) (= (gx-lds-dwords x) 0)) (return-from gx-lds 0))
    (case op
      (13 (setq write 1)) (14 (setq write 1 two 1)) (15 (setq write 1 two 1 unit 256))
      (77 (setq write 1 dw 2)) (78 (setq write 1 dw 2 two 1 unit 8)) (79 (setq write 1 dw 2 two 1 unit 512))
      (222 (setq write 1 dw 3)) (223 (setq write 1 dw 4))
      (54) (55 (setq two 1)) (56 (setq two 1 unit 256))
      (118 (setq dw 2)) (119 (setq dw 2 two 1 unit 8)) (120 (setq dw 2 two 1 unit 512))
      (254 (setq dw 3)) (255 (setq dw 4))
      (otherwise (return-from gx-lds 0)))
    (let* ((a (gx-vgpr-get x addr)) (n (if (= two 1) 2 1)) (vals *gx-lds-vals*))
      (declare (type u32 a n) (type (simple-array u32 (8)) vals))
      (if (= write 1)
          (progn
            (dotimes (e n)
              (dotimes (i dw)
                (setf (aref vals (+ (* e dw) i)) (gx-vgpr-get x (+ (if (= e 0) d0 d1) i)))))
            (let ((merge (gx-if-lane x)))
              (dotimes (e n)
                (let ((base (isa.spirv:spv-op m OpIAdd (gx-tu x) :new a
                                              (gx-c x (if (= two 1) (* unit (if (= e 0) off0 off1)) (logior off0 (ash off1 8)))))))
                  (dotimes (i dw)
                    (isa.spirv:spv-op m OpStore (gx-lds-at x (isa.spirv:spv-op m OpIAdd (gx-tu x) :new base (gx-c x (* 4 i))))
                                      (aref vals (+ (* e dw) i))))))
              (gx-end-if x merge)))
          (progn
            (dotimes (e n)
              (let ((base (isa.spirv:spv-op m OpIAdd (gx-tu x) :new a
                                            (gx-c x (if (= two 1) (* unit (if (= e 0) off0 off1)) (logior off0 (ash off1 8)))))))
                (dotimes (i dw)
                  (setf (aref vals (+ (* e dw) i))
                        (isa.spirv:spv-op m OpLoad (gx-tu x) :new
                                          (gx-lds-at x (isa.spirv:spv-op m OpIAdd (gx-tu x) :new base (gx-c x (* 4 i)))))))))
            (dotimes (i (* n dw)) (gx-write-vgpr x (+ vdst i) (aref vals i)))))))
  1)

(defun gx-barrier (x)
  "s_barrier: the workgroup's invocations meet; LDS writes before it seen after (compute only)"
  (declare (type gcn-xl x))
  (when (= (gx-stage x) 2)
    ;; Workgroup scope (2), AcquireRelease (#x8) | WorkgroupMemory (#x100)
    (isa.spirv:spv-op (gx-m x) OpControlBarrier (gx-c x 2) (gx-c x 2) (gx-c x #x108)))
  nil)

(defun gx-compute-start (x)
  "a compute program's start [SHADPS4] (translate.cpp): the user SGPRs (COMPUTE_PGM_RSRC2.USER_SGPR
   [5:1]), then WorkgroupId x, y, z for each of TGID_X/Y/Z_EN [9:7]; EXEC this lane; v0..v2 =
   LocalInvocationId (TIDIG_COMP_CNT [12:11] says how many the program reads)"
  (declare (type gcn-xl x))
  (let* ((sh (gx-sh x)) (m (gx-m x)) (rsrc2 (gx-cs-rsrc2 x)) (nuser (min 16 (ldb (byte 5 1) rsrc2)))
         (v3 (isa.spirv:spv-op m OpTypeVector :new (gx-tu x) 3))
         (p (isa.spirv:spv-op m OpTypePointer :new 'Input v3))
         (lid (isa.spirv::spv-op-in m :types OpVariable p :new 'Input))
         (wid (isa.spirv::spv-op-in m :types OpVariable p :new 'Input))
         (s nuser))
    (declare (type u32 rsrc2 nuser v3 p lid wid s))
    (setf (isa.spirv::sps-t-v3u32 sh) v3)
    (isa.spirv:spv-op m OpDecorate lid 'BuiltIn 'LocalInvocationId)
    (isa.spirv:spv-op m OpDecorate wid 'BuiltIn 'WorkgroupId)
    (setf (aref (isa.spirv::sps-in-var sh) 29) lid (aref (isa.spirv::sps-in-var sh) 30) wid)
    (dotimes (i nuser) (gx-write-sgpr x i (gx-table x i)))
    (let ((g (isa.spirv:spv-op m OpLoad v3 :new wid)) (l (isa.spirv:spv-op m OpLoad v3 :new lid)))
      (dotimes (b 3)
        (when (logbitp (+ 7 b) rsrc2)
          (gx-write-sgpr x s (isa.spirv:spv-op m OpCompositeExtract (gx-tu x) :new g b))
          (setq s (+ s 1))))
      (gx-write-sgpr x 126 (gx-c x 1))
      (dotimes (b 3)
        (gx-write-vgpr x b (isa.spirv:spv-op m OpCompositeExtract (gx-tu x) :new l b)))))
  nil)

(defun gx-ps-inputs (x ena)
  "the fragment stage's initial VGPRs as SPI_PS_INPUT_ENA lays them out [SHADPS4] (runtime_info.h):
   the barycentrics (left 0: v_interp reads the interpolated attribute), the position from FragCoord"
  (declare (type gcn-xl x) (type u32 ena))
  (let ((v 0))
    (declare (type u32 v))
    (dotimes (b 16)
      (when (logbitp b ena)
        (let ((n (case b ((0 1 2 4 5 6) 2) (3 3) (otherwise 1))))
          (when (and (>= b 8) (<= b 11))
            (let ((fc (gx-slot-in x 30 (gfx-code shade-slot frag-coord) 0 0)))
              (gx-write-vgpr x v (gx-u-of-f x (gx-component x fc (- b 8))))))
          (setq v (+ v n))))))
  nil)

(defun gx-salu-known (x op slot)
  "RDNA's scalar instruction (opcode index OP) whose results the walk knew: from the table's 5 dwords at SLOT
   (GW-RDNA-SALU)"
  (declare (type gcn-xl x) (type s32 op) (type u32 slot) (ignorable op))
  (let* ((lo (gx-lo x)) (info (amd-isa-case (gx-isa x) 0 (rdna-salu-info op)))
         (d (if (= (gx-fmt x) (gfmt sopc)) 128 (ldb (byte 7 16) lo))))
    (declare (type u32 lo info d))
    (when (< d 128)
      (gx-write-sgpr x d (gx-table x slot))
      (when (logbitp 1 info) (gx-write-sgpr x (+ d 1) (gx-table x (+ slot 1)))))
    (when (logbitp 2 info) (gx-write-scc x (gx-b-of-u x (gx-table x (+ slot 2)))))
    (when (and (logbitp 5 info) (/= d 126))
      (gx-write-sgpr x 126 (gx-table x (+ slot 3)))
      (gx-write-sgpr x 127 (gx-table x (+ slot 4)))))
  nil)

(defun gx-trace (x w)
  "the trace of W translated into the function being built -> 1, or 0 when its constructs do not nest
   (gx-failed set)"
  (declare (type gcn-xl x) (type gcn-walk w))
  (setf (gx-depth x) 0)
  (dotimes (k (gw-n w))
    (let* ((at (aref (gw-addr w) k)) (slot (aref (gw-slot w) k))
           (lo (mem-read 32 at :le)) (hi (mem-read 32 (+ at 4) :le)) (isa (gx-isa x))
           (op (amd-decode isa lo hi)) (f (amd-afmt isa lo hi)))
      (declare (type u32 at slot lo hi f) (type s32 op) (type u8 isa))
      ;; the selections that end here, the loops that start here
      (loop while (and (> (gx-depth x) 0) (= (aref *gx-c-kind* (- (gx-depth x) 1)) +gx-sel+)
                       (= (aref *gx-c-end* (- (gx-depth x) 1)) k))
            do (gx-close x (gx-depth x))
               (setf (gx-depth x) (- (gx-depth x) 1)))
      (unless (= (aref *gx-latch-of* k) 0)
        (when (or (>= (gx-depth x) 16)
                  (and (> (gx-depth x) 0) (<= (aref *gx-c-end* (- (gx-depth x) 1)) (- (aref *gx-latch-of* k) 1))))
          ;; too deep, or a loop not inside the construct around its header
          (setf (gx-failed x) #x10004)
          (return-from gx-trace 0))
        (gx-loop-head x (- (aref *gx-latch-of* k) 1)))
      (setf (gx-op x) op (gx-fmt x) f (gx-lo x) lo (gx-hi x) hi (gx-literal x) (amd-tail isa at lo hi))
      (cond
        ;; RDNA: what the translator does not read (DPP; SDWA of parts of dwords)
        ((amd-isa-case isa nil (or (= (rdna-dpp-p f lo) 1) (= (rdna-sdwa-ok f lo (gx-literal x)) 0)))
         (setf (gx-failed x) (+ op 1)))
        ;; RDNA: a scalar instruction whose results the walk knew, from the table
        ((amd-isa-case isa nil (and (/= slot 0) (or (= f (gfmt sop1)) (= f (gfmt sop2)) (= f (gfmt sopc)) (= f (gfmt sopk)))))
         (amd-isa-case isa nil (gx-salu-known x op slot)))
        ;; RDNA: s_wqm_b64 of lanes: SPIR-V runs a quad's helper invocations itself, so this lane is on
        ((amd-isa-case isa nil (and (= f (gfmt sop1)) (= (ldb (byte 8 8) lo) 10)))
         (gx-write-sgpr x (ldb (byte 7 16) lo) (gx-c x 1))
         (gx-write-sgpr x (+ 1 (ldb (byte 7 16) lo)) (gx-c x 0))
         (gx-write-scc x (gx-bool x 1)))
        ((= f (gfmt sopp))
         (when (= (ldb (byte 7 16) lo) 10) (gx-barrier x))              ; s_barrier
         (let ((kind (aref (gw-kind w) k)))
           (when (or (= kind +gw-select+) (= kind +gw-else+) (= kind +gw-latch+))
             (let ((why (gx-branch x w k (ldb (byte 7 16) lo))))
               (unless (= why 0)
                 (setf (gx-failed x) (+ #x10000 why))
                 (return-from gx-trace 0))))))
        ((= f (gfmt smem))
         (let ((o (amd-isa-case isa (gcn-smem-op lo) (rdna-smem-op lo))) (d (amd-isa-case isa (gcn-smem-dst lo) (rdna-smem-dst lo))))
           (when (<= o 12)
             (let ((n (case (logand o 7) (0 1) (1 2) (2 4) (3 8) (otherwise 16))))
               (declare (type u32 n))
               (dotimes (i n)
                 (gx-write-sgpr x (+ d i) (gx-table x (+ slot i))))))))
        ((and (= f (gfmt sop1)) (>= (ldb (byte 8 8) lo) 31) (<= (ldb (byte 8 8) lo) 33))
         (unless (= (ldb (byte 8 8) lo) 32)
           (gx-write-sgpr x (ldb (byte 7 16) lo) (gx-c x (wrap 32 (+ at (* 4 (amd-dwords isa lo hi))))))
           (gx-write-sgpr x (+ 1 (ldb (byte 7 16) lo)) (gx-c x 0))))
        ((= f (gfmt exp)) (gx-export x))
        ((= f (gfmt vintrp)) (gx-interp x))
        ((or (= f (gfmt mubuf)) (= f (gfmt mtbuf)))
         (when (= (gx-buffer-load x w k slot) 0) (setf (gx-failed x) (+ op 1))))
        ((and (= f (gfmt mimg)) (= (ldb (byte 7 18) lo) 14))
         (gx-resinfo x slot))
        ((and (= f (gfmt mimg)) (< (ldb (byte 7 18) lo) 16))
         (when (= (gx-storage-op x w slot) 0) (setf (gx-failed x) (+ op 1))))
        ((= f (gfmt ds))
         (when (= (gx-lds x) 0) (setf (gx-failed x) (+ op 1))))
        ((= f (gfmt mimg))
         (when (= (gx-image x w slot) 0) (setf (gx-failed x) (+ op 1))))
        ((= (amdspv-lane x op) 0)
         (when (= (gx-failed x) 0) (setf (gx-failed x) (+ op 1)))))))
  ;; what is still open ends with the program (a loop cannot: its latch is in the trace)
  (loop while (> (gx-depth x) 0)
        do (when (= (aref *gx-c-kind* (- (gx-depth x) 1)) +gx-loop+)
             (setf (gx-failed x) #x10006)
             (return-from gx-trace 0))
           (gx-close x (gx-depth x))
           (setf (gx-depth x) (- (gx-depth x) 1)))
  1)

(defun gx-vertex-start (x index)
  "a vertex program's start: the user SGPRs, EXEC (this lane), v0 := INDEX (a u32 id); RDNA's NGG
   stage's (rdnaspv.lisp)"
  (declare (type gcn-xl x) (type u32 index))
  (amd-isa-case (gx-isa x)
                (progn
                  (dotimes (i 16) (gx-write-sgpr x i (gx-table x i)))
                  (gx-write-sgpr x 126 (gx-c x 1))
                  (gx-write-vgpr x 0 index))
                (rdna-ngg-start x index 32))
  nil)

;;; ---- rectangles ---------------------------------------------------------------------------------------
;;;
;;; A rectangle list (VGT_PRIMITIVE_TYPE DI_PT_RECTLIST, #x11) gives three corners per screen-aligned
;;; rectangle, the fourth implied. shadPS4 makes the fourth in a tessellation control shader
;;; (src/shader_recompiler/backend/spirv/emit_spirv_quad_rect.cpp, EmitRectListTCS [SHADPS4]); the
;;; presenter has no tessellation stage, so here the vertex stage does it: the draw is of six vertices
;;; per rectangle (two triangles), and each invocation runs the program for the three corners given
;;; (vertex 3r, 3r+1, 3r+2, or the indices at those places: the draw data's dword at VS table slot
;;; +GCN-RECT-INDICES+, 0 for none), then emits its own corner: 0..2 the corners given, 3 and 4 the
;;; two that are not the right angle (the corner whose x equals one neighbour's and y the other's),
;;; 5 the fourth = their sum less the right angle (shadPS4's weights: -1 for that corner, 1 for the
;;; others). Every output is weighted the same way (a 0 weight on an infinite or NaN output spoils it).

(defconstant +gcn-rect-indices+ 2047)

(declaim (type (simple-array u32 (3)) *gx-rpx* *gx-rpy* *gx-reqx* *gx-reqy* *gx-redge* *gx-rwt*))
(defparameter *gx-rpx* (make-array 3 :element-type 'u32 :initial-element 0))     ; the corners' x, y ids
(defparameter *gx-rpy* (make-array 3 :element-type 'u32 :initial-element 0))
(defparameter *gx-reqx* (make-array 3 :element-type 'u32 :initial-element 0))    ; corner k's x = corner k+1's
(defparameter *gx-reqy* (make-array 3 :element-type 'u32 :initial-element 0))
(defparameter *gx-redge* (make-array 3 :element-type 'u32 :initial-element 0))   ; corner k is the right angle
(defparameter *gx-rwt* (make-array 3 :element-type 'u32 :initial-element 0))     ; this vertex's weight of corner k

(defun gx-rect-finish (x vi)
  "a rectangle list's outputs from the three passes' exports; VI the u32 VertexIndex id"
  (declare (type gcn-xl x) (type u32 vi))
  (let* ((sh (gx-sh x)) (m (gx-m x)) (tu (gx-tu x)) (tf (gx-tf x)) (tb (gx-tb x)) (v4 (isa.spirv::sps-t-v4f32 sh))
         (c (isa.spirv:spv-op m OpUMod tu :new vi (gx-c x 6)))
         (px *gx-rpx*) (py *gx-rpy*) (eqx *gx-reqx*) (eqy *gx-reqy*) (edge *gx-redge*) (wt *gx-rwt*))
    (declare (type u32 c) (type (simple-array u32 (3)) px py eqx eqy edge wt))
    (dotimes (k 3)
      (let ((var (aref (gx-rect-var x) (* 32 k))))
        (if (= var 0)
            (setf (aref px k) (gx-cf x 0) (aref py k) (gx-cf x 0))
            (let ((p (isa.spirv:spv-op m OpLoad v4 :new var)))
              (setf (aref px k) (gx-component x p 0) (aref py k) (gx-component x p 1))))))
    (dotimes (k 3)
      (let ((n (mod (+ k 1) 3)))
        (setf (aref eqx k) (isa.spirv:spv-op m OpFOrdEqual tb :new (aref px k) (aref px n))
              (aref eqy k) (isa.spirv:spv-op m OpFOrdEqual tb :new (aref py k) (aref py n)))))
    (dotimes (k 3)
      (let ((pr (mod (+ k 2) 3)))
        (setf (aref edge k)
              (isa.spirv:spv-op m OpLogicalOr tb :new
                                (isa.spirv:spv-op m OpLogicalAnd tb :new (aref eqx k) (aref eqy pr))
                                (isa.spirv:spv-op m OpLogicalAnd tb :new (aref eqy k) (aref eqx pr))))))
    ;; e: the right angle's corner; t: the corner given that this vertex is (corners 0..4)
    (let* ((e (isa.spirv:spv-op m OpSelect tu :new (aref edge 1) (gx-c x 1)
                                (isa.spirv:spv-op m OpSelect tu :new (aref edge 2) (gx-c x 2) (gx-c x 0))))
           (tt (isa.spirv:spv-op m OpSelect tu :new (isa.spirv:spv-op m OpULessThan tb :new c (gx-c x 3)) c
                                 (isa.spirv:spv-op m OpUMod tu :new
                                                   (isa.spirv:spv-op m OpIAdd tu :new e
                                                                     (isa.spirv:spv-op m OpISub tu :new c (gx-c x 2)))
                                                   (gx-c x 3))))
           (corner5 (isa.spirv:spv-op m OpIEqual tb :new c (gx-c x 5))))
      (declare (type u32 e tt corner5))
      (dotimes (k 3)
        (setf (aref wt k)
              (isa.spirv:spv-op m OpSelect tf :new corner5
                                (isa.spirv:spv-op m OpSelect tf :new (aref edge k) (gx-cf x #xBF800000) (gx-cf x #x3F800000))
                                (isa.spirv:spv-op m OpSelect tf :new (isa.spirv:spv-op m OpIEqual tb :new tt (gx-c x k))
                                                  (gx-cf x #x3F800000) (gx-cf x 0))))))
    (dotimes (slot 31)
      (when (logbitp slot (gx-rect-used x))
        (let ((sum 0))
          (declare (type u32 sum))
          (dotimes (k 3)
            (let* ((var (aref (gx-rect-var x) (+ slot (* 32 k))))
                   (v (if (= var 0) (isa.spirv::sps-splat sh 0.0) (isa.spirv:spv-op m OpLoad v4 :new var)))
                   (term (isa.spirv:spv-op m OpVectorTimesScalar v4 :new v (aref wt k))))
              (setq sum (if (= k 0) term (isa.spirv:spv-op m OpFAdd v4 :new sum term)))))
          (isa.spirv::sps-output sh slot sum)))))
  nil)

(defun gcnspv-translate (x w ps-ena)
  "the module of the walked program W (its stage's) into X's words -> its word count, 0 when it cannot
   be translated (gx-failed: the opcode index + 1). GX-RECT 1: a rectangle list's vertex stage"
  (declare (type gcn-xl x) (type gcn-walk w) (type u32 ps-ena))
  (let* ((sh (gx-sh x)) (frag (= (gw-stage w) 1)) (comp (= (gw-stage w) 2)) (plan (gx-plan w))
         (rect (and (not frag) (not comp) (= (gx-rect x) 1))))
    (declare (type u32 plan))
    (setf (gx-depth x) 0 (gx-rect-used x) 0 (gx-rect-pass x) 0 (gx-lds-var x) 0)
    (unless frag (dotimes (i 96) (setf (aref (gx-rect-var x) i) 0)))
    (when (or frag comp) (setf (gx-rect x) 0))
    (unless (= plan 0)
      (setf (gx-failed x) (+ #x10000 plan) (gx-count x) 0)
      (return-from gcnspv-translate 0))
    (if comp
        (isa.spirv::sps-begin-compute sh (gx-cs-x x) (gx-cs-y x) (gx-cs-z x))
        (isa.spirv::sps-begin sh (if frag (gfx-code shade-stage fragment) (gfx-code shade-stage vertex))))
    (dotimes (i 128) (setf (aref (gx-sgpr-var x) i) 0))
    (dotimes (i 256) (setf (aref (gx-vgpr-var x) i) 0))
    (setf (gx-scc-id x) 0 (gx-data-var x) 0 (gx-failed x) 0 (gx-stage x) (gw-stage w) (gx-isa x) (gw-isa w)
          (gx-p-priv-u32 x) (isa.spirv:spv-op (gx-m x) OpTypePointer :new 'Private (gx-tu x)))
    (cond
      (comp
       (gx-compute-start x)
       (when (= (gx-trace x w) 0) (return-from gcnspv-translate (setf (gx-count x) 0))))
      (frag
        ;; the user SGPRs, EXEC (this lane), the stage's initial VGPRs
        (progn
          (dotimes (i 16) (gx-write-sgpr x i (gx-table x i)))
          (gx-write-sgpr x 126 (gx-c x 1))
          (gx-ps-inputs x ps-ena)
          (when (= (gx-trace x w) 0) (return-from gcnspv-translate (setf (gx-count x) 0)))))
      (t
        (let* ((m (gx-m x)) (i32 (isa.spirv::sps-t-i32 sh)) (tu (gx-tu x))
               (var (isa.spirv::spv-op-in m :types OpVariable (isa.spirv:spv-op m OpTypePointer :new 'Input i32) :new 'Input))
               (vi 0))
          (declare (type u32 vi))
          (isa.spirv:spv-op m OpDecorate var 'BuiltIn 'VertexIndex)
          (setf (aref (isa.spirv::sps-in-var sh) 31) var)
          (setq vi (isa.spirv:spv-op m OpBitcast tu :new (isa.spirv:spv-op m OpLoad i32 :new var)))
          (if rect
              (let* ((r3 (isa.spirv:spv-op m OpIMul tu :new (isa.spirv:spv-op m OpUDiv tu :new vi (gx-c x 6)) (gx-c x 3)))
                     (ind (gx-table x +gcn-rect-indices+))
                     (indexed (isa.spirv:spv-op m OpINotEqual (gx-tb x) :new ind (gx-c x 0))))
                (dotimes (k 3)
                  (let ((n (isa.spirv:spv-op m OpIAdd tu :new r3 (gx-c x k))))
                    (setf (gx-rect-pass x) k)
                    (gx-vertex-start x (isa.spirv:spv-op m OpSelect tu :new indexed
                                                         (gx-word x (isa.spirv:spv-op m OpIAdd tu :new ind n)) n))
                    (when (= (gx-trace x w) 0) (return-from gcnspv-translate (setf (gx-count x) 0)))))
                (gx-rect-finish x vi))
              (progn
                (gx-vertex-start x vi)
                (when (= (gx-trace x w) 0) (return-from gcnspv-translate (setf (gx-count x) 0))))))))

    (if (/= (gx-failed x) 0)
        (setf (gx-count x) 0)
        (setf (gx-count x) (isa.spirv::sps-finish sh (gx-words x))))
    (gx-count x)))

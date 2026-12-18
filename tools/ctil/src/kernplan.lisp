;;;; kernplan.lisp - ctil's declarative multi-target kernel compiler engine driving core:grv across proved compute ISAs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Replaces the interim fixed-target grvkern path (#2497): one declarative target table (*KERN-TARGETS*) drives
;;;; all proved core:grv -> host compute backends (SPIR-V "vk", RDNA2 "amdgpu", SM89 "d3dkmt_nv", Adreno ir3
;;;; "adreno", and Intel Gen9 EU "i915") behind a single uniform C ABI (engine KERNPLAN, stage 2->3).
;;;;
;;;; All engine entries take and return fixed-width integers (<= 64 bits, engine.h):
;;;;   - Memory binding state (bindings 0..15) and pending-load joins are tracked internally in *KRNP* across
;;;;     top-level, gamma (if/else), and theta (loop) regions; dirty bindings' final states are rooted at
;;;;     KERN-COMPILE-TARGET.
;;;;   - KERN-TARGET-COUNT / KERN-TARGET-NAME-BYTE / KERN-TARGET-MAX-PARAMS / KERN-TARGET-REQUIRED advertise the
;;;;     proved compute targets declaratively to tools/btil/src/kern.inc with zero hardcoded backend names or
;;;;     magic numbers in C.
;;;;   - KERN-COMPILE-TARGET compiles the current graph for target TID and exposes the resulting u32 blob
;;;;     (including any 2-word ISA header) through KERN-WORD-COUNT / KERN-WORD / KERN-WHY / KERN-WHY-KIND /
;;;;     KERN-INT64-P.

(in-package :isel)

;;; ---- C ABI constants (mirrored in tools/btil/src/kern.inc) -------------------------------------

(defconstant +krnp-bindings+ 16 "storage buffer bindings 0..15 (matches +GS-BINDINGS+)")
(defconstant +krnp-max-loads+ 64 "pending loads buffered per binding before auto-joining")
(defconstant +krnp-gamma-depth+ 32 "maximum nested gamma (if/else) depth")
(defconstant +krnp-theta-depth+ 16 "maximum nested theta (loop) depth")
(defconstant +krnp-max-carry+ 239 "maximum user carried values in a theta loop (256 - 16 - 1)")
(defconstant +krnp-max-gresults+ 240 "maximum user results in a gamma (256 - 16)")

(defconstant +krnp-loads-cap+ 1024)
(defconstant +krnp-gamma-states+ 512)
(defconstant +krnp-theta-inits+ 3824)
(defconstant +krnp-theta-states+ 256)
(defconstant +krnp-stage-cap+ 256)

;; Value type codes for KERN-CONST, KERN-ARG, KERN-OUT (matches core:grv)
(defconstant +krnp-type-u32+ +grv-u32+)
(defconstant +krnp-type-bool+ +grv-bool+)
(defconstant +krnp-type-state+ +grv-state+)
(defconstant +krnp-type-u64+ +grv-u64+)

;; Atomic operation codes for KERN-ATOMIC
(defconstant +krnp-atomic-add+ 0)
(defconstant +krnp-atomic-and+ 1)
(defconstant +krnp-atomic-or+ 2)

;; Refusal codes (0 ok, 1..5 match backend why codes, 6 kernplan API/capacity error)
(defconstant +krnp-why-ok+ 0)
(defconstant +krnp-why-no-plan+ 1)
(defconstant +krnp-why-unsupported+ 2)
(defconstant +krnp-why-binding+ 3)
(defconstant +krnp-why-capacity+ 4)
(defconstant +krnp-why-operand+ 5)
(defconstant +krnp-why-api+ 6)

;;; ---- Declarative compute target table ----------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *kern-targets*
    '(;; (id backend-name max-push-params required-p)
      (0 "vk"        16 1)
      (1 "amdgpu"     8 0)
      (2 "d3dkmt_nv" 16 0)
      (3 "adreno"    16 0)
      (4 "i915"       8 0))
    "Proved core:grv -> host compute targets exposed by kernplan."))

;;; ---- Opcode table for KERN-OP ------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *krnp-ops*
    '(;; 32-bit integer arithmetic, bitwise, shifts, div/rem, compares, select (0..22)
      (0  add      "add"      +grv-u32+  2)
      (1  sub      "sub"      +grv-u32+  2)
      (2  mul      "mul"      +grv-u32+  2)
      (3  and      "and"      +grv-u32+  2)
      (4  or       "or"       +grv-u32+  2)
      (5  xor      "xor"      +grv-u32+  2)
      (6  not      "not"      +grv-u32+  1)
      (7  shl      "shl"      +grv-u32+  2)
      (8  shr      "shr"      +grv-u32+  2)
      (9  asr      "asr"      +grv-u32+  2)
      (10 udiv     "udiv"     +grv-u32+  2)
      (11 urem     "urem"     +grv-u32+  2)
      (12 sdiv     "sdiv"     +grv-u32+  2)
      (13 srem     "srem"     +grv-u32+  2)
      (14 eq       "eq"       +grv-bool+ 2)
      (15 ne       "ne"       +grv-bool+ 2)
      (16 ult      "ult"      +grv-bool+ 2)
      (17 ule      "ule"      +grv-bool+ 2)
      (18 slt      "slt"      +grv-bool+ 2)
      (19 sle      "sle"      +grv-bool+ 2)
      (20 popcnt   "popcnt"   +grv-u32+  1)
      (21 clz      "clz"      +grv-u32+  1)
      (22 select   "select"   +grv-u32+  3)
      ;; Boolean logic (23..26)
      (23 band     "band"     +grv-bool+ 2)
      (24 bor      "bor"      +grv-bool+ 2)
      (25 bxor     "bxor"     +grv-bool+ 2)
      (26 bnot     "bnot"     +grv-bool+ 1)
      ;; 32-bit IEEE float (bits in u32) (27..54)
      (27 fadd     "fadd"     +grv-u32+  2)
      (28 fsub     "fsub"     +grv-u32+  2)
      (29 fmul     "fmul"     +grv-u32+  2)
      (30 fmad     "fmad"     +grv-u32+  3)
      (31 ffma     "ffma"     +grv-u32+  3)
      (32 fdiv     "fdiv"     +grv-u32+  2)
      (33 fsqrt    "fsqrt"    +grv-u32+  1)
      (34 fmin     "fmin"     +grv-u32+  2)
      (35 fmax     "fmax"     +grv-u32+  2)
      (36 fmin2    "fmin2"    +grv-u32+  2)
      (37 fmax2    "fmax2"    +grv-u32+  2)
      (38 frcp     "frcp"     +grv-u32+  1)
      (39 frsq     "frsq"     +grv-u32+  1)
      (40 ffloor   "ffloor"   +grv-u32+  1)
      (41 ftrunc   "ftrunc"   +grv-u32+  1)
      (42 ffract   "ffract"   +grv-u32+  1)
      (43 fround   "fround"   +grv-u32+  1)
      (44 flt      "flt"      +grv-bool+ 2)
      (45 fle      "fle"      +grv-bool+ 2)
      (46 feq      "feq"      +grv-bool+ 2)
      (47 fne      "fne"      +grv-bool+ 2)
      (48 f2i      "f2i"      +grv-u32+  1)
      (49 f2u      "f2u"      +grv-u32+  1)
      (50 i2f      "i2f"      +grv-u32+  1)
      (51 u2f      "u2f"      +grv-u32+  1)
      (52 f2h      "f2h"      +grv-u32+  1)
      (53 h2f      "h2f"      +grv-u32+  1)
      (54 fquant16 "fquant16" +grv-u32+  1)
      ;; 64-bit integer (55..80)
      (55 sext64   "sext64"   +grv-u64+  1)
      (56 zext64   "zext64"   +grv-u64+  1)
      (57 trunc64  "trunc64"  +grv-u32+  1)
      (58 hi64     "hi64"     +grv-u32+  1)
      (59 pack64   "pack64"   +grv-u64+  2)
      (60 add64    "add64"    +grv-u64+  2)
      (61 sub64    "sub64"    +grv-u64+  2)
      (62 mul64    "mul64"    +grv-u64+  2)
      (63 and64    "and64"    +grv-u64+  2)
      (64 or64     "or64"     +grv-u64+  2)
      (65 xor64    "xor64"    +grv-u64+  2)
      (66 not64    "not64"    +grv-u64+  1)
      (67 shl64    "shl64"    +grv-u64+  2)
      (68 shr64    "shr64"    +grv-u64+  2)
      (69 asr64    "asr64"    +grv-u64+  2)
      (70 udiv64   "udiv64"   +grv-u64+  2)
      (71 urem64   "urem64"   +grv-u64+  2)
      (72 sdiv64   "sdiv64"   +grv-u64+  2)
      (73 srem64   "srem64"   +grv-u64+  2)
      (74 eq64     "eq64"     +grv-bool+ 2)
      (75 ne64     "ne64"     +grv-bool+ 2)
      (76 ult64    "ult64"    +grv-bool+ 2)
      (77 ule64    "ule64"    +grv-bool+ 2)
      (78 slt64    "slt64"    +grv-bool+ 2)
      (79 sle64    "sle64"    +grv-bool+ 2)
      (80 select64 "select64" +grv-u64+  3))))

(defmacro define-krnp-ops ()
  "Generate +KRNP-OP-*+ constants and KRNP-EMIT-OP from *KRNP-OPS*."
  `(progn
     ,@(loop for (code sym kind rtype nargs) in *krnp-ops*
             collect `(defconstant ,(intern (format nil "+KRNP-OP-~A+" sym) :isel) ,code))
     (defun krnp-emit-op (op a b c)
       "Build a grv compute node for KERN-OP opcode OP on operands A, B, C."
       (declare (type u32 op a b c))
       (the u32
            (case op
              ,@(loop for (code sym kind rtype nargs) in *krnp-ops*
                      collect `(,code
                                (the u32
                                     (grv-node ,(grv-kind-number kind) ,rtype 0
                                               ,(if (>= nargs 1) 'a 0)
                                               ,(if (>= nargs 2) 'b 0)
                                               ,(if (>= nargs 3) 'c 0)
                                               ,nargs))))
              (otherwise (krnp-refuse +krnp-why-api+ op)))))))

(defmacro define-krnp-target-queries ()
  "Generate static target metadata query helpers from *KERN-TARGETS*."
  `(progn
     (defun krnp-target-count-val ()
       (the u32 ,(length *kern-targets*)))
     (defun krnp-target-name-byte-val (tid idx)
       (declare (type u32 tid idx))
       (the u32
            (case tid
              ,@(loop for (id name mp req) in *kern-targets*
                      collect `(,id
                                (case idx
                                  ,@(loop for i from 0 below (length name)
                                          collect `(,i ,(char-code (char name i))))
                                  (otherwise 0))))
              (otherwise 0))))
     (defun krnp-target-max-params-val (tid)
       (declare (type u32 tid))
       (the u32
            (case tid
              ,@(loop for (id name mp req) in *kern-targets*
                      collect `(,id ,mp))
              (otherwise 16))))
     (defun krnp-target-required-val (tid)
       (declare (type u32 tid))
       (the u32
            (case tid
              ,@(loop for (id name mp req) in *kern-targets*
                      collect `(,id ,req))
              (otherwise 0))))))

;;; ---- Engine store & helpers --------------------------------------------------------------------

(defstore krnps *krnp*
  (why)
  (why-kind)
  (last-target)
  (last-nwords)
  (last-nhdr)
  (last-hdr0)
  (last-hdr1)
  (last-why)
  (last-why-kind)
  (last-int64)
  (gamma-sp)
  (theta-sp)
  (state +krnp-bindings+)
  (dirty +krnp-bindings+)
  (nloads +krnp-bindings+)
  (loads +krnp-loads-cap+)
  (user-stage +krnp-stage-cap+)
  (g-rt +krnp-gamma-depth+)
  (g-re +krnp-gamma-depth+)
  (g-state +krnp-gamma-states+)
  (t-ncarry +krnp-theta-depth+)
  (t-init +krnp-theta-inits+)
  (t-state +krnp-theta-states+))

(defmacro krnp-g (slot &optional i)
  "Access *KRNP* slot (or element I of an array slot)."
  (if i
      `(aref (,(intern (format nil "KRNPS-~A" slot) :isel) *krnp*) ,i)
      `(,(intern (format nil "KRNPS-~A" slot) :isel) *krnp*)))

(defun krnp-refuse (why kind)
  "Record the first kernplan refusal code WHY and KIND; returns 0."
  (declare (type u32 why kind))
  (when (= (krnp-g why) 0)
    (setf (krnp-g why) why (krnp-g why-kind) kind))
  0)

(define-krnp-ops)
(define-krnp-target-queries)

(defun krnp-flush-binding (b)
  "Join any pending loads on binding B into its current memory state."
  (declare (type u32 b))
  (let ((n (krnp-g nloads b)))
    (declare (type u32 n))
    (when (> n 0)
      (grv-stage 0 (krnp-g state b))
      (let ((base (* b +krnp-max-loads+)))
        (declare (type u32 base))
        (dotimes (i n)
          (grv-stage (+ i 1) (krnp-g loads (+ base i)))))
      (setf (krnp-g state b) (grv-join (+ n 1))
            (krnp-g nloads b) 0)))
  (krnp-g state b))

(defun krnp-flush-all ()
  "Join pending loads across all bindings 0..15."
  (dotimes (b +krnp-bindings+)
    (krnp-flush-binding b))
  0)

;;; ---- Engine entries ----------------------------------------------------------------------------

(defmacro krnp-entry (name c-name lambda-list &body body)
  "Define a kernplan engine entry lowered by ctil stage 2->3 as krnp_<c-name>."
  `(define-engine-entry kernplan ,name ,c-name ,lambda-list ,@body))

(krnp-entry kern-target-count "target_count" ()
  "Number of proved compute targets in *KERN-TARGETS*."
  (krnp-target-count-val))

(krnp-entry kern-target-name-byte "target_name_byte" (tid idx)
  "ASCII byte IDX of target TID's backend name (0 at end or out of range)."
  (declare (type u32 tid idx))
  (krnp-target-name-byte-val tid idx))

(krnp-entry kern-target-max-params "target_max_params" (tid)
  "Maximum push parameter words for target TID before spilling to storage buffer 0."
  (declare (type u32 tid))
  (krnp-target-max-params-val tid))

(krnp-entry kern-target-required "target_required" (tid)
  "1 when target TID is required for a loop to be GPU-eligible, 0 when optional raw ISA."
  (declare (type u32 tid))
  (krnp-target-required-val tid))

(krnp-entry kern-reset "reset" ()
  "Reset core:grv + target backend state and initialize memory state0 for bindings 0..15."
  (grv-reset)
  (setq *grv-expand-slot* 0
        *grvspv-why* 0
        *grvspv-why-kind* 0
        *gs-words-n* 0
        *gs-ban-srem* 0
        *gs-spec-wg* 1
        *gs-spec-wg-id* 0
        *gs-spec-wg-default* 0
        *grvrdna-why* 0
        *grvrdna-why-kind* 0
        *grvadreno-why* 0
        *grvadreno-why-kind* 0
        *grvi915-why* 0
        *grvi915-why-kind* 0)
  (setf (krnp-g why) 0 (krnp-g why-kind) 0
        (krnp-g last-target) 0 (krnp-g last-nwords) 0 (krnp-g last-nhdr) 0
        (krnp-g last-hdr0) 0 (krnp-g last-hdr1) 0
        (krnp-g last-why) 0 (krnp-g last-why-kind) 0 (krnp-g last-int64) 0
        (krnp-g gamma-sp) 0 (krnp-g theta-sp) 0)
  (dotimes (b +krnp-bindings+)
    (setf (krnp-g state b) (grv-node (grv-kind "state0") +grv-state+ b 0 0 0 0)
          (krnp-g dirty b) 0
          (krnp-g nloads b) 0))
  0)

(krnp-entry kern-const "const" (val ty)
  "Create or CSE a 32-bit u32 (+KRNP-TYPE-U32+) or bool (+KRNP-TYPE-BOOL+) constant node."
  (declare (type u32 val ty))
  (let ((gty (if (= ty +grv-bool+) +grv-bool+ +grv-u32+)))
    (declare (type u32 gty))
    (the u32 (grv-make (grv-kind "const") gty (if (= gty +grv-bool+) (if (= val 0) 0 1) val) 0 0 0 0))))

(krnp-entry kern-const64 "const64" (val)
  "Create or CSE a 64-bit integer constant node."
  (declare (type u64 val))
  (the u32 (grv-const64 val)))

(krnp-entry kern-param "param" (index)
  "Uniform parameter word INDEX."
  (declare (type u32 index))
  (the u32 (grv-node (grv-kind "param") +grv-u32+ index 0 0 0 0)))

(krnp-entry kern-gid "gid" (comp)
  "WorkgroupId component COMP (0=x, 1=y, 2=z)."
  (declare (type u32 comp))
  (the u32 (grv-node (grv-kind "group-id") +grv-u32+ (logand comp 3) 0 0 0 0)))

(krnp-entry kern-lid "lid" (comp)
  "LocalInvocationId component COMP (0=x, 1=y, 2=z)."
  (declare (type u32 comp))
  (the u32 (grv-node (grv-kind "local-id") +grv-u32+ (logand comp 3) 0 0 0 0)))

(krnp-entry kern-op "op" (op a b c)
  "Emit compute node for +KRNP-OP-*+ opcode OP with operands A, B, C."
  (declare (type u32 op a b c))
  (the u32 (krnp-emit-op op a b c)))

(krnp-entry kern-load "load" (binding addr)
  "Load a 32-bit word at byte address ADDR from storage buffer BINDING (0..15)."
  (declare (type u32 binding addr))
  (when (>= binding +krnp-bindings+)
    (return-from kern-load (krnp-refuse +krnp-why-binding+ binding)))
  (when (>= (krnp-g nloads binding) +krnp-max-loads+)
    (krnp-flush-binding binding))
  (let* ((st (krnp-g state binding))
         (ld (grv-node (grv-kind "load") +grv-u32+ binding st addr 0 2))
         (nl (krnp-g nloads binding)))
    (declare (type u32 st ld nl))
    (setf (krnp-g loads (+ (* binding +krnp-max-loads+) nl)) ld
          (krnp-g nloads binding) (+ nl 1))
    ld))

(krnp-entry kern-store "store" (binding addr val)
  "Store 32-bit word VAL at byte address ADDR in storage buffer BINDING (0..15) -> new state."
  (declare (type u32 binding addr val))
  (when (>= binding +krnp-bindings+)
    (return-from kern-store (krnp-refuse +krnp-why-binding+ binding)))
  (let* ((st0 (krnp-flush-binding binding))
         (st1 (grv-node (grv-kind "store") +grv-state+ binding st0 addr val 3)))
    (declare (type u32 st0 st1))
    (setf (krnp-g state binding) st1
          (krnp-g dirty binding) 1)
    st1))

(krnp-entry kern-atomic "atomic" (op binding addr val)
  "Atomic RMW (0=add, 1=and, 2=or) at byte address ADDR in BINDING with VAL -> old value."
  (declare (type u32 op binding addr val))
  (when (>= binding +krnp-bindings+)
    (return-from kern-atomic (krnp-refuse +krnp-why-binding+ binding)))
  (when (> op +krnp-atomic-or+)
    (return-from kern-atomic (krnp-refuse +krnp-why-api+ op)))
  (krnp-flush-all)
  (dotimes (b +krnp-bindings+)
    (grv-stage b (krnp-g state b)))
  (let ((node (cond ((= op +krnp-atomic-add+) (grv-atomic-add binding +krnp-bindings+ addr val))
                    ((= op +krnp-atomic-and+) (grv-atomic-and binding +krnp-bindings+ addr val))
                    (t (grv-atomic-or binding +krnp-bindings+ addr val)))))
    (declare (type u32 node))
    (dotimes (b +krnp-bindings+)
      (setf (krnp-g state b) (grv-out node (+ b 1) +grv-state+)))
    (setf (krnp-g dirty binding) 1)
    (grv-out node 0 +grv-u32+)))

(krnp-entry kern-stage "stage" (idx node)
  "Stage NODE at result/carried index IDX for the next GAMMA-SPLIT/CLOSE or THETA-OPEN/CLOSE."
  (declare (type u32 idx node))
  (when (>= idx +krnp-stage-cap+)
    (return-from kern-stage (krnp-refuse +krnp-why-capacity+ idx)))
  (setf (krnp-g user-stage idx) node)
  node)

(krnp-entry kern-gamma-open "gamma_open" ()
  "Open a structured gamma (if/else) then-region -> region id."
  (let ((sp (krnp-g gamma-sp)))
    (declare (type u32 sp))
    (when (>= sp +krnp-gamma-depth+)
      (return-from kern-gamma-open (krnp-refuse +krnp-why-capacity+ 0)))
    (krnp-flush-all)
    (let ((base (* sp +krnp-bindings+))
          (rt (grv-region-open)))
      (declare (type u32 base rt))
      (dotimes (b +krnp-bindings+)
        (setf (krnp-g g-state (+ base b)) (krnp-g state b)))
      (setf (krnp-g g-rt sp) rt
            (krnp-g g-re sp) 0
            (krnp-g gamma-sp) (+ sp 1))
      rt)))

(krnp-entry kern-gamma-split "gamma_split" (nres)
  "Close the current gamma then-region with NRES staged results and open its else-region -> else region id."
  (declare (type u32 nres))
  (let ((sp (krnp-g gamma-sp)))
    (declare (type u32 sp))
    (when (= sp 0)
      (return-from kern-gamma-split (krnp-refuse +krnp-why-api+ 0)))
    (when (> nres +krnp-max-gresults+)
      (return-from kern-gamma-split (krnp-refuse +krnp-why-capacity+ nres)))
    (krnp-flush-all)
    (dotimes (k nres)
      (grv-stage k (krnp-g user-stage k)))
    (dotimes (b +krnp-bindings+)
      (grv-stage (+ nres b) (krnp-g state b)))
    (let* ((idx (- sp 1))
           (base (* idx +krnp-bindings+))
           (rt (krnp-g g-rt idx)))
      (declare (type u32 idx base rt))
      (grv-region-close rt (+ nres +krnp-bindings+))
      (dotimes (b +krnp-bindings+)
        (setf (krnp-g state b) (krnp-g g-state (+ base b))
              (krnp-g nloads b) 0))
      (let ((re (grv-region-open)))
        (declare (type u32 re))
        (setf (krnp-g g-re idx) re)
        re))))

(krnp-entry kern-gamma-close "gamma_close" (pred nres)
  "Close the current gamma else-region with NRES staged results and emit gamma on PRED -> gamma node."
  (declare (type u32 pred nres))
  (let ((sp (krnp-g gamma-sp)))
    (declare (type u32 sp))
    (when (= sp 0)
      (return-from kern-gamma-close (krnp-refuse +krnp-why-api+ 0)))
    (when (> nres +krnp-max-gresults+)
      (return-from kern-gamma-close (krnp-refuse +krnp-why-capacity+ nres)))
    (krnp-flush-all)
    (dotimes (k nres)
      (grv-stage k (krnp-g user-stage k)))
    (dotimes (b +krnp-bindings+)
      (grv-stage (+ nres b) (krnp-g state b)))
    (let* ((idx (- sp 1))
           (rt (krnp-g g-rt idx))
           (re (krnp-g g-re idx)))
      (declare (type u32 idx rt re))
      (setf (krnp-g gamma-sp) idx)
      (grv-region-close re (+ nres +krnp-bindings+))
      (let ((g (grv-gamma pred rt re)))
        (declare (type u32 g))
        (dotimes (b +krnp-bindings+)
          (setf (krnp-g state b) (grv-out g (+ nres b) +grv-state+)
                (krnp-g nloads b) 0))
        g))))

(krnp-entry kern-theta-open "theta_open" (ncarry)
  "Open a structured theta loop with NCARRY initial values previously staged -> theta region id."
  (declare (type u32 ncarry))
  (let ((sp (krnp-g theta-sp)))
    (declare (type u32 sp))
    (when (or (>= sp +krnp-theta-depth+) (> ncarry +krnp-max-carry+))
      (return-from kern-theta-open (krnp-refuse +krnp-why-capacity+ ncarry)))
    (let ((ibase (* sp +krnp-max-carry+))
          (sbase (* sp +krnp-bindings+)))
      (declare (type u32 ibase sbase))
      (dotimes (k ncarry)
        (setf (krnp-g t-init (+ ibase k)) (krnp-g user-stage k)))
      (krnp-flush-all)
      (dotimes (b +krnp-bindings+)
        (setf (krnp-g t-state (+ sbase b)) (krnp-g state b)))
      (let ((r (grv-theta-open (+ ncarry +krnp-bindings+))))
        (declare (type u32 r))
        (setf (krnp-g t-ncarry sp) ncarry
              (krnp-g theta-sp) (+ sp 1))
        (dotimes (b +krnp-bindings+)
          (setf (krnp-g state b) (grv-arg r (+ ncarry b) +grv-state+)
                (krnp-g nloads b) 0))
        r))))

(krnp-entry kern-theta-close "theta_close" (region ncarry)
  "Close theta REGION with NCARRY next values + continue predicate staged -> theta node."
  (declare (type u32 region ncarry))
  (let ((sp (krnp-g theta-sp)))
    (declare (type u32 sp))
    (when (= sp 0)
      (return-from kern-theta-close (krnp-refuse +krnp-why-api+ 0)))
    (let* ((idx (- sp 1))
           (expected (krnp-g t-ncarry idx)))
      (declare (type u32 idx expected))
      (when (or (/= ncarry expected) (> ncarry +krnp-max-carry+))
        (return-from kern-theta-close (krnp-refuse +krnp-why-api+ ncarry)))
      (krnp-flush-all)
      (dotimes (k ncarry)
        (grv-stage k (krnp-g user-stage k)))
      (dotimes (b +krnp-bindings+)
        (grv-stage (+ ncarry b) (krnp-g state b)))
      (grv-stage (+ ncarry +krnp-bindings+) (krnp-g user-stage ncarry))
      (grv-region-close region (+ ncarry +krnp-bindings+ 1))
      (let ((ibase (* idx +krnp-max-carry+))
            (sbase (* idx +krnp-bindings+)))
        (declare (type u32 ibase sbase))
        (dotimes (k ncarry)
          (grv-stage k (krnp-g t-init (+ ibase k))))
        (dotimes (b +krnp-bindings+)
          (grv-stage (+ ncarry b) (krnp-g t-state (+ sbase b)))))
      (setf (krnp-g theta-sp) idx)
      (let ((th (grv-theta region (+ ncarry +krnp-bindings+))))
        (declare (type u32 th))
        (dotimes (b +krnp-bindings+)
          (setf (krnp-g state b) (grv-out th (+ ncarry b) +grv-state+)
                (krnp-g nloads b) 0))
        th))))

(krnp-entry kern-arg "arg" (region idx ty)
  "Loop-carried input IDX of theta REGION with type TY (+KRNP-TYPE-*+)."
  (declare (type u32 region idx ty))
  (grv-arg region idx ty))

(krnp-entry kern-out "out" (node idx ty)
  "Output IDX of gamma/theta/atomic tuple NODE with type TY (+KRNP-TYPE-*+)."
  (declare (type u32 node idx ty))
  (grv-out node idx ty))

(krnp-entry kern-compile-target "compile_target" (tid ban-srem wg-default)
  "Root dirty binding states and compile graph for target TID -> total u32 blob word count or 0."
  (declare (type u32 tid ban-srem wg-default))
  (setf (krnp-g last-target) tid
        (krnp-g last-nwords) 0
        (krnp-g last-nhdr) 0
        (krnp-g last-hdr0) 0
        (krnp-g last-hdr1) 0
        (krnp-g last-why) 0
        (krnp-g last-why-kind) 0
        (krnp-g last-int64) 0)
  (when (/= (krnp-g why) 0)
    (setf (krnp-g last-why) (krnp-g why)
          (krnp-g last-why-kind) (krnp-g why-kind))
    (return-from kern-compile-target 0))
  (when (or (/= (krnp-g gamma-sp) 0) (/= (krnp-g theta-sp) 0))
    (krnp-refuse +krnp-why-api+ 0)
    (setf (krnp-g last-why) +krnp-why-api+)
    (return-from kern-compile-target 0))
  (krnp-flush-all)
  (dotimes (b +krnp-bindings+)
    (when (/= (krnp-g dirty b) 0)
      (grv-root (krnp-g state b))))
  (case tid
    ;; 0: "vk" — GLCompute SPIR-V with SpecId 0 workgroup size
    (0
     (let ((wg (if (= wg-default 0) 64 wg-default)))
       (declare (type u32 wg))
       (setq *gs-ban-srem* (if (= ban-srem 0) 0 1)
             *gs-spec-wg* 1
             *gs-spec-wg-id* 0
             *gs-spec-wg-default* wg)
       (let ((w (grvspv-compile :ban-srem *gs-ban-srem* :spec-wg 1 :spec-wg-id 0 :wg-x wg)))
         (declare (type u32 w))
         (setf (krnp-g last-why) *grvspv-why*
               (krnp-g last-why-kind) *grvspv-why-kind*
               (krnp-g last-int64) (if (/= *gs-int64* 0) 1 0))
         (when (and (> w 0) (= *grvspv-why* 0))
           (setf (krnp-g last-nwords) w)
           (return-from kern-compile-target w))
         0)))
    ;; 1: "amdgpu" — raw RDNA2 GFX10.3 wave32 (2-word header: 'RDN2', vgprs | (sgprs << 16))
    (1
     (let ((n (grvrdna-compile)))
       (declare (type u32 n))
       (setf (krnp-g last-why) *grvrdna-why*
             (krnp-g last-why-kind) *grvrdna-why-kind*)
       (when (and (> n 0) (= *grvrdna-why* 0))
         (setf (krnp-g last-nhdr) 2
               (krnp-g last-hdr0) #x52444E32
               (krnp-g last-hdr1) (logior (logand *grvrdna-vgprs* #xFFFF)
                                          (ash (logand *grvrdna-sgprs* #xFFFF) 16))
               (krnp-g last-nwords) (+ n 2))
         (return-from kern-compile-target (+ n 2)))
       0))
    ;; 2: "d3dkmt_nv" — raw SM89 Ada SASS (2-word header: 'SM89', gpr-count)
    (2
     (let ((n (grvsm89-compile-static))
           (w (grvsm89-why-code)))
       (declare (type u32 n w))
       (setf (krnp-g last-why) w
             (krnp-g last-why-kind) 0)
       (when (and (> n 0) (= w 0))
         (setf (krnp-g last-nhdr) 2
               (krnp-g last-hdr0) #x534D3839
               (krnp-g last-hdr1) (grvsm89-gpr-count)
               (krnp-g last-nwords) (+ n 2))
         (return-from kern-compile-target (+ n 2)))
       0))
    ;; 3: "adreno" — raw Qualcomm ir3 (2-word header: 'ADR3', footprint | (branchstack << 16))
    (3
     (let ((n (grvadreno-compile)))
       (declare (type u32 n))
       (setf (krnp-g last-why) *grvadreno-why*
             (krnp-g last-why-kind) *grvadreno-why-kind*)
       (when (and (> n 0) (= *grvadreno-why* 0))
         (let ((tot (+ (* 2 n) 2)))
           (declare (type u32 tot))
           (setf (krnp-g last-nhdr) 2
                 (krnp-g last-hdr0) #x41445233
                 (krnp-g last-hdr1) (logior (logand *ad-footprint* #xFFFF)
                                            (ash (logand *ad-stack* #xFFFF) 16))
                 (krnp-g last-nwords) tot)
           (return-from kern-compile-target tot)))
       0))
    ;; 4: "i915" — raw Intel Gen9 EU SIMD16 (2-word header: 'I915', insn-count)
    (4
     (let ((n (grvi915-compile)))
       (declare (type u32 n))
       (setf (krnp-g last-why) *grvi915-why*
             (krnp-g last-why-kind) *grvi915-why-kind*)
       (when (and (> n 0) (= *grvi915-why* 0))
         (let ((tot (+ (* 4 n) 2)))
           (declare (type u32 tot))
           (setf (krnp-g last-nhdr) 2
                 (krnp-g last-hdr0) #x49393135
                 (krnp-g last-hdr1) n
                 (krnp-g last-nwords) tot)
           (return-from kern-compile-target tot)))
       0))
    (otherwise
     (setf (krnp-g last-why) +krnp-why-api+
           (krnp-g last-why-kind) tid)
     0)))

(krnp-entry kern-why "why" ()
  "Refusal reason code of the last KERN-COMPILE-TARGET (0 on success)."
  (the u32 (if (/= (krnp-g why) 0) (krnp-g why) (krnp-g last-why))))

(krnp-entry kern-why-kind "why_kind" ()
  "Node kind / binding / opcode associated with KERN-WHY."
  (the u32 (if (/= (krnp-g why) 0) (krnp-g why-kind) (krnp-g last-why-kind))))

(krnp-entry kern-int64-p "int64_p" ()
  "1 if the last compiled target blob uses 64-bit integers, else 0."
  (the u32 (krnp-g last-int64)))

(krnp-entry kern-word-count "word_count" ()
  "Total 32-bit words in the last compiled target blob (including any header)."
  (the u32 (krnp-g last-nwords)))

(krnp-entry kern-word "word" (idx)
  "32-bit word IDX (0 .. KERN-WORD-COUNT - 1) of the last compiled target blob."
  (declare (type u32 idx))
  (let ((tot (krnp-g last-nwords))
        (nhdr (krnp-g last-nhdr)))
    (declare (type u32 tot nhdr))
    (when (>= idx tot)
      (return-from kern-word 0))
    (when (< idx nhdr)
      (return-from kern-word (if (= idx 0) (krnp-g last-hdr0) (krnp-g last-hdr1))))
    (let ((off (- idx nhdr)))
      (declare (type u32 off))
      (the u32
           (case (krnp-g last-target)
             (0 (aref *gs-words* off))
             (1 (aref *rd-code* off))
             (2 (grvsm89-word off))
             (3 (let ((q (aref *ad-code* (ash off -1))))
                  (declare (type u64 q))
                  (wrap 32 (if (= (logand off 1) 0) q (ash q -32)))))
             (4 (let ((q (aref isa.i915::*eu-code* (ash off -1))))
                  (declare (type u64 q))
                  (wrap 32 (if (= (logand off 1) 0) q (ash q -32)))))
             (otherwise 0))))))

#+ctil (%engine 'kernplan)

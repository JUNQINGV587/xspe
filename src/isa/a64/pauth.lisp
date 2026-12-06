;;;; pauth.lisp - A64's pointer authentication (FEAT_PAuth) at EL0, with the keys disabled, from the stubs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The execute functions of a64.sail ([SCARLETNX], from [SAILARM]):
;;;; execute_aarch64_instrs_integer_pac_*, _pac_strip_*, _pac_pacga_dp_2src,
;;;; _branch_unconditional_register (BRAA .. RETAB) and
;;;; _memory_single_general_immediate_signed_pac (LDRAA, LDRAB). An
;;;; instruction of the model feature :pauth (ARMv8.3's FEAT_PAuth): the a78c
;;;; model has it; in el0 and a57 (ARMv8.0) the encodings outside the hint
;;;; space are undefined, and the hints (PACIASP, AUTIASP, XPACLRI ...) are
;;;; NOPs, as they are on an ARMv8.0 core.
;;;;
;;;; HYPOTHESIS (Maty's answer (a) to Q4 of the Switch 2's plan): Horizon runs
;;;; EL0 with SCTLR_EL1.EnIA, EnIB, EnDA and EnDB clear, as ScarletNX does
;;;; ([SCARLETNX] nx.sail): AddPACIA .. AddPACDB and AuthIA .. AuthDB return
;;;; the pointer as it is, so a signed pointer is the pointer and an
;;;; authentication never fails. No source says what Horizon on the Switch 2
;;;; sets. PAC-ADD and PAC-AUTH below are the only place of that choice: a
;;;; model with the keys enabled (QARMA, the a64-pauth switch of the plan's
;;;; option (b)) changes them and nothing else.
;;;;
;;;; XPAC strips the code whatever the keys' state (Strip): the bits above
;;;; the address get bit 55, the half of the address space. With no top-byte
;;;; ignore and :va-bits 39 (model/a78c.lisp) that is bits 63 .. 39.
;;;;
;;;; PACGA has no enable bit: it always answers a code in bits 63 .. 32 under
;;;; the generic key, the low half 0. With no key modelled, the code is
;;;; ScarletNX's fixed mix of Xn and Xm|SP (nx.sail, AddPACGA): what a program
;;;; signs with it, it checks later with the same instruction, which answers
;;;; the same. HYPOTHESIS too: the console's QARMA code with its key differs.

(in-package :isa.a64)

;; AddPAC<KEY>(X, MODIFIER): the keys are disabled, so X
(defmacro pac-add (key x modifier)
  (declare (ignore key modifier))
  x)
;; Auth<KEY>(X, MODIFIER): the keys are disabled, so X; no failure
(defmacro pac-auth (key x modifier)
  (declare (ignore key modifier))
  x)

;; Strip(X): bits 63 .. va-bits all bit 55 of X, the address below kept
(defmacro pac-strip (x)
  (let ((v (gensym "X")) (va (model-prop (isa-model 'a64) :va-bits)))
    `(let ((,v ,x))
       (logior (logand ,v ,(- (ash 1 va) 1))
               (if (= (bit-at ,v 55) 1) ,(- (ash 1 64) (ash 1 va)) 0)))))

;; AddPACGA(X, Y): ScarletNX's mix (above), its multipliers 2^64 / phi and
;; SplitMix64's second; the top half of the result, the low half 0
(defmacro pac-generic (x y)
  (let ((t1 (gensym "T")) (t2 (gensym "T")) (t3 (gensym "T")))
    `(let* ((,t1 (logxor ,x (wrap 64 (* ,y #x9E3779B97F4A7C15))))
            (,t2 (logxor ,t1 (ash ,t1 -29)))
            (,t3 (wrap 64 (* ,t2 #xBF58476D1CE4E5B9))))
       (ash (bit-field (logxor ,t3 (ash ,t3 -32)) 32 32) 32))))

;;; ---- PACIA .. AUTDB: Xd signed or authenticated ----------------------------------------
;; the modifier Xn|SP (Z 0), or 0 (Z 1: PACIZA .. AUTDZB, where Rn must be 31)
(defmacro pac-1src (op key)
  `(if (and (= z 1) (/= rn 31))
       (raise :illegal)
       (set-x rd 64 (,op ,key (xreg rd 64) (if (= z 1) 0 (xreg-sp rn 64))))))
(defa64 pacia (:doc "pacia, paciza") (:feature :pauth) (pac-1src pac-add :ia))
(defa64 pacib (:doc "pacib, pacizb") (:feature :pauth) (pac-1src pac-add :ib))
(defa64 pacda (:doc "pacda, pacdza") (:feature :pauth) (pac-1src pac-add :da))
(defa64 pacdb (:doc "pacdb, pacdzb") (:feature :pauth) (pac-1src pac-add :db))
(defa64 autia (:doc "autia, autiza") (:feature :pauth) (pac-1src pac-auth :ia))
(defa64 autib (:doc "autib, autizb") (:feature :pauth) (pac-1src pac-auth :ib))
(defa64 autda (:doc "autda, autdza") (:feature :pauth) (pac-1src pac-auth :da))
(defa64 autdb (:doc "autdb, autdzb") (:feature :pauth) (pac-1src pac-auth :db))

;;; ---- XPACI, XPACD, XPACLRI: the code stripped ----------------------------------------
(defa64 xpac (:doc "xpaci, xpacd") (:feature :pauth) (set-x rd 64 (pac-strip (xreg rd 64))))
(defa64 xpac-strip-hint (:doc "xpaclri") (:feature :pauth) (set-x 30 64 (pac-strip (xreg 30 64))))

;;; ---- PACGA: the generic code of Xn with the modifier Xm|SP ----------------------------
(defa64 pacga (:doc "pacga") (:feature :pauth) (set-x rd 64 (pac-generic (xreg rn 64) (xreg-sp rm 64))))

;;; ---- BRAA .. BLRABZ, RETAA, RETAB: a branch to an authenticated address ---------------
;; Xn authenticated with the modifier Xm|SP (Z 1), or 0 (Z 0, where Rm must
;; be 31: BRAAZ, BLRAAZ ...); M 1 is key B
(defmacro pac-target ()
  `(pac-auth (if (= m 1) :ib :ia) (xreg rn 64) (if (= z 1) (xreg-sp rm 64) 0)))
(defa64 bra (:doc "braa, brab, braaz, brabz") (:feature :pauth)
  (if (and (= z 0) (/= rm 31))
      (raise :illegal)
      (branch-to (pac-target))))
(defa64 blra (:doc "blraa, blrab, blraaz, blrabz") (:feature :pauth)
  (if (and (= z 0) (/= rm 31))
      (raise :illegal)
      (let ((target (pac-target)))
        (set-reg gpr 30 (wrap 64 (link-address)))
        (branch-to target))))
;; X30 authenticated with the modifier SP
(defa64 reta (:doc "retaa, retab") (:feature :pauth)
  (branch-to (pac-auth (if (= m 1) :ib :ia) (xreg 30 64) (xreg-sp 31 64))))

;;; ---- LDRAA, LDRAB: a doubleword at an authenticated address --------------------------
;; Xn|SP authenticated with the modifier 0 (M 1 is key B), + S:imm9 * 8;
;; W 1 writes the address back after the load (Rn = Rt, Rn not 31, runs as
;; the Sail writes it, as ldst.lisp's write-backs do: the address wins)
(defa64 ldra (:doc "ldraa, ldrab") (:feature :pauth)
  (let* ((base (progn (sp-align-check) (pac-auth (if (= m 1) :db :da) (xreg-sp rn 64) 0)))
         (addr (wrap 64 (+ base (ash (sext 10 (logior (ash s 9) imm9)) 3)))))
    (set-x rt 64 (mem 64 addr))
    (when (= w 1) (set-x-sp rn 64 addr))))

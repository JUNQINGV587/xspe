;;;; mips1.lisp - MIPS I semantics, for every model (the R3000A runs them as they are, the R5900 as MIPS III does).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each body is written from [MIPSIV] (whose MIPS I instructions are
;;;; described for 32- and 64-bit processors alike) and checked against
;;;; [R3000] for the 32-bit CPU, in the core vocabulary (docs/lisp.md). The
;;;; same body serves both models: DEFMIPS (defmips.lisp) resolves the model
;;;; helpers of state.lisp per model, so that on the R3000A a 32-bit result
;;;; is stored as it is and on the R5900 it is sign-extended to 64 bits
;;;; (SET-GPR32), comparisons read XLEN-bit signed values (SGPR), and a load
;;;; on the R3000A lands after its delay slot (SET-GPR-LOAD).
;;;;
;;;; :asm specs (asm.lisp): a field name, (simm f) a signed immediate in
;;;; field f, (b-rel f) a branch target (a label or a byte offset from the
;;;; delay slot), (j-abs f) a jump target (a label or an address in the same
;;;; 256 MiB region).

(in-package :isa.mips)

;;; ---- arithmetic ([MIPSIV] ADD ADDU ADDIU SUBU) ----------------------------------

;; ADD: "temp <- GPR[rs] + GPR[rt]; if (32_bit_arithmetic_overflow) then
;; SignalException(IntegerOverflow) else GPR[rd] <- sign_extend(temp31..0)"
(defmips add (:asm "add" rd rs rt) (:doc "Add Word")
  (if (= (add-overflow 32 (gpr rs) (gpr rt)) 1)
      (raise +exc-overflow+)
      (set-gpr32 rd (+ (gpr rs) (gpr rt)))))

;; ADDU: "temp <- GPR[rs] + GPR[rt]; GPR[rd] <- sign_extend(temp31..0)" (no
;; overflow exception)
(defmips addu (:asm "addu" rd rs rt) (:doc "Add Unsigned Word")
  (set-gpr32 rd (+ (gpr rs) (gpr rt))))

;; ADDIU: "temp <- GPR[rs] + sign_extend(immediate); GPR[rt] <- sign_extend(temp31..0)"
(defmips addiu (:asm "addiu" rt rs (simm imm)) (:doc "Add Immediate Unsigned Word")
  (set-gpr32 rt (+ (gpr rs) (sext 16 imm))))

;; SUBU: "temp <- GPR[rs] - GPR[rt]; GPR[rd] <- sign_extend(temp31..0)"
(defmips subu (:asm "subu" rd rs rt) (:doc "Subtract Unsigned Word")
  (set-gpr32 rd (- (gpr rs) (gpr rt))))

;;; ---- logical ([MIPSIV] AND OR XOR NOR ANDI ORI LUI) ----------------------------
;;; on the whole register: "GPR[rd] <- GPR[rs] and GPR[rt]"

(defmips and (:asm "and" rd rs rt) (:doc "And")
  (set-gpr rd (logand (gpr rs) (gpr rt))))

(defmips or (:asm "or" rd rs rt) (:doc "Or")
  (set-gpr rd (logior (gpr rs) (gpr rt))))

(defmips xor (:asm "xor" rd rs rt) (:doc "Exclusive Or")
  (set-gpr rd (logxor (gpr rs) (gpr rt))))

;; NOR: "GPR[rd] <- GPR[rs] nor GPR[rt]", XLEN bits
(defmips nor (:asm "nor" rd rs rt) (:doc "Not Or")
  (set-gprx rd (lognot (logior (gpr rs) (gpr rt)))))

;; ANDI, ORI: "GPR[rt] <- zero_extend(immediate) and GPR[rs]"
(defmips andi (:asm "andi" rt rs imm) (:doc "And Immediate")
  (set-gpr rt (logand (gpr rs) imm)))

(defmips ori (:asm "ori" rt rs imm) (:doc "Or Immediate")
  (set-gpr rt (logior (gpr rs) imm)))

;; LUI: "GPR[rt] <- sign_extend(immediate || 0^16)"
(defmips lui (:asm "lui" rt imm) (:doc "Load Upper Immediate")
  (set-gpr32 rt (ash imm 16)))

;;; ---- shifts and comparisons ([MIPSIV] SLL SLT SLTU) -------------------------------

;; SLL: "s <- sa; temp <- GPR[rt](31-s)..0 || 0^s; GPR[rd] <- sign_extend(temp)"
(defmips sll (:asm "sll" rd rt sa) (:doc "Shift Word Left Logical")
  (set-gpr32 rd (ash (wrap 32 (gpr rt)) sa)))

;; SLT: "if GPR[rs] < GPR[rt] then GPR[rd] <- 0^(GPRLEN-1) || 1 else 0",
;; signed; SLTU unsigned. Both compare the whole register.
(defmips slt (:asm "slt" rd rs rt) (:doc "Set on Less Than")
  (set-gpr rd (b2i (< (sgpr rs) (sgpr rt)))))

(defmips sltu (:asm "sltu" rd rs rt) (:doc "Set on Less Than Unsigned")
  (set-gpr rd (b2i (< (xgpr rs) (xgpr rt)))))

;;; ---- loads and stores ([MIPSIV] LW SW) -------------------------------------------------

;; LW: "vAddr <- sign_extend(offset) + GPR[base]; if vAddr1..0 /= 0 then
;; SignalException(AddressError) ... GPR[rt] <- sign_extend(memword)"
(defmips lw (:asm "lw" rt (simm imm) rs) (:doc "Load Word")
  (let ((a (vaddr rs imm)))
    (if (/= (wrap 2 a) 0)
        (raise +exc-adel+)
        (set-gpr-load rt (reg32 (mips-load 32 a))))))

;; SW: "memory[vAddr] <- GPR[rt]31..0"
(defmips sw (:asm "sw" rt (simm imm) rs) (:doc "Store Word")
  (let ((a (vaddr rs imm)))
    (if (/= (wrap 2 a) 0)
        (raise +exc-ades+)
        (mips-store 32 a (gpr rt)))))

;;; ---- branches and jumps ([MIPSIV] BEQ BNE J JAL JR) ----------------------------------
;;; "the instruction in the delay slot is executed" before the target

;; BEQ: "target <- sign_extend(offset || 0^2); condition <- GPR[rs] = GPR[rt];
;; if condition then PC <- PC + target" (PC the delay slot's address)
(defmips beq (:asm "beq" rs rt (b-rel offset)) (:doc "Branch on Equal")
  (when (= (gpr rs) (gpr rt))
    (branch-to (branch-target offset))))

(defmips bne (:asm "bne" rs rt (b-rel offset)) (:doc "Branch on Not Equal")
  (when (/= (gpr rs) (gpr rt))
    (branch-to (branch-target offset))))

;; J: "PC <- PC(GPRLEN-1)..28 || instr_index || 0^2", PC the delay slot's
(defmips j (:asm "j" (j-abs target)) (:doc "Jump")
  (branch-to (logior (logand (+ (mips-pc cpu) 4) #xF0000000) (ash target 2))))

;; JAL: as J, and "GPR[31] <- PC + 8"
(defmips jal (:asm "jal" (j-abs target)) (:doc "Jump and Link")
  (set-gpr 31 (reg32 (link-address)))
  (branch-to (logior (logand (+ (mips-pc cpu) 4) #xF0000000) (ash target 2))))

;; JR: "temp <- GPR[rs]; PC <- temp" (an address with its low two bits set
;; raises an address error at the fetch, exec.lisp)
(defmips jr (:asm "jr" rs) (:doc "Jump Register")
  (branch-to (gpr rs)))

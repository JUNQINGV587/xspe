;; The arm7tdmi model (src/isa/a32/model/arm7tdmi.lisp): ARMv4T with every
;; processor mode. The words are llvm-mc's (LLVM 19.1.7, --triple=armv5te
;; for A32, so that the ARMv5 words it refuses for armv4t are made too, and
;; --triple=thumbv4t for Thumb), run by the step; the values are worked
;; out by hand from [ARMARM5] (A2.2-A2.6 the modes and exceptions, A4.1.23
;; LDR's rotation and ARMv4's load of the pc, A7.1.17 Thumb's BL halves).
;; tdefs.lisp gives the helpers; the state carries over from one case to
;; the next.
(in-package :isa.a32)

(defun mode () (arm-mode *cpu*))
(defun tbit () (ldb (byte 1 5) (arm-cpsr *cpu*)))
;; HALVES at +P+ in Thumb, then STEPS steps (no Thumb instruction of this
;; model is 32 bits: each half is one)
(defun run-h (halves steps)
  (setf (arm-cpsr *cpu*) (dpb 1 (byte 1 5) (arm-cpsr *cpu*)))
  (setf (arm-exc *cpu*) 0 (arm-pc *cpu*) +p+)
  (let ((a +p+))
    (dolist (h halves) (mem-write 16 a h :le) (setq a (+ a 2))))
  (dotimes (i steps) (when (= (arm-exc *cpu*) 0) (arm-step *cpu*))))

;;; ---- the reset
(arm-reset *cpu*)
(want "reset: Supervisor, A32, I and F set" (logand (arm-cpsr *cpu*) #xFF) #xD3)
(want "  the pc at the vector base 0" (arm-pc *cpu*) 0)

;;; ---- what ARMv5 added is UNDEFINED
(run #xE16F0F11 nil)
(want "clz r0, r1: undefined" (exc) +exc-illegal+)
(run #xE12FFF31 nil)
(want "blx r1: undefined" (exc) +exc-illegal+)
(run #xE1020051 nil)
(want "qadd r0, r1, r2: undefined" (exc) +exc-illegal+)
(run #xE1C200D0 nil)
(want "ldrd r0, r1, [r2]: undefined" (exc) +exc-illegal+)
(run #xEE110F10 'mrc-a1)
(want "mrc p15, 0, r0, c1, c0, 0: no CP15, undefined" (exc) +exc-illegal+)

;;; ---- ARMv4's loads and stores
;; ldr r0, [r1] at 0x2001: the aligned word rotated right by 8
(wmem #x2000 #x11223344) (setr 1 #x2001)
(run #xE5910000 'ldr-i-a1)
(want "ldr r0, [r1] (0x2001): rotated" (rr 0) #x44112233)
;; ldr pc, [r1]: no interworking; bits 1-0 ignored, A32 kept
(wmem #x2000 #x3001) (setr 1 #x2000)
(run #xE591F000 'ldr-i-a1)
(want "ldr pc, [r1] (0x3001): pc" (arm-pc *cpu*) #x3000)
(want "  still A32" (tbit) 0)
;; ldmia r1!, {r0, r1, r2}: the base loaded, not written back
(wmem #x2000 1) (wmem #x2004 2) (wmem #x2008 3) (setr 1 #x2000)
(run #xE8B10007 'ldm-a1)
(want "ldmia r1!, {r0-r2}: r0" (rr 0) 1)
(want "  r1 the loaded value" (rr 1) 2)
(want "  r2" (rr 2) 3)
;; str pc, [r1]: the instruction's address + 12
(setr 1 #x2010)
(run #xE581F000 'str-i-a1)
(want "str pc, [r1]: 0x1000 + 12" (rmem #x2010) #x100C)
;; stmia r1!, {r0, r1, r2}: r1 not the lowest, the written-back value stored
(setr 1 #x2020)
(run #xE8A10007 'stm-a1)
(want "stmia r1!, {r0-r2}: [0x2024] the new base" (rmem #x2024) #x202C)
(want "  r1" (rr 1) #x202C)
;; swp r0, r2, [r1]; swpb r0, r2, [r1]
(wmem #x2030 #xAABBCCDD) (setr 1 #x2030) (setr 2 #x55)
(run #xE1010092 'swp-a1)
(want "swp r0, r2, [r1]: r0" (rr 0) #xAABBCCDD)
(want "  the word" (rmem #x2030) #x55)
(setr 1 #x2031) (setr 2 #x1234)
(run #xE1410092 'swp-a1)
(want "swpb r0, r2, [r1] (0x2031): r0" (rr 0) 0)
(want "  the word" (rmem #x2030) #x3455)

;;; ---- the modes and their banks
(setr 13 #x3F00)
;; msr cpsr_c, #0x1f: System mode, User's bank
(run #xE321F01F 'msr-i-a1)
(want "msr cpsr_c, #0x1f: System" (mode) +mode-sys+)
(want "  User's r13" (rr 13) 0)
(setr 13 #x3E00) (setr 14 #x1111)
;; svc #0, taken
(run #xEF000000 'svc-a1)
(want "svc #0: raised" (exc) +exc-syscall+)
(want "  taken" (arm-take-exception *cpu*) 1)
(want "  Supervisor" (mode) +mode-svc+)
(want "  its r13" (rr 13) #x3F00)
(want "  lr_svc, the next instruction" (rr 14) #x1004)
(want "  the pc, vector 0x08" (arm-pc *cpu*) 8)
(want "  I set" (ldb (byte 1 7) (arm-cpsr *cpu*)) 1)
(want "  SPSR_svc's mode" (logand (arm-spsr-of *cpu*) #xFF) #x1F)
;; mrs r0, spsr
(run #xE14F0000 'mrs-a1)
(want "mrs r0, spsr" (logand (rr 0) #xFF) #x1F)
;; movs pc, lr: back to System mode
(run #xE1B0F00E 'mov-r-a1)
(want "movs pc, lr: pc" (arm-pc *cpu*) #x1004)
(want "  System" (mode) +mode-sys+)
(want "  its r13" (rr 13) #x3E00)
;; the IRQ line: taken before the next instruction, I clear
(setf (arm-irq-line *cpu*) 1)
(wmem #x1000 #xE1A00000)
(setf (arm-pc *cpu*) #x1000 (arm-exc *cpu*) 0)
(arm-step *cpu*)
(want "irq: IRQ mode" (mode) +mode-irq+)
(want "  lr_irq, the next instruction + 4" (rr 14) #x1004)
(want "  the pc, vector 0x18" (arm-pc *cpu*) #x18)
(want "  I set, F clear" (ldb (byte 2 6) (arm-cpsr *cpu*)) 2)
(setf (arm-irq-line *cpu*) 0)
;; subs pc, lr, #4
(run #xE25EF004 'sub-i-a1)
(want "subs pc, lr, #4: pc" (arm-pc *cpu*) #x1000)
(want "  System" (mode) +mode-sys+)
;; the FIQ line with F clear
(setf (arm-fiq-line *cpu*) 1)
(setf (arm-pc *cpu*) #x1000)
(arm-step *cpu*)
(want "fiq: FIQ mode" (mode) +mode-fiq+)
(want "  the pc, vector 0x1c" (arm-pc *cpu*) #x1C)
(want "  I and F set" (ldb (byte 2 6) (arm-cpsr *cpu*)) 3)
(setf (arm-fiq-line *cpu*) 0)
;; FIQ's r8 is its own
(want "  r8_fiq" (rr 8) 0)
(setr 8 99)
(run #xE321F01F 'msr-i-a1)
(want "msr cpsr_c, #0x1f: User's r8 back" (rr 8) 0)
(setr 8 88)
(run #xE321F0D1 'msr-i-a1)
(want "msr cpsr_c, #0xd1: r8_fiq" (rr 8) 99)
;; msr cpsr_c, #0xd3: Supervisor; msr spsr_fsxc, r0
(run #xE321F0D3 'msr-i-a1)
(want "msr cpsr_c, #0xd3: Supervisor" (mode) +mode-svc+)
(want "  r8 User's" (rr 8) 88)
(setr 0 #x1F)
(run #xE16FF000 'msr-r-a1)
(want "msr spsr_fsxc, r0" (arm-spsr-of *cpu*) #x1F)
;; ldmia sp!, {r0, pc}^: the exception return
(setr 13 #x2100) (wmem #x2100 7) (wmem #x2104 #x4000)
(run #xE8FD8001 'ldm-e-a1)
(want "ldmia sp!, {r0, pc}^: r0" (rr 0) 7)
(want "  pc" (arm-pc *cpu*) #x4000)
(want "  System" (mode) +mode-sys+)
(want "  r13_svc written back" (arm-mode-r13 *cpu* +mode-svc+) #x2108)
(want "  System's r13" (rr 13) #x3E00)
;; stmia r0, {sp, lr}^ and ldmia r0, {sp, lr}^ in Supervisor mode: User's bank
(run #xE321F0D3 'msr-i-a1)
(setr 0 #x2200)
(run #xE8C06000 'stm-u-a1)
(want "stmia r0, {sp, lr}^: User's sp" (rmem #x2200) #x3E00)
(want "  User's lr" (rmem #x2204) #x1111)
(wmem #x2200 #x3D00) (wmem #x2204 #x2222)
(run #xE8D06000 'ldm-u-a1)
(want "ldmia r0, {sp, lr}^: User's sp" (arm-user-r *cpu* 13) #x3D00)
(want "  User's lr" (arm-user-r *cpu* 14) #x2222)
(want "  sp_svc kept" (rr 13) #x2108)
;; movs pc, lr in System mode: no SPSR, UNPREDICTABLE
(run #xE321F01F 'msr-i-a1)
(run #xE1B0F00E 'mov-r-a1)
(want "movs pc, lr in System mode: unpredictable" (exc) +exc-unpredictable+)
;; an undefined instruction, taken
(run #xE16F0F11 nil)
(want "clz, taken" (arm-take-exception *cpu*) 1)
(want "  Undefined mode" (mode) +mode-und+)
(want "  lr_und, the next instruction" (rr 14) #x1004)
(want "  the pc, vector 0x04" (arm-pc *cpu*) 4)
;; the high vectors
(setf (arm-vbase *cpu*) #xFFFF0000)
(run #xEF000000 'svc-a1)
(arm-take-exception *cpu*)
(want "svc with the high vectors: pc" (arm-pc *cpu*) #xFFFF0008)
(setf (arm-vbase *cpu*) 0)
;; msr cpsr_fc, r0 in User mode writes the flags alone
(run #xE321F010 'msr-i-a1)
(want "msr cpsr_c, #0x10: User" (mode) +mode-usr+)
(setr 0 #xF00000D3)
(run #xE129F000 'msr-r-a1)
(want "msr cpsr_fc, r0 in User mode: the flags" (ldb (byte 4 28) (arm-cpsr *cpu*)) #xF)
(want "  still User" (mode) +mode-usr+)

;;; ---- LDM and STM ^ with write-back: the User bank, the current mode's base
(run #xEF000000 'svc-a1)
(arm-take-exception *cpu*)
(run #xE321F0D2 'msr-i-a1)
(want "msr cpsr_c, #0xd2: IRQ" (mode) +mode-irq+)
(setr 13 #x4444) (setr 14 #x5555) (arm-set-user-r *cpu* 13 #x1313) (arm-set-user-r *cpu* 14 #x1414)
(setr 2 #x22) (setr 0 #x2500)
(run #xE9E07FFC 'stm-u-a1)
(want "stmib r0!, {r2-r14}^: r2 at r0 + 4" (rmem #x2504) #x22)
(want "  User's sp" (rmem #x2530) #x1313)
(want "  User's lr" (rmem #x2534) #x1414)
(want "  r0 written back" (rr 0) #x2534)
(want "  sp_irq kept" (rr 13) #x4444)
(wmem #x2530 #x1300) (setr 0 #x2504)
(run #xE8F07FFC 'ldm-u-a1)
(want "ldmia r0!, {r2-r14}^: User's sp" (arm-user-r *cpu* 13) #x1300)
(want "  sp_irq kept" (rr 13) #x4444)
(want "  r0 written back" (rr 0) #x2538)
;;; ---- Thumb-1
(run #xEF000000 'svc-a1)
(arm-take-exception *cpu*)
(run #xE321F01F 'msr-i-a1)
;; bl 0x2000 from 0x1000: two halves, two steps
(run-h '(#xF002 #xF800) 1)
(want "bl, the first half: lr" (rr 14) #x3004)
(want "  pc" (arm-pc *cpu*) #x1002)
(arm-step *cpu*)
(want "bl, the second half: pc" (arm-pc *cpu*) #x3004)
(want "  lr, Thumb" (rr 14) #x1005)
;; pop {r0, pc}: no interworking, Thumb kept
(setr 13 #x2300) (wmem #x2300 5) (wmem #x2304 #x5000)
(run-h '(#xBD01) 1)
(want "pop {r0, pc}: pc" (arm-pc *cpu*) #x5000)
(want "  still Thumb" (tbit) 1)
;; ldr r0, [r1] at 0x2001: rotated
(wmem #x2000 #x11223344) (setr 1 #x2001)
(run-h '(#x6808) 1)
(want "ldr r0, [r1] (Thumb, 0x2001): rotated" (rr 0) #x44112233)
;; blx r1: ARMv5T, undefined
(run-h '(#x4788) 1)
(want "blx r1 (Thumb): undefined" (exc) +exc-illegal+)
;; svc #1 in Thumb, taken: A32 in Supervisor mode, lr the next halfword
(run-h '(#xDF01) 1)
(want "svc #1 (Thumb): raised" (exc) +exc-syscall+)
(arm-take-exception *cpu*)
(want "  lr_svc" (rr 14) #x1002)
(want "  A32" (tbit) 0)
(want "  SPSR_svc's T" (ldb (byte 1 5) (arm-spsr-of *cpu*)) 1)
(finish)

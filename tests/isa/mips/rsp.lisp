;;;; rsp.lisp - the N64 RSP (model rsp) on values from independent sources: encodings, the scalar unit's own, DMEM, COP0, the vector unit.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each expected value comes from outside the description: LLVM's
;;;; assembler for the MIPS words [LLVMMC], [AETHER64]'s tests/test_rsp.c
;;;; for the RSP's own words (its VOP and VMEM macros), the hardware's
;;;; reciprocal ROMs as [RSPRUIN]'s rsp_rom.h lists them, fixed-point
;;;; arithmetic done by hand (the products, sums, reciprocals and clips
;;;; below, each with its derivation), and DMEM byte by byte. The
;;;; translation itself is checked against [AETHER64]'s C by mips_rspdiff;
;;;; programs run to BREAK are mips_rspprog's.

(in-package :isa.mips)

(defvar *fails* 0)
(defvar *cpu* (make-mips))

(defun want (what got expected)
  (format t "~52A ~8,'0X~:[  WRONG, want ~8,'0X~;~]~%" what got (eql got expected) expected)
  (unless (eql got expected) (incf *fails*)))

(defun wantl (what got expected)
  "lists of 16-bit lanes or bytes"
  (format t "~52A ~{~4,'0X~^ ~}~:[  WRONG, want ~{~4,'0X~^ ~}~;~]~%" what got (equal got expected) expected)
  (unless (equal got expected) (incf *fails*)))

(defun asm1 (form) (car (mips-assemble :rsp (list form) 0)))

(defun run1 (form)
  "execute FORM (one RSP instruction) at pc 0"
  (rsp-set-pc *cpu* 0)
  (rsp-execute *cpu* (asm1 form)))

(defun gpr (n) (aref (mips-gpr *cpu*) n))
(defun set-gpr (n v) (setf (aref (mips-gpr *cpu*) n) (ldb (byte 32 0) v)))

(defun setv (r lanes)
  (setf (aref (mips-rspvr *cpu*) r)
        (loop with v = 0 for l in lanes do (setq v (logior (ash v 16) (ldb (byte 16 0) l))) finally (return v))))
(defun getv (r)
  (loop for n below 8 collect (ldb (byte 16 (* 16 (- 7 n))) (aref (mips-rspvr *cpu*) r))))
(defun accs (slice)
  "every lane's accumulator slice: 0 high, 1 middle, 2 low"
  (loop for n below 8 collect (ldb (byte 16 (* 16 (- 2 slice))) (aref (mips-rspacc *cpu*) n))))

(defun dmem-set (a bytes)
  (loop for b in bytes for i from 0 do (mem-write 8 (+ +rsp-dmem+ (logand (+ a i) #xFFF)) b)))
(defun dmem-get (a n)
  (loop for i below n collect (mem-read 8 (+ +rsp-dmem+ (logand (+ a i) #xFFF)))))
(defun dmem-fill ()
  "DMEM byte i = i & FFh"
  (dotimes (i 4096) (mem-write 8 (+ +rsp-dmem+ i) (logand i #xFF))))

;;; ---- encodings ------------------------------------------------------------------------

;; [LLVMMC] llvm-mc23 --triple=mips -mcpu=mips3 -show-encoding (LLVM 23.1.2)
(dolist (x '(((addi 1 0 100) #x20010064 "addi $1, $0, 100")
             ((add 2 2 1) #x00411020 "add $2, $2, $1")
             ((sub 3 4 5) #x00851822 "sub $3, $4, $5")
             ((lw 2 -4 3) #x8C62FFFC "lw $2, -4($3)")
             ((lwu 6 8 7) #x9CE60008 "lwu $6, 8($7)")
             ((sh 8 3 9) #xA5280003 "sh $8, 3($9)")
             ((lb 1 0 0) #x80010000 "lb $1, 0($0)")
             ((jal #x30) #x0C00000C "jal 0x30")
             ((jalr 6 5) #x00A03009 "jalr $6, $5")
             ((bltzal 7 12) #x04F00003 "bltzal $7, 12")
             ((bgezal 31 8) #x07F10002 "bgezal $31, 8")
             ((mfc0 1 4) #x40012000 "mfc0 $1, $4")
             ((mtc0 2 7) #x40823800 "mtc0 $2, $7")
             ((break 0 0) #x0000000D "break")
             ((lui 31 #x8000) #x3C1F8000 "lui $31, 0x8000")))
  (want (third x) (asm1 (first x)) (second x)))

;; [AETHER64] tests/test_rsp.c: "VOP(funct, vd, vs, vt, e) (0x4A00'0000u | e
;; << 21 | vt << 16 | vs << 11 | vd << 6 | funct)", "VMEM(opc, op, vt, e,
;; off, base) (opc << 26 | base << 21 | vt << 16 | op << 11 | e << 7 | (off
;; & 0x7F))", and a move "enc_r(0x12, rs, rt, rd, 0, 0) | e << 7"
(flet ((vop (funct vd vs vt e) (logior #x4A000000 (ash e 21) (ash vt 16) (ash vs 11) (ash vd 6) funct))
       (vmem (opc op vt e off base) (logior (ash opc 26) (ash base 21) (ash vt 16) (ash op 11) (ash e 7) (logand off #x7F))))
  (want "vmulf $v3, $v1, $v2[0]" (asm1 '(vmulf 3 1 2 0)) (vop #x00 3 1 2 0))
  (want "vmadh $v31, $v30, $v29[15]" (asm1 '(vmadh 31 30 29 15)) (vop #x0F 31 30 29 15))
  (want "vrcph $v6[0], $v1[1]" (asm1 '(vrcph 6 0 1 1)) (vop #x32 6 0 1 1))
  (want "vnop" (asm1 '(vnop)) (vop #x37 0 0 0 0))
  (want "lqv $v2[0], 0x10($0)" (asm1 '(lqv 2 0 1 0)) (vmem #x32 4 2 0 1 0))
  (want "ltv $v8[6], -0x40($5)" (asm1 '(ltv 8 6 -4 5)) (vmem #x32 #xB 8 6 -4 5))
  (want "sqv $v3[0], 0x20($0)" (asm1 '(sqv 3 0 2 0)) (vmem #x3A 4 3 0 2 0))
  (want "swv $v1[2], 0($7)" (asm1 '(swv 1 2 0 7)) (vmem #x3A #xA 1 2 0 7))
  (want "mfc2 $8, $v4[6]" (asm1 '(mfc2 8 4 6)) (logior #x48000000 (ash 8 16) (ash 4 11) (ash 6 7)))
  (want "ctc2 $9, $vcc" (asm1 '(ctc2 9 1)) (logior #x48C00000 (ash 9 16) (ash 1 11))))

;; the bits the RSP does not decode ("SPECIAL by its function field", rs of
;; LUI, the low 11 bits of MFC0, the low 7 of MFC2): set, they decode as
;; the same instruction
(flet ((same (what word name)
         (want what (rsp-decode word) (insn-index (find-insn 'rsp name)))))
  (same "sll with rs = 31 is sll" (logior (asm1 '(sll 1 2 3)) (ash 31 21)) 'sll)
  (same "jr with rd and sa set is jr" (logior (asm1 '(jr 31)) #xFFC0) 'jr)
  (same "lui with rs = 5 is lui" (logior (asm1 '(lui 1 #x1234)) (ash 5 21)) 'lui)
  (same "mfc0 with its low 11 bits set is mfc0" (logior (asm1 '(mfc0 1 4)) #x7FF) 'mfc0)
  (same "mfc2 with its low 7 bits set is mfc2" (logior (asm1 '(mfc2 1 4 0)) #x7F) 'mfc2)
  (same "blez with rt = 3 is blez" (logior (asm1 '(blez 1 8)) (ash 3 16)) 'blez))

;;; ---- the scalar unit ------------------------------------------------------------

;; no trap: "ADD(U)", "ADDI(U)", "SUB(U)"
(set-gpr 1 #x7FFFFFFF)
(set-gpr 2 1)
(run1 '(add 3 1 2))
(want "add 7FFFFFFF + 1: no trap" (mips-exc *cpu*) 0)
(want "add 7FFFFFFF + 1 = 80000000" (gpr 3) #x80000000)
(run1 '(addi 4 1 1))
(want "addi 7FFFFFFF + 1 = 80000000" (gpr 4) #x80000000)
(set-gpr 5 #x80000000)
(run1 '(sub 6 5 2))
(want "sub 80000000 - 1 = 7FFFFFFF, no trap" (+ (gpr 6) (mips-exc *cpu*)) #x7FFFFFFF)
;; no multiply, LWL, COP1 ...: a word no instruction encodes does nothing
(set-gpr 1 #x1234)
(mem-write 32 (+ +rsp-imem+ #x10) #x00220018) ; mult $1, $2
(mem-write 32 (+ +rsp-imem+ #x14) #x88230000) ; lwl $3, 0($1)
(rsp-set-pc *cpu* #x10)
(set-gpr 3 #x55)
(rsp-step *cpu*)
(rsp-step *cpu*)
(want "mult, lwl: nothing, no exception" (mips-exc *cpu*) 0)
(want "lwl left r3 as it was" (gpr 3) #x55)
(want "the pc past them" (mips-pc *cpu*) #x18)

;; links are 12 bits: "r[31] = (pc + 8) & 0xFFC"
(mem-write 32 (+ +rsp-imem+ #xFF8) (asm1 '(jal #x100)))
(rsp-set-pc *cpu* #xFF8)
(rsp-step *cpu*)
(want "jal at FF8 links 000" (gpr 31) 0)
(want "and its delay slot is at FFC" (mips-pc *cpu*) #xFFC)
(rsp-step *cpu*)
(want "then 100" (mips-pc *cpu*) #x100)

;; DMEM: misaligned, wrapping at 4 KiB, big-endian ("DMEM is byte
;; addressable at any alignment and wraps at 4 KiB")
(dmem-fill)
(set-gpr 1 #x12345FFE)                  ; only the low 12 bits address DMEM
(run1 '(lw 2 0 1))
(want "lw at FFE: bytes FE FF 00 01" (gpr 2) #xFEFF0001)
(run1 '(lwu 2 1 1))
(want "lwu at FFF (LW): FF 00 01 02" (gpr 2) #xFF000102)
(run1 '(lh 3 1 1))
(want "lh at FFF: FF 00, sign-extended" (gpr 3) #xFFFFFF00)
(run1 '(lhu 3 1 1))
(want "lhu at FFF" (gpr 3) #xFF00)
(run1 '(lb 4 -2 1))
(want "lb at FFC: FC sign-extended" (gpr 4) #xFFFFFFFC)
(run1 '(lbu 4 -2 1))
(want "lbu at FFC" (gpr 4) #xFC)
(set-gpr 5 #xA1B2C3D4)
(run1 '(sw 5 -1 1))
(wantl "sw at FFD: A1 B2 C3 D4 at FFD FFE FFF 000" (dmem-get #xFFC 6) '(#xFC #xA1 #xB2 #xC3 #xD4 #x01))
(run1 '(sh 5 1 1))
(wantl "sh at FFF: C3 D4 at FFF 000" (dmem-get #xFFE 3) '(#xB2 #xC3 #xD4))
(run1 '(sb 5 3 1))
(wantl "sb at 001: D4" (dmem-get #x000 3) '(#xD4 #xD4 #x02))

;; COP0: "rd &= 15"; the default registers are a store
(set-gpr 1 #xCAFE)
(run1 '(mtc0 1 4))
(run1 '(mfc0 2 4))
(want "mtc0 then mfc0 of register 4" (gpr 2) #xCAFE)
(run1 '(mfc0 3 20))
(want "mfc0 of 20 reads 4 (rd & 15)" (gpr 3) #xCAFE)

;; BREAK: +exc-break+, the pc past it
(mem-write 32 (+ +rsp-imem+ #x200) (asm1 '(break 0 0)))
(rsp-set-pc *cpu* #x200)
(rsp-step *cpu*)
(want "break leaves +exc-break+" (mips-exc *cpu*) +exc-break+)
(want "and the pc after it" (mips-pc *cpu*) #x204)

;;; ---- the reciprocal ROMs against the hardware's ------------------------------------
;;; [RSPRUIN] rsp_rom.h: rcp_rom[0..3] ffff ff00 fe01 fd04, [256] 5555,
;;; [511] 0040; rsq_rom[0] ffff, [255] 6a64, [256] 6a09, [257] 6955, [511]
;;; 0040, its rsq index "index | ((lshift & 1) << 8)" with lshift = leading
;;; zeros + 1, where [AETHER64]'s is "(index & 0x1FE) | (shift & 1)": its
;;; entry 2k + p is the hardware's k + 256 (1 - p)

(wantl "rcp ROM 0 1 2 3 256 511" (mapcar (lambda (i) (aref *rsp-rcp-rom* i)) '(0 1 2 3 256 511))
       '(#xFFFF #xFF00 #xFE01 #xFD04 #x5555 #x0040))
(wantl "rsq ROM (hardware 0 255 256 257 511)" (mapcar (lambda (i) (aref *rsp-rsq-rom* i)) '(1 511 0 2 510))
       '(#xFFFF #x6A64 #x6A09 #x6955 #x0040))

;;; ---- the vector unit ----------------------------------------------------------------

;; the element selectors ([N64BREW] "Vector Unit": 0-1 all lanes, 2-3 "0q
;; 1q", 4-7 "0h-3h", 8-15 one lane): VOR with v0 = 0 copies vt through e
(setv 0 '(0 0 0 0 0 0 0 0))
(setv 1 '(#x10 #x11 #x12 #x13 #x14 #x15 #x16 #x17))
(dolist (x '((0 (#x10 #x11 #x12 #x13 #x14 #x15 #x16 #x17))
             (2 (#x10 #x10 #x12 #x12 #x14 #x14 #x16 #x16))
             (3 (#x11 #x11 #x13 #x13 #x15 #x15 #x17 #x17))
             (5 (#x11 #x11 #x11 #x11 #x15 #x15 #x15 #x15))
             (7 (#x13 #x13 #x13 #x13 #x17 #x17 #x17 #x17))
             (11 (#x13 #x13 #x13 #x13 #x13 #x13 #x13 #x13))))
  (run1 `(vor 2 0 1 ,(first x)))
  (wantl (format nil "vor v0, v1[e = ~D]" (first x)) (getv 2) (second x)))

;; VMULF: "(i16)s * (i16)t * 2 + 8000h", hi:mid clamped: -1.0 * -1.0 (8000h
;; * 8000h) = 2^31 + 8000h, which clamps to 7FFFh; 0.5 * 0.5 (4000h * 4000h)
;; = 2^29 + 8000h -> 2000h (0.25); 0.5 * -0.5 -> E000h
(setv 1 '(#x8000 #x4000 #x4000 0 0 0 0 0))
(setv 2 '(#x8000 #x4000 #xC000 0 0 0 0 0))
(run1 '(vmulf 3 1 2 0))
(wantl "vmulf: 7FFF 2000 E000 (clamped, rounded)" (subseq (getv 3) 0 3) '(#x7FFF #x2000 #xE000))
(wantl "its accumulators, middle slices" (subseq (accs 1) 0 3) '(#x8000 #x2000 #xE000))
(wantl "and low slices (the rounding 8000h)" (subseq (accs 2) 0 3) '(#x8000 #x8000 #x8000))

;; a 32-bit product of s15.16 numbers, as microcode makes it (VMUDL low *
;; low, VMADM high * low, VMADN low * high, VMADH high * high): lane 0
;; 1.125 * 3.25 = 3.65625 (0001_2000h * 0003_4000h -> 0003_A800h: 800h +
;; 4000h + 6000h + 30000h); lane 1 -1.5 * 2.0 = -3.0 (FFFE_8000h *
;; 0002_0000h -> FFFD_0000h: 8000h * 2 - 4 * 10000h)
(setv 10 '(#x0001 #xFFFE 0 0 0 0 0 0))  ; x, integer parts
(setv 11 '(#x2000 #x8000 0 0 0 0 0 0))  ; x, fractions
(setv 12 '(#x0003 #x0002 0 0 0 0 0 0))  ; y, integer parts
(setv 13 '(#x4000 #x0000 0 0 0 0 0 0))  ; y, fractions
(run1 '(vmudl 14 11 13 0))
(run1 '(vmadm 14 10 13 0))
(run1 '(vmadn 15 11 12 0))
(run1 '(vmadh 16 10 12 0))
(wantl "vmadh: the integer parts 0003 FFFD" (subseq (getv 16) 0 2) '(#x0003 #xFFFD))
(wantl "vmadn: the fractions A800 0000" (subseq (getv 15) 0 2) '(#xA800 #x0000))
;; VSAR reads the accumulator's slices: lane 1 holds -30000h, FFFF_FFFD_0000h
(run1 '(vsar 17 0 0 8))
(run1 '(vsar 18 0 0 9))
(run1 '(vsar 19 0 0 10))
(wantl "vsar e 8 9 10, lane 1: FFFF FFFD 0000"
       (list (second (getv 17)) (second (getv 18)) (second (getv 19))) '(#xFFFF #xFFFD #x0000))

;; a 32-bit sum and difference through VCO: 0001_FFFFh + 0000_0001h =
;; 0002_0000h (VADDC's carry into VADD); 0002_0000h - 0000_0001h =
;; 0001_FFFFh (VSUBC's borrow into VSUB)
(setv 1 '(#xFFFF #x0000 0 0 0 0 0 0))   ; low halves
(setv 2 '(#x0001 #x0001 0 0 0 0 0 0))
(setv 3 '(#x0001 #x0002 0 0 0 0 0 0))   ; high halves
(setv 4 '(#x0000 #x0000 0 0 0 0 0 0))
(run1 '(vaddc 5 1 2 0))
(want "vaddc: VCO carry of lane 0 only" (mips-rspvco *cpu*) #x0001)
(run1 '(vadd 6 3 4 0))
(wantl "the sum: high 0002, low 0000" (list (first (getv 6)) (first (getv 5))) '(#x0002 #x0000))
(want "vadd cleared VCO" (mips-rspvco *cpu*) 0)
(run1 '(vsubc 5 1 2 0))
(want "vsubc: lane 1 borrows (bit 1), lanes 0-1 differ (bits 8-9)" (mips-rspvco *cpu*) #x0302)
(run1 '(vsub 6 3 4 0))
(wantl "the difference, lane 1: high 0001, low FFFF" (list (second (getv 6)) (second (getv 5))) '(#x0001 #xFFFF))
;; VADD saturates: 7FFFh + 1 = 7FFFh, 8000h - 1 = 8000h; the accumulator keeps the wrapped sum
(setv 1 '(#x7FFF #x8000 0 0 0 0 0 0))
(setv 2 '(#x0001 #x0001 0 0 0 0 0 0))
(run1 '(vadd 3 1 2 0))
(run1 '(vsub 4 1 2 0))
(wantl "vadd 7FFF + 1, vsub 8000 - 1: saturated" (list (first (getv 3)) (second (getv 4))) '(#x7FFF #x8000))
(want "vsub's accumulator low: 7FFF (wrapped)" (second (accs 2)) #x7FFF)

;; VABS: vt times the sign of vs; -(-32768) is 7FFFh
(setv 1 '(5 #xFFFB 0 #xFFFF 0 0 0 0))
(setv 2 '(7 7 7 #x8000 0 0 0 0))
(run1 '(vabs 3 1 2 0))
(wantl "vabs: 7 -7 0 7FFF" (subseq (getv 3) 0 4) '(7 #xFFF9 0 #x7FFF))

;; compares, VCO clear: VLT selects the lesser, VGE the greater or equal, the
;; condition into VCC's low byte
(setf (mips-rspvco *cpu*) 0)
(setv 1 '(1 2 3 #xFFFF 0 0 0 0))
(setv 2 '(2 2 2 2 0 0 0 0))
(run1 '(vlt 3 1 2 0))
(wantl "vlt: 1 2 2 FFFF" (subseq (getv 3) 0 4) '(1 2 2 #xFFFF))
(want "its VCC: lanes 0 and 3" (mips-rspvcc *cpu*) #x09)
(run1 '(vge 3 1 2 0))
(wantl "vge: 2 2 3 2" (subseq (getv 3) 0 4) '(2 2 3 2))
(want "its VCC: lanes 1, 2 and 4-7 (0 = 0)" (mips-rspvcc *cpu*) #xF6)
(run1 '(veq 3 1 2 0))
(want "veq's VCC: lanes 1, 4-7" (mips-rspvcc *cpu*) #xF2)
(run1 '(vne 3 1 2 0))
(want "vne's VCC: lanes 0, 2, 3" (mips-rspvcc *cpu*) #x0D)
(run1 '(vmrg 4 1 2 0))
(wantl "vmrg by that VCC: 1 2 3 FFFF" (subseq (getv 4) 0 4) '(1 2 3 #xFFFF))

;; a frustum clip: VCH clamps x to [-w, w] (w = 80): 100 -> 80 (VCC high,
;; "ge"), -100 -> -80 (VCC low, "le"), 50 -> 50 (neither)
(setv 1 '(100 #xFF9C 50 0 0 0 0 0))
(setv 2 '(80 80 80 0 0 0 0 0))
(run1 '(vch 3 1 2 0))
(wantl "vch: 0050 FFB0 0032" (subseq (getv 3) 0 3) '(80 #xFFB0 50))
(want "VCC: le lane 1, ge lanes 0 and 3-7" (mips-rspvcc *cpu*) #xF902)
(want "VCO: sign lane 1, not-equal lanes 0-2" (mips-rspvco *cpu*) #x0702)

;; logic and a function the RSP lacks ("vs + vt to the accumulator and the
;; destination receives zero")
(setv 1 '(#xF0F0 #x1234 0 0 0 0 0 0))
(setv 2 '(#xFF00 #x1111 0 0 0 0 0 0))
(run1 '(vnxor 3 1 2 0))
(wantl "vnxor: F00F FCDA" (subseq (getv 3) 0 2) '(#xF00F #xFCDA))
(run1 '(vaddb 3 1 2 0))
(wantl "vaddb (reserved): 0 to vd" (subseq (getv 3) 0 2) '(0 0))
(wantl "and F0F0 + FF00, 1234 + 1111 to the accumulator" (subseq (accs 2) 0 2) '(#xEFF0 #x2345))

;; the reciprocals: "2^31 / x" within the ROM's precision. VRCP 2: the
;; leading one at bit 1 (shift 30), index 0 (FFFFh), (1FFFFh << 14) >> 1 =
;; 3FFF_E000h; VRCP 1: 7FFF_C000h; VRCP -2: the complement C000_1FFFh;
;; VRCP 0: 7FFF_FFFFh. The low half to vd's lane vs & 7, the high to DivOut
(setv 1 '(2 1 #xFFFE 0 0 0 0 0))
(dolist (x '((0 #xE000 #x3FFF) (1 #xC000 #x7FFF) (2 #x1FFF #xC000) (3 #xFFFF #x7FFF)))
  (run1 `(vrcp 4 ,(first x) 1 ,(+ 8 (first x))))
  (want (format nil "vrcp of lane ~D: vd[~D]" (first x) (first x)) (nth (first x) (getv 4)) (second x))
  (want "  and DivOut" (mips-rspdivout *cpu*) (third x)))
;; VRSQ 4: 2^31 / sqrt(4) = 3FFF_E000h (shift 29, its odd ROM half's entry
;; 0, FFFFh, shifted right by (31 - 29) / 2 = 1)
(setv 1 '(4 0 0 0 0 0 0 0))
(run1 '(vrsq 5 0 1 8))
(want "vrsq 4: low E000" (first (getv 5)) #xE000)
(want "  and DivOut 3FFF" (mips-rspdivout *cpu*) #x3FFF)
;; double precision: VRCPH latches DivIn and gives the last DivOut, VRCPL
;; divides DivIn:low. 0001_0000h: 2^31 / 2^16 = 2^15, which the ROM's
;; entry 0 (FFFFh) gives as (1FFFFh << 14) >> 16 = 0000_7FFFh
(setv 1 '(#x0001 #x0000 0 0 0 0 0 0))
(run1 '(vrcph 6 0 1 8))
(run1 '(vrcpl 6 1 1 9))
(run1 '(vrcph 6 2 0 8))
(wantl "vrcph/vrcpl/vrcph of 0001_0000h: 7FFF in lane 1, 0000 in lane 2"
       (subseq (getv 6) 1 3) '(#x7FFF #x0000))
;; VMOV: one lane of vt through e into vd's lane vs & 7; the accumulator's
;; low slices are vt through e
(setv 1 '(#x10 #x11 #x12 #x13 #x14 #x15 #x16 #x17))
(setv 7 '(0 0 0 0 0 0 0 0))
(run1 '(vmov 7 5 1 13))
(wantl "vmov v7[5] <- v1[5]" (getv 7) '(0 0 0 0 0 #x15 0 0))
(wantl "  the accumulators' low slices: v1[13]" (accs 2) '(#x15 #x15 #x15 #x15 #x15 #x15 #x15 #x15))

;; moves: MTC2 at byte 15 writes one byte; MFC2 at byte 15 reads bytes 15
;; and 0; CFC2 sign-extends VCO; CTC2 to VCE keeps 8 bits
(setv 1 '(#xAABB 0 0 0 0 0 0 #xCCDD))
(set-gpr 2 #x1234)
(run1 '(mtc2 2 1 15))
(wantl "mtc2 at byte 15: only byte 15 (12)" (getv 1) '(#xAABB 0 0 0 0 0 0 #xCC12))
(run1 '(mfc2 3 1 15))
(want "mfc2 at byte 15: bytes 15 and 0" (gpr 3) #x12AA)
(setf (mips-rspvco *cpu*) #x8001)
(run1 '(cfc2 4 0))
(want "cfc2 VCO 8001: sign-extended" (gpr 4) #xFFFF8001)
(set-gpr 5 #x1FF)
(run1 '(ctc2 5 2))
(want "ctc2 1FF to VCE: FF" (mips-rspvce *cpu*) #xFF)

;;; ---- vector loads and stores ---------------------------------------------------------
;;; DMEM byte i = i & FFh; the offset is scaled by the access's size

(dmem-fill)
;; an unaligned quadword across DMEM's end, as microcode loads one: LQV
;; takes FF8-FFF into bytes 0-7, LRV (16 further, 1008h) 000-007 into bytes 8-15
(setv 1 '(#xEEEE #xEEEE #xEEEE #xEEEE #xEEEE #xEEEE #xEEEE #xEEEE))
(set-gpr 1 #xFF8)
(run1 '(lqv 1 0 0 1))
(wantl "lqv at FF8: up to the boundary" (getv 1) '(#xF8F9 #xFAFB #xFCFD #xFEFF #xEEEE #xEEEE #xEEEE #xEEEE))
(run1 '(lrv 1 0 1 1))
(wantl "lrv at 1008: the rest" (getv 1) '(#xF8F9 #xFAFB #xFCFD #xFEFF #x0001 #x0203 #x0405 #x0607))
;; and stored back the same way, 8 bytes further on
(set-gpr 2 #x7F8)
(run1 '(sqv 1 0 0 2))
(run1 '(srv 1 0 1 2))
(wantl "sqv + srv at 7F8: the 16 bytes" (dmem-get #x7F8 16)
       '(#xF8 #xF9 #xFA #xFB #xFC #xFD #xFE #xFF 0 1 2 3 4 5 6 7))
;; LLV at byte 14 loads 2 bytes ("b < 16"), SLV at byte 14 stores bytes 14 15 0 1
(setv 2 '(#x0102 #x0304 0 0 0 0 0 #x0E0F))
(set-gpr 3 #x40)
(run1 '(llv 2 14 0 3))
(wantl "llv at byte 14: 2 bytes" (getv 2) '(#x0102 #x0304 0 0 0 0 0 #x4041))
(run1 '(slv 2 14 1 3))
(wantl "slv at byte 14: bytes 14 15 0 1" (dmem-get #x44 4) '(#x40 #x41 #x01 #x02))
;; LPV, LUV, LHV: bytes into lanes << 8, << 7; every other byte << 7
(set-gpr 4 #x100)
(run1 '(lpv 3 0 0 4))
(wantl "lpv at 100: bytes << 8" (getv 3) '(#x0000 #x0100 #x0200 #x0300 #x0400 #x0500 #x0600 #x0700))
(run1 '(luv 3 0 0 4))
(wantl "luv at 100: bytes << 7" (getv 3) '(#x0000 #x0080 #x0100 #x0180 #x0200 #x0280 #x0300 #x0380))
(run1 '(lhv 3 0 0 4))
(wantl "lhv at 100: every other byte << 7" (getv 3) '(#x0000 #x0100 #x0200 #x0300 #x0400 #x0500 #x0600 #x0700))
;; SPV and SUV: the high bytes, or lanes >> 7, of lanes 0-7
(setv 3 '(#x1180 #x2280 #x3380 #x4480 #x5580 #x6680 #x7780 #x8880))
(set-gpr 5 #x200)
(run1 '(spv 3 0 0 5))
(wantl "spv at 200: the high bytes" (dmem-get #x200 8) '(#x11 #x22 #x33 #x44 #x55 #x66 #x77 #x88))
(run1 '(suv 3 0 1 5))
(wantl "suv at 208: lanes >> 7" (dmem-get #x208 8) '(#x23 #x45 #x67 #x89 #xAB #xCD #xEF #x11))

(format t "~D wrong~%" *fails*)

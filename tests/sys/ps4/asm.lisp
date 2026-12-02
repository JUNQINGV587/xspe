;; The PS4 GPU tests' hand assembler: GCN encodings from AMD's Sea Islands guide [AMDCI] chapter 13
;; ("Microcode Formats"; src/isa/gcn/gen/enc.lisp), PM4 packets as src/isa/pm4. Programs and command
;; buffers are written into guest memory at *AT*. After stub.lisp, display.lisp and gpu.lisp, before
;; a test (tests/sys/ps4/tests.cmake).

(in-package :sys.ps4)

(declaim (type u32 *at*))
(defparameter *at* 0)
(defun put (w) (declare (type u32 w)) (mem-write 32 *at* w :le) (setq *at* (+ *at* 4)) nil)

(defconstant +v+ 256)                   ; a VGPR as a 9-bit source
(defconstant +one+ 242) (defconstant +mone+ 243) (defconstant +zero+ 128) (defconstant +lit+ 255)
(defconstant +half+ 240)
(defconstant +vcc+ 106) (defconstant +exec+ 126)

;; VOP1, VOP2, VOPC, VOP3a, EXP, VINTRP
(defun vop1 (op vdst src0) (declare (type u32 op vdst src0)) (put (logior (ash #x3F 25) (ash vdst 17) (ash op 9) src0)))
(defun vop2 (op vdst src0 vsrc1) (declare (type u32 op vdst src0 vsrc1))
  (put (logior (ash op 25) (ash vdst 17) (ash vsrc1 9) src0)))
(defun vopc (op src0 vsrc1) (declare (type u32 op src0 vsrc1)) (put (logior (ash #x3E 25) (ash op 17) (ash vsrc1 9) src0)))
(defun vop3 (op vdst src0 src1 src2) (declare (type u32 op vdst src0 src1 src2))
  (put (logior (ash #x34 26) (ash op 17) vdst))
  (put (logior src0 (ash src1 9) (ash src2 18))))
(defun exp4 (tgt v0 v1 v2 v3 done) (declare (type u32 tgt v0 v1 v2 v3 done))
  (put (logior (ash #x3E 26) (ash 1 12) (ash done 11) (ash tgt 4) #xF))
  (put (logior v0 (ash v1 8) (ash v2 16) (ash v3 24))))
(defun interp (op vdst attr chan vsrc) (declare (type u32 op vdst attr chan vsrc))
  (put (logior (ash #x32 26) (ash vdst 18) (ash op 16) (ash attr 10) (ash chan 8) vsrc)))

;; SOP1, SOP2, SOPC, SOPP, SMRD, MIMG
(defun sop1 (op sdst ssrc0) (declare (type u32 op sdst ssrc0)) (put (logior (ash #x17D 23) (ash sdst 16) (ash op 8) ssrc0)))
(defun sop2 (op sdst ssrc0 ssrc1) (declare (type u32 op sdst ssrc0 ssrc1))
  (put (logior (ash 2 30) (ash op 23) (ash sdst 16) (ash ssrc1 8) ssrc0)))
(defun sopc (op ssrc0 ssrc1) (declare (type u32 op ssrc0 ssrc1)) (put (logior (ash #x17E 23) (ash op 16) (ash ssrc1 8) ssrc0)))
(defun sopp (op simm) (declare (type u32 op simm)) (put (logior (ash #x17F 23) (ash op 16) (logand simm #xFFFF))))
(defun endpgm () (put #xBF810000))
(defun label () "the address of the next instruction" *at*)
(defun branch-to (op target)
  "SOPP branch OP (2 s_branch, 4/5 scc0/1, 6/7 vccz/nz, 8/9 execz/nz) to TARGET"
  (declare (type u32 op target))
  (sopp op (wrap 16 (floor (- (wrap 64 target) (+ *at* 4)) 4))))
(defun branch-fix (at target)
  "set the offset of the branch at AT to TARGET"
  (declare (type u32 at target))
  (mem-write 32 at (logior (logand (mem-read 32 at :le) #xFFFF0000) (wrap 16 (floor (- (wrap 64 target) (+ at 4)) 4))) :le))
(defun smrd (op sdst sbase offset) (declare (type u32 op sdst sbase offset))
  "s_load / s_buffer_load OP with an immediate dword OFFSET; SBASE an even SGPR"
  (put (logior (ash #x18 27) (ash op 22) (ash sdst 15) (ash (floor sbase 2) 9) (ash 1 8) offset)))
(defun mimg (op dmask vdata vaddr srsrc ssamp) (declare (type u32 op dmask vdata vaddr srsrc ssamp))
  "image_* OP: VDATA from VADDR with the T# at s[SRSRC..] and the S# at s[SSAMP..] (multiples of 4)"
  (put (logior (ash #x3C 26) (ash op 18) (ash dmask 8)))
  (put (logior vaddr (ash vdata 8) (ash (floor srsrc 4) 16) (ash (floor ssamp 4) 21))))

(defun vtx (x y)
  (declare (type single-float x y))
  (put (f32-bits x)) (put (f32-bits y)) (put 0) (put (f32-bits 1.0)))

;; PM4
(defun reg (op offset value)
  "a SET_*_REG packet of one register"
  (declare (type u32 op offset value))
  (put (pm4-header op 2)) (put offset) (put value))

(defun sh (r v) (declare (type u32 r v)) (reg #x76 (- r #x2C00) v))
(defun ctx (r v) (declare (type u32 r v)) (reg #x69 (- r #xA000) v))
(defun ucfg (r v) (declare (type u32 r v)) (reg #x79 (- r #xC000) v))

(defun show (label x)
  (declare (type u32 x))
  (host-write-string label) (host-write-string " ") (host-write-hex x 8) (host-newline))

(defun count-line (label x)
  (declare (type u64 x))
  (host-write-string label) (host-write-string " ") (host-write-udec x) (host-newline))

;;;; vrlle.lisp - what only an LLE build of the VR4300 describes: the caches and CACHE, reverse endian, user mode, 64-bit addressing.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The cases of [AETHER64] tests/test_cpu.c (test_data_cache,
;;;; test_instruction_cache, test_data_cache_dirty_flag,
;;;; test_reverse_endian_user_mode) and [VR4300UM] ch. 5 for the modes'
;;;; segments, run as programs through VR4300-STEP. Loaded without a build
;;;; model (every switch off: the LLE side of each build-case).

(in-package :isa.mips)

(defvar *vr-fails* 0)

(defun vr-want (what got expected)
  (format t "~48A ~X~:[  WRONG, want ~X~;~]~%" what got (eql got expected) expected)
  (unless (eql got expected) (incf *vr-fails*)))

(defun vr-enc (name &rest fields) (apply #'isa-encode 'vr4300 name fields))

(defun vr-program (pa words)
  (let ((a pa))
    (dolist (w words) (mem-write 32 a w) (incf a 4))))

(defun vr-steps (cpu n)
  (dotimes (i n)
    (vr4300-step cpu)
    (vr4300-take-exception cpu)))

(defun exccode (cpu) (ldb (byte 5 2) (aref (mips-cop0 cpu) 13)))

(defun fresh ()
  (let ((cpu (make-mips)))
    (vr4300-reset cpu)
    (setf (aref (mips-cop0 cpu) 12) #x34000000)
    cpu))

(defmacro r (n) `(aref (mips-gpr cpu) ,n))
(defmacro c0 (n) `(aref (mips-cop0 cpu) ,n))
(defmacro c0w (n) `(aref (mips-cop0w cpu) ,n))

;;; ---- the data cache ([AETHER64] test_data_cache) ------------------------------------
(let ((cpu (fresh)))
  (mem-write 32 #x2000 #x01020304) (mem-write 32 #x2004 #x55555555)
  (setf (r 16) #xFFFFFFFF80002000 (r 17) #xFFFFFFFFA0002000 (r 4) #xAABBCCDD)
  (vr-program #x1000 (list (vr-enc 'lw :rt 8 :rs 16 :imm 0)       ; fills the line
                           (vr-enc 'sw :rt 4 :rs 17 :imm 0)       ; memory, behind it
                           (vr-enc 'lw :rt 9 :rs 16 :imm 0)       ; stale
                           (vr-enc 'lw :rt 10 :rs 17 :imm 0)
                           (vr-enc 'sw :rt 4 :rs 16 :imm 4)       ; stays in the line
                           (vr-enc 'cache :op #x19 :rs 16 :imm 0) ; hit write back
                           (vr-enc 'cache :op #x11 :rs 16 :imm 0) ; hit invalidate
                           (vr-enc 'sw :rt 0 :rs 17 :imm 4)
                           (vr-enc 'lw :rt 11 :rs 16 :imm 4)))    ; refilled
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 5)
  (vr-want "lw kseg0: the line filled" (r 8) #x01020304)
  (vr-want "lw kseg0 after a kseg1 store: stale" (r 9) #x01020304)
  (vr-want "lw kseg1: memory" (r 10) #xFFFFFFFFAABBCCDD)
  (vr-want "sw kseg0: memory unchanged" (mem-read 32 #x2004) #x55555555)
  (vr-want "  the line dirty" (ldb (byte 2 0) (aref (mips-dctag cpu) 0)) 3)
  (vr-steps cpu 1)
  (vr-want "cache hit write back: the word" (mem-read 32 #x2004) #xAABBCCDD)
  (vr-want "  the whole line (the stale word too)" (mem-read 32 #x2000) #x01020304)
  (vr-want "  the line clean" (ldb (byte 2 0) (aref (mips-dctag cpu) 0)) 1)
  (vr-steps cpu 3)
  (vr-want "after hit invalidate: refilled" (r 11) 0)
  ;; a byte and a halfword through another line, big-endian
  (mem-write 32 #x2028 #x11223344) (mem-write 32 #x202C #x66778899)
  (vr-program #x1000 (list (vr-enc 'lbu :rt 8 :rs 16 :imm #x29) (vr-enc 'lhu :rt 9 :rs 16 :imm #x2A)
                           (vr-enc 'sb :rt 4 :rs 16 :imm #x28) (vr-enc 'lw :rt 10 :rs 16 :imm #x28)
                           (vr-enc 'ld :rt 11 :rs 16 :imm #x28)))
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 5)
  (vr-want "lbu through the line" (r 8) #x22)
  (vr-want "lhu through the line" (r 9) #x3344)
  (vr-want "sb then lw through the line" (r 10) #xFFFFFFFFDD223344)
  (vr-want "ld through the line" (r 11) #xDD22334466778899)
  (vr-want "  memory unchanged" (mem-read 32 #x2028) #x11223344)
  ;; an eviction writes the dirty line back: 8 KiB further, the same index
  (setf (r 18) #xFFFFFFFF80004000)
  (vr-program #x1000 (list (vr-enc 'lw :rt 8 :rs 18 :imm #x28)))
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 1)
  (vr-want "eviction: the dirty line written back" (mem-read 32 #x2028) #xDD223344))

;;; ---- a load into r0 makes its access ([N64SYSTEMTEST] cop0 "data cache: Write back
;;; (Using LB 8kb+15 later)", rdram "SWL": the load's line evicts the dirty one)
(let ((cpu (fresh)))
  (mem-write 32 #x6000 #x11111111)
  (setf (r 16) #xFFFFFFFF80006000 (r 4) #x1234)
  (vr-program #x1000 (list (vr-enc 'sw :rt 4 :rs 16 :imm 0)
                           (vr-enc 'lb :rt 0 :rs 16 :imm #x200F)))  ; 8 KiB + 15: the same index
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 2)
  (vr-want "lb into r0, 8 KiB later: the line written back" (mem-read 32 #x6000) #x1234)
  ;; SWL into a line filled again after a load into r0 took its index
  (mem-write 32 #x6000 #x01234567) (mem-write 32 #x6004 #x89ABCDEF)
  (setf (r 5) #xFEDCBA9876543210 (r 17) #xFFFFFFFF80006001)
  (vr-program #x1000 (list (vr-enc 'ld :rt 0 :rs 16 :imm #x2000)
                           (vr-enc 'swl :rt 5 :rs 17 :imm 0)
                           (vr-enc 'ld :rt 0 :rs 16 :imm #x2000)
                           (vr-enc 'ld :rt 8 :rs 16 :imm 0)))
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 4)
  (vr-want "swl at offset 1, cached: the doubleword" (r 8) #x0176543289ABCDEF)
  (vr-want "  memory after the eviction" (mem-read 32 #x6000) #x01765432))

;;; ---- the dirty bit and the tag operations ([AETHER64] test_data_cache_dirty_flag) ---
(let ((cpu (fresh)))
  (mem-write 32 #x2000 #x11111111) (mem-write 32 #x2010 0)
  (setf (r 16) #xFFFFFFFF80002000 (r 17) #xFFFFFFFFA0002000 (r 4) #x22222222
        (c0 28) (logior (ash 2 8) (ash 3 6)))
  (vr-program #x1000 (list (vr-enc 'lw :rt 8 :rs 16 :imm 0)         ; a clean line
                           (vr-enc 'sw :rt 4 :rs 17 :imm 0)         ; memory changes behind it
                           (vr-enc 'cache :op #x09 :rs 16 :imm 0)   ; store tag: valid, not dirtier
                           (vr-enc 'cache :op #x01 :rs 16 :imm 0)   ; index wb inv: nothing to write
                           (vr-enc 'sw :rt 4 :rs 16 :imm 16)        ; a dirty line
                           (vr-enc 'cache :op #x11 :rs 16 :imm 16)  ; hit invalidate: still dirty
                           (vr-enc 'cache :op #x09 :rs 16 :imm 16)  ; valid again
                           (vr-enc 'cache :op #x19 :rs 16 :imm 16)  ; hit write back
                           (vr-enc 'cache :op #x05 :rs 16 :imm 16)  ; index load tag
                           (vr-enc 'cache :op #x01 :rs 16 :imm 18))); not word aligned
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 4)
  (vr-want "index wb inv of a clean line: memory kept" (mem-read 32 #x2000) #x22222222)
  (vr-steps cpu 3)
  (vr-want "invalidated dirty line: not written" (mem-read 32 #x2010) 0)
  (vr-steps cpu 1)
  (vr-want "store tag, hit write back: written" (mem-read 32 #x2010) #x22222222)
  (vr-steps cpu 1)
  (vr-want "index load tag: page 2, state 3" (c0 28) (logior (ash 2 8) (ash 3 6)))
  (vr-steps cpu 1)
  (vr-want "cache misaligned: AdEL" (exccode cpu) 4)
  (vr-want "  BadVAddr" (c0w 8) #xFFFFFFFF80002012)
  (vr-want "  the general vector" (mips-pc cpu) #x80000180))

;;; ---- create dirty exclusive, the instruction cache's tags ----------------------------
(let ((cpu (fresh)))
  (mem-write 32 #x3000 #x77777777)
  (setf (r 16) #xFFFFFFFF80003000)
  (vr-program #x1000 (list (vr-enc 'cache :op #x0D :rs 16 :imm 0)   ; create dirty exclusive
                           (vr-enc 'lw :rt 8 :rs 16 :imm 0)
                           (vr-enc 'cache :op #x04 :rs 16 :imm 0)   ; I: index load tag
                           (vr-enc 'cache :op #x14 :rs 16 :imm 0)   ; I: fill
                           (vr-enc 'cache :op #x04 :rs 16 :imm 0)))
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 2)
  (vr-want "create dirty exclusive: the line, not memory" (r 8) (aref (mips-dcdata cpu) (* 4 #x100)))
  (vr-want "  valid and clean" (ldb (byte 2 0) (aref (mips-dctag cpu) #x100)) 1)
  (vr-steps cpu 1)
  (vr-want "I index load tag of an empty line" (c0 28) 0)
  (vr-steps cpu 2)
  (vr-want "I fill, load tag: page 3, valid (2)" (c0 28) (logior (ash 3 8) (ash 2 6))))

;;; ---- the instruction cache ([AETHER64] test_instruction_cache) ------------------------
(let ((cpu (fresh)))
  (setf (r 17) #xFFFFFFFFA0001000 (r 16) #xFFFFFFFF80001000 (r 8) 0
        (r 4) (vr-enc 'addiu :rt 8 :rs 8 :imm 100))
  (vr-program #x1000 (list (vr-enc 'addiu :rt 8 :rs 8 :imm 1)
                           (vr-enc 'sw :rt 4 :rs 17 :imm 0)        ; patch instruction 0 in memory
                           (vr-enc 'j :target (ash #x80001000 -2))
                           0))
  (vr-program #x1040 (list (vr-enc 'cache :op #x10 :rs 16 :imm 0)))   ; hit invalidate
  (mips-reset cpu #x80001000)
  (vr-steps cpu 5)
  (vr-want "the patched instruction: the cached one ran" (r 8) 2)
  (mips-reset cpu #x80001040)
  (vr-steps cpu 1)
  (mips-reset cpu #x80001000)
  (vr-steps cpu 1)
  (vr-want "after hit invalidate: the new one" (r 8) 102))

;;; ---- reverse endian in user mode ([AETHER64] test_reverse_endian_user_mode) ----------
(defun tlb-lo (pa) (logior (ash (ash pa -12) 6) (ash 2 3) 4 2 1))   ; uncached, D V G

(let ((cpu (fresh)))
  (setf (c0 0) 5 (c0w 10) #x10000 (c0 2) (tlb-lo #x200000) (c0 3) (tlb-lo #x300000) (c0 5) 0)
  (vr4300-tlb-write cpu 5)
  ;; the instructions stored pairwise swapped: the fetch's address is mirrored too
  (vr-program #x200000 (list (vr-enc 'lb :rt 9 :rs 16 :imm 0) (vr-enc 'lw :rt 8 :rs 16 :imm 0)
                             (vr-enc 'lwl :rt 11 :rs 16 :imm 0) (vr-enc 'lh :rt 10 :rs 16 :imm 0)
                             (vr-enc 'sw :rt 4 :rs 16 :imm 0) (vr-enc 'sb :rt 4 :rs 16 :imm 8)))
  (mem-write 32 #x300000 #x08070605) (mem-write 32 #x300004 #x04030201)
  (mem-write 32 #x300008 0) (mem-write 32 #x30000C 0)
  (setf (r 16) #x11000 (r 11) #x00EF0102 (r 4) #xA1B2C3D4)
  (vr4300-cop0-write cpu 12 (logior #x2000000 #x10 #x30000000))   ; RE, user mode
  (vr-want "user mode with RE: mips-re" (mips-re cpu) 7)
  (mips-reset cpu #x10000)
  (vr-steps cpu 6)
  (vr-want "lw: the word at +4" (r 8) #x04030201)
  (vr-want "lb: the byte at +7" (r 9) 1)
  (vr-want "lh: the halfword at +6" (r 10) #x0201)
  (vr-want "lwl: little-endian" (r 11) #x01EF0102)
  (vr-want "sb at +8 lands on +15" (mem-read 32 #x30000C) #xD4)
  (vr-want "sw at +0 lands on +4" (mem-read 32 #x300004) #xA1B2C3D4)
  ;; an exception leaves user mode: RE no longer applies
  (vr-program #x200018 (list (vr-enc 'syscall) (vr-enc 'syscall)))
  (vr-steps cpu 1)
  (vr-want "syscall: kernel mode, no RE" (mips-re cpu) 0)
  (vr-want "  ExcCode 8" (exccode cpu) 8))

;;; ---- user mode -------------------------------------------------------------------
(let ((cpu (fresh)))
  (setf (c0 0) 1 (c0w 10) #x10000 (c0 2) (tlb-lo #x200000) (c0 3) (tlb-lo #x300000) (c0 5) 0)
  (vr4300-tlb-write cpu 1)
  (setf (r 16) #xFFFFFFFF80002000 (r 5) 1)
  (vr-program #x200000 (list (vr-enc 'mfc0 :rt 8 :rd 12)       ; COP0 unusable
                             (vr-enc 'lw :rt 8 :rs 16 :imm 0)   ; kseg0: an address error
                             (vr-enc 'daddu :rd 8 :rs 5 :rt 5)  ; 64-bit: reserved
                             (vr-enc 'addu :rd 9 :rs 5 :rt 5)))
  ;; user mode (KSU 2), CU1 set, CU0 clear; each instruction from its own address
  (dolist (c '((#x10000 "mfc0 in user mode: CpU" 11) (#x10004 "lw kseg0 in user mode: AdEL" 4)
               (#x10008 "daddu in 32-bit user mode: RI" 10)))
    (destructuring-bind (pc what code) c
      (vr4300-cop0-write cpu 12 #x20000010)
      (mips-reset cpu pc)
      (vr-steps cpu 1)
      (vr-want what (exccode cpu) code)))
  ;; with UX (64-bit user addressing) DADDU runs
  (vr4300-cop0-write cpu 12 #x20000030)
  (mips-reset cpu #x10008)
  (vr-steps cpu 2)
  (vr-want "daddu with UX" (r 8) 2)
  (vr-want "addu" (r 9) 2)
  (vr-want "user mode with UX: kseg0 still an error"
           (ldb (byte 3 32) (vr4300-lookup cpu #xFFFFFFFF80002000 0)) 1))

;;; ---- 64-bit addressing --------------------------------------------------------------
(let ((cpu (fresh)))
  (mem-write 32 #x2000 #x0BADCAFE)
  (setf (r 16) #x9000000000002000)                ; xkphys, C 2 (uncached), pa 2000h
  (vr-program #x1000 (list (vr-enc 'lw :rt 8 :rs 16 :imm 0)))
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 1)
  (vr-want "xkphys without KX: AdEL" (exccode cpu) 4)
  (vr-want "  BadVAddr" (c0w 8) #x9000000000002000)
  (vr-want "  XContext R" (ldb (byte 2 31) (c0w 20)) 2)
  (setf (c0 12) (logior #x34000000 #x80))         ; KX
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 1)
  (vr-want "xkphys with KX" (r 8) #x0BADCAFE)
  (vr-want "xkphys beyond 32 bits of address: none"
           (ldb (byte 3 32) (vr4300-lookup cpu #x9000000100002000 0)) 1)
  (vr-want "xkseg: through the TLB (a miss)"
           (ldb (byte 3 32) (vr4300-lookup cpu #xC000000000001000 0)) 2)
  (vr-want "xkuseg beyond 2^40: none"
           (ldb (byte 3 32) (vr4300-lookup cpu #x0000010000000000 0)) 1)
  ;; a refill with KX: the XTLB vector
  (setf (r 16) #x4000000000001000)                ; xksseg
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 1)
  (vr-want "xksseg refill with KX: the XTLB vector" (mips-pc cpu) #x80000080)
  (vr-want "  XContext R 1" (ldb (byte 2 31) (c0w 20)) 1))

;;; ---- the 64-bit pc ([VR4300UM] ch. 5: code runs from the 64-bit segments) -----------
(let ((cpu (fresh)))
  (setf (c0 12) (logior #x34000000 #x80))         ; KX
  ;; code at pa 5000h, run from xkphys 9000_0000_0000_5000h (uncached)
  (vr-program #x1000 (list (vr-enc 'jr :rs 16) 0))
  (vr-program #x5000 (list (vr-enc 'addiu :rt 8 :rs 0 :imm 1)
                           (vr-enc 'jal :target (ash #x5010 -2))
                           0 0
                           (vr-enc 'beq :rs 0 :rt 0 :offset 2)   ; to 501Ch
                           0
                           (vr-enc 'addiu :rt 9 :rs 0 :imm 5)    ; jumped over
                           (vr-enc 'beql :rs 0 :rt 8 :offset 4)  ; not taken: its slot skipped
                           (vr-enc 'addiu :rt 9 :rs 0 :imm 7)
                           (vr-enc 'syscall)
                           (vr-enc 'addiu :rt 10 :rs 0 :imm 3)))
  (vr-program #x180 (list (vr-enc 'eret)))
  (setf (r 16) #x9000000000005000 (r 9) 0 (r 10) 0)
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 3)
  (vr-want "jr to xkphys: the code ran" (r 8) 1)
  (vr-want "  pc's slot" (mips-pc cpu) #x5004)
  (vr-want "  pc's x word" (mips-pcx cpu) #x90000000)
  (vr-steps cpu 2)
  (vr-want "jal in xkphys: the link, 64 bits" (r 31) #x900000000000500C)
  (vr-want "  the target keeps the upper bits" (mips-pcx cpu) #x90000000)
  (vr-want "  the target's slot" (mips-pc cpu) #x5010)
  (vr-steps cpu 3)
  (vr-want "beq in xkphys, beql not taken: the pc" (mips-pc cpu) #x5024)
  (vr-want "  the beq's target" (r 9) 0)
  (vr-want "  the pc's x word" (mips-pcx cpu) #x90000000)
  (vr-steps cpu 1)
  (vr-want "syscall in xkphys: ExcCode 8" (exccode cpu) 8)
  (vr-want "  EPC, 64 bits" (c0w 14) #x9000000000005024)
  (vr-want "  the vector: x word 0" (mips-pcx cpu) 0)
  (setf (c0w 14) #x9000000000005028)
  (vr-steps cpu 2)
  (vr-want "eret to a 64-bit EPC: the code ran" (r 10) 3)
  (vr-want "  the pc" (mips-pc cpu) #x502C)
  (vr-want "  the pc's x word" (mips-pcx cpu) #x90000000))

(let ((cpu (fresh)))
  ;; without KX, a jump to 1_0000_0000h: an address error at the fetch
  (vr-program #x1000 (list (vr-enc 'jr :rs 16) 0))
  (setf (r 16) #x100000000)
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 3)
  (vr-want "jr to 1_00000000h without KX: AdEL" (exccode cpu) 4)
  (vr-want "  BadVAddr" (c0w 8) #x100000000)
  (vr-want "  EPC" (c0w 14) #x100000000)
  ;; the fall-through from 0000_0000_7FFF_FFFCh to 0000_0000_8000_0000h,
  ;; which is not a sign-extended address: 7FFF_F000h mapped to pa 6000h
  (setf (aref (mips-tlbw cpu) 0) #x7FFFE000
        (aref (mips-tlbw cpu) 2) (logior (ash (ash #x6000 -12) 6) #x10 4 2)
        (aref (mips-tlbw cpu) 3) 1
        (c0 12) #x34000000)
  (mem-write 32 #x6FFC 0)
  (mips-reset cpu #x7FFFFFFC)
  (vr-steps cpu 1)
  (vr-want "7FFF_FFFCh: ran" (mips-pc cpu) #x80000000)
  (vr-want "  the next pc's x word" (mips-pcx cpu) #xFFFFFFFF)
  (vr-steps cpu 1)
  (vr-want "0000_0000_8000_0000h: AdEL" (exccode cpu) 4)
  (vr-want "  BadVAddr" (c0w 8) #x80000000)
  (vr-want "  EPC" (c0w 14) #x80000000))

(format t "vr4300 lle: ~D wrong~%" *vr-fails*)

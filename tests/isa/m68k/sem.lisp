;;;; sem.lisp - 680x0 semantics on sample values, per model: results, condition codes, exceptions and frames.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The opcode words are m68k-elf-as's (binutils 2.44, -m68020 / -m68040 /
;;;; -mcpu32), each with its assembler text; the expected values are
;;;; worked out from [M68000PM] chapter 4 (the instruction's operation
;;;; and its "Condition Codes" table) and chapter 6 (the frames). Every
;;;; handler of vector V is at #x2000 + 4V, so the PC after an exception
;;;; names the vector.

(in-package :isa.m68k)

(defconstant +h+ #x2000)
(defun handler (v) (+ +h+ (* 4 v)))
(loop for v from 2 below 64 do (mem-write 32 (* 4 v) (handler v)))

(defparameter *all* (m68k-models))
(defparameter *020+* '(:m68ec020 :m68020 :m68ec030 :m68030 :m68ec040 :m68lc040 :m68040
                       :m68ec060 :m68lc060 :m68060))

(defun t1 (m words what &key (d nil) (a nil) (ccr 0) (sr nil) mem check)
  "run WORDS once in model M with D (an alist n -> value), A, the CCR (or SR);
   MEM ((addr bits value) ...) written first; CHECK a function of the CPU"
  (dolist (x mem) (wmem (second x) (first x) (third x)))
  (let ((cpu (setup m words)))
    (dolist (x d) (set-d cpu (car x) (cdr x)))
    (dolist (x a) (set-a cpu (car x) (cdr x)))
    (if sr (setf (m68k-sr cpu) sr) (set-ccr cpu ccr))
    (steps m cpu)
    (funcall check cpu)
    (when (and what (/= (m68k-stop cpu) 0))
      (want m (format nil "~A: stop" what) (m68k-stop cpu) 0))
    cpu))

(dolist (m *all*)
  ;; ADD.B D1,D0: #x78 + #xF0 = #x168: the byte #x68, carry; no overflow (+ and -)
  (t1 m '(#xD001) "add.b" :d '((0 . #x12345678) (1 . #xF0))
      :check (lambda (c) (want m "add.b d1,d0" (dreg c 0) #x12345668)
               (want m "add.b ccr X C" (ccr c) #x11)))
  ;; SUB.W D1,D0: #x8000 - 1 = #x7FFF, overflow (- minus + gives +)
  (t1 m '(#x9041) "sub.w" :d '((0 . #x00008000) (1 . 1))
      :check (lambda (c) (want m "sub.w d1,d0" (dreg c 0) #x7FFF) (want m "sub.w ccr V" (ccr c) #x02)))
  ;; ADDX.L D1,D0: -1 + 0 + X = 0 with carry; Z unchanged (set before)
  (t1 m '(#xD181) "addx.l" :d '((0 . #xFFFFFFFF) (1 . 0)) :ccr #x14
      :check (lambda (c) (want m "addx.l d1,d0" (dreg c 0) 0) (want m "addx.l ccr X Z C" (ccr c) #x15)))
  ;; ADDX.L: a non-zero result clears Z
  (t1 m '(#xD181) "addx.l" :d '((0 . 1) (1 . 1)) :ccr #x04
      :check (lambda (c) (want m "addx.l 1+1 clears Z" (ccr c) 0)))
  ;; NEGX.B D0: 0 - 1 - 0 = #xFF, borrow, negative
  (t1 m '(#x4000) "negx.b" :d '((0 . 1))
      :check (lambda (c) (want m "negx.b d0" (dreg c 0) #xFF) (want m "negx.b ccr X N C" (ccr c) #x19)))
  ;; CMP.L D1,D0: 5 - 7: N C, X kept
  (t1 m '(#xB081) "cmp.l" :d '((0 . 5) (1 . 7)) :ccr #x10
      :check (lambda (c) (want m "cmp.l ccr X N C" (ccr c) #x19) (want m "cmp.l d0 unchanged" (dreg c 0) 5)))
  ;; DIVU.W D1,D0: 100003 / 10 = 10000 rem 3
  (t1 m '(#x80C1) "divu.w" :d '((0 . 100003) (1 . 10))
      :check (lambda (c) (want m "divu.w d1,d0" (dreg c 0) #x00032710) (want m "divu.w ccr" (ccr c) 0)))
  ;; DIVU.W overflow: V, the operand unchanged
  (t1 m '(#x80C1) "divu.w" :d '((0 . #x100000) (1 . 1))
      :check (lambda (c) (want m "divu.w overflow: d0 kept" (dreg c 0) #x100000)
               (want m "divu.w overflow: V" (logand (ccr c) 2) 2)))
  ;; DIVS.W D1,D0: -7 / 2 = -3 rem -1
  (t1 m '(#x81C1) "divs.w" :d '((0 . #xFFFFFFF9) (1 . 2))
      :check (lambda (c) (want m "divs.w -7/2" (dreg c 0) #xFFFFFFFD) (want m "divs.w ccr N" (ccr c) #x08)))
  ;; DIVU.W by zero: vector 5, the next instruction's PC stacked
  (t1 m '(#x80C1) nil :d '((0 . 1) (1 . 0))
      :check (lambda (c)
               (want m "divu.w /0: vector 5" (m68k-pc c) (handler 5))
               (want m "divu.w /0: stacked PC" (mem-read 32 (+ (areg c 7) 2)) #x1002)
               (want m "divu.w /0: C clear" (logand (ccr c) 1) 0)))
  ;; ASL.W #3,D0: #x1234 -> #x91A0; the sign changed: V; last bit out (13) 0
  (t1 m '(#xE740) "asl.w" :d '((0 . #x1234))
      :check (lambda (c) (want m "asl.w #3,d0" (dreg c 0) #x91A0) (want m "asl.w ccr N V" (ccr c) #x0A)))
  ;; ROXR.L D1,D0: 1 rotated right through X=1: #x80000000, X C from bit 0
  (t1 m '(#xE2B0) "roxr.l" :d '((0 . 1) (1 . 1)) :ccr #x10
      :check (lambda (c) (want m "roxr.l d1,d0" (dreg c 0) #x80000000) (want m "roxr.l ccr X N C" (ccr c) #x19)))
  ;; ASR.B #1,D0: #x81 -> #xC0, C X 1
  (t1 m '(#xE200) "asr.b" :d '((0 . #x81))
      :check (lambda (c) (want m "asr.b #1,d0" (dreg c 0) #xC0) (want m "asr.b ccr X N C" (ccr c) #x19)))
  ;; LSR.L D1,D0 with a count of 0: C cleared, X kept
  (t1 m '(#xE2A8) "lsr.l" :d '((0 . #x80000000) (1 . 0)) :ccr #x11
      :check (lambda (c) (want m "lsr.l #0: d0" (dreg c 0) #x80000000) (want m "lsr.l #0: ccr X N" (ccr c) #x18)))
  ;; LSR.L D1,D0 by 32: all out, the last bit out is bit 31
  (t1 m '(#xE2A8) "lsr.l" :d '((0 . #x80000000) (1 . 32))
      :check (lambda (c) (want m "lsr.l #32: d0" (dreg c 0) 0) (want m "lsr.l #32: ccr X Z C" (ccr c) #x15)))
  ;; SBCD D1,D0: #x00 - #x01 - X(1) = #x98, borrow
  (t1 m '(#x8101) "sbcd" :d '((0 . 0) (1 . 1)) :ccr #x10
      :check (lambda (c) (want m "sbcd 00-01-1" (dreg c 0) #x98) (want m "sbcd X C" (logand (ccr c) #x11) #x11)))
  ;; ABCD D1,D0: #x45 + #x38 = #x83
  (t1 m '(#xC101) "abcd" :d '((0 . #x45) (1 . #x38))
      :check (lambda (c) (want m "abcd 45+38" (dreg c 0) #x83) (want m "abcd X C" (logand (ccr c) #x11) 0)))
  ;; NBCD D0: 0 - #x01 = #x99, borrow
  (t1 m '(#x4800) "nbcd" :d '((0 . 1))
      :check (lambda (c) (want m "nbcd 01" (dreg c 0) #x99) (want m "nbcd X C" (logand (ccr c) #x11) #x11)))
  ;; MOVE.W D0,(A0)+
  (t1 m '(#x30C0) "move.w" :d '((0 . #x8001)) :a '((0 . #x3000))
      :check (lambda (c) (want m "move.w d0,(a0)+: memory" (mem-read 16 #x3000) #x8001)
               (want m "move.w: a0 + 2" (areg c 0) #x3002) (want m "move.w ccr N" (ccr c) #x08)))
  ;; MOVEM.L D0-D1/A0,-(A7): the list reversed, D0 at the lowest address
  (t1 m '(#x48E7 #xC080) "movem.l" :d '((0 . #x11111111) (1 . #x22222222)) :a '((0 . #x33333333))
      :check (lambda (c) (want m "movem.l: a7" (areg c 7) #x7FF4)
               (want m "movem.l: d0 at 7FF4" (mem-read 32 #x7FF4) #x11111111)
               (want m "movem.l: a0 at 7FFC" (mem-read 32 #x7FFC) #x33333333)))
  ;; MOVEM.W (A7)+,D2-D3: words sign-extended
  (t1 m '(#x4C9F #x000C) "movem.w" :mem '((#x7000 16 #x8000) (#x7002 16 #x0001)) :a '((7 . #x7000))
      :check (lambda (c) (want m "movem.w: d2" (dreg c 2) #xFFFF8000) (want m "movem.w: d3" (dreg c 3) 1)
               (want m "movem.w: a7" (areg c 7) #x7004)))
  ;; BRA.S .+4
  (t1 m '(#x6002) "bra.s" :check (lambda (c) (want m "bra.s .+4" (m68k-pc c) #x1004)))
  ;; BSR.W .+#x100: the return address pushed
  (t1 m '(#x6100 #x00FE) "bsr.w"
      :check (lambda (c) (want m "bsr.w: pc" (m68k-pc c) #x1100) (want m "bsr.w: return" (mem-read 32 (areg c 7)) #x1004)))
  ;; DBF D0: 2 -> 1, branch; 0 -> #xFFFF, fall through
  (t1 m '(#x51C8 #xFFFC) "dbf" :d '((0 . 2))
      :check (lambda (c) (want m "dbf: d0" (dreg c 0) 1) (want m "dbf: branch" (m68k-pc c) #xFFE)))
  (t1 m '(#x51C8 #xFFFC) "dbf" :d '((0 . #x10000))
      :check (lambda (c) (want m "dbf 0: d0.w -1" (dreg c 0) #x1FFFF) (want m "dbf 0: falls through" (m68k-pc c) #x1004)))
  ;; TRAP #5: vector 37, the next PC stacked
  (t1 m '(#x4E45) nil
      :check (lambda (c) (want m "trap #5: vector 37" (m68k-pc c) (handler 37))
               (want m "trap #5: stacked PC" (mem-read 32 (+ (areg c 7) 2)) #x1002)))
  ;; ILLEGAL: vector 4, its own PC stacked; the A-line: vector 10
  (t1 m '(#x4AFC) nil
      :check (lambda (c) (want m "illegal: vector 4" (m68k-pc c) (handler 4))
               (want m "illegal: stacked PC" (mem-read 32 (+ (areg c 7) 2)) #x1000)))
  (t1 m '(#xA123) nil :check (lambda (c) (want m "a-line: vector 10" (m68k-pc c) (handler 10))))
  ;; TAS (A0)
  (t1 m '(#x4AD0) "tas" :a '((0 . #x3000)) :mem '((#x3000 8 0))
      :check (lambda (c) (want m "tas: byte" (mem-read 8 #x3000) #x80) (want m "tas ccr Z" (ccr c) #x04)))
  ;; STOP #$2000, then interrupt level 1 (autovector 25)
  (let ((c (t1 m '(#x4E72 #x2000) nil :check (lambda (c) (want m "stop: waits" (m68k-stop c) 1)))))
    (steps m c)
    (want m "stop: still waits" (m68k-pc c) #x1004)
    (setf (m68k-irq c) 1 (m68k-ivec c) +ivec-autovector+)
    (steps m c)
    (want m "irq 1: autovector 25" (m68k-pc c) (handler 25))
    (want m "irq 1: IPL 1" (ldb (byte 3 8) (m68k-sr c)) 1)
    (want m "irq 1: stacked PC" (mem-read 32 (+ (areg c 7) 2)) #x1004))
  ;; PACK D0,D1,#0 and UNPK D0,D1,#$3030 (68020 and later, not the CPU32)
  (when (member m *020+*)
    (t1 m '(#x8340 #x0000) "pack" :d '((0 . #x0305))
        :check (lambda (c) (want m "pack d0,d1,#0" (logand (dreg c 1) #xFF) #x35)))
    (t1 m '(#x8380 #x3030) "unpk" :d '((0 . #x35))
        :check (lambda (c) (want m "unpk d0,d1,#$3030" (logand (dreg c 1) #xFFFF) #x3335)))))

;;; ---- the 68000 and the 68020 and later differ ------------------------------------

(dolist (m *all*)
  (let ((odd (member m '(:m68000 :m68008 :m68010 :cpu32 :scc68070))))
    ;; MOVE.W (A0),D0 at an odd address: an address error on the 68000,
    ;; 68010 and CPU32; a misaligned access from the 68020 on
    (t1 m '(#x3010) nil :a '((0 . #x3001)) :mem '((#x3001 16 #x1234))
        :check (lambda (c)
                 (if odd
                     (progn (want m "move.w (odd): vector 3" (m68k-pc c) (handler 3))
                            (want m "move.w (odd): fault address"
                                  (mem-read 32 (+ (areg c 7) (case m ((:m68000 :m68008 :scc68070) 2) (:cpu32 8) (t 10))))
                                  #x3001))
                     (want m "move.w (odd): read" (dreg c 0) #x1234))))
    ;; LEA (8,A0,D1.L*2),A1: the 68000 has no scale *(unverified)*
    (t1 m '(#x43F0 #x1A08) "lea" :a '((0 . #x100)) :d '((1 . #x10))
        :check (lambda (c) (want m "lea (8,a0,d1.l*2)" (areg c 1)
                                 (if (member m '(:m68000 :m68008 :m68010 :scc68070)) #x118 #x128))))
    ;; MOVE.W SR,D0 in user mode: allowed on the 68000, privileged from the 68010
    (t1 m '(#x40C0) nil :sr #x0004
        :check (lambda (c)
                 (if (member m '(:m68000 :m68008 :scc68070))
                     (want m "move sr,d0 (user)" (logand (dreg c 0) #xFFFF) #x0004)
                     (want m "move sr,d0 (user): vector 8" (m68k-pc c) (handler 8)))))
    ;; MOVEC VBR,D0: from the 68010 (and the CPU32); illegal on the 68000
    (t1 m '(#x4E7A #x0801) nil
        :check (lambda (c)
                 (if (member m '(:m68000 :m68008 :scc68070))
                     (want m "movec vbr,d0: vector 4" (m68k-pc c) (handler 4))
                     (want m "movec vbr,d0" (dreg c 0) 0))))
    ;; the frame of TRAP #5: 6 bytes on the 68000, format 0 from the 68010
    (t1 m '(#x4E45) nil
        :check (lambda (c)
                 (if (member m '(:m68000 :m68008 :scc68070))
                     (want m "trap frame: 6 bytes" (areg c 7) (- #x8000 6))
                     (progn (want m "trap frame: 8 bytes" (areg c 7) (- #x8000 8))
                            (want m "trap frame: format 0, vector 37" (mem-read 16 (+ (areg c 7) 6)) (* 4 37))))))
    ;; CHK.W D1,D0 out of bounds: vector 6; format 2 from the 68020 (the
    ;; instruction's address at offset 8)
    (t1 m '(#x4181) nil :d '((0 . 9) (1 . 5))
        :check (lambda (c)
                 (want m "chk.w 9 > 5: vector 6" (m68k-pc c) (handler 6))
                 (want m "chk.w: N clear" (logand (ccr c) 8) 0)
                 (want m "chk: stacked PC (next)" (mem-read 32 (+ (areg c 7) 2)) #x1002)
                 (when (member m (cons :cpu32 *020+*))
                   (want m "chk: format 2" (mem-read 16 (+ (areg c 7) 6)) (logior #x2000 (* 4 6)))
                   (want m "chk: its address" (mem-read 32 (+ (areg c 7) 8)) #x1000))))))

;;; ---- the 68020's (and later) instructions ---------------------------------------

(dolist (m *020+*)
  (let ((no64 (member m '(:m68ec060 :m68lc060 :m68060))))
    ;; MULU.L D1,D2:D0: #xFFFFFFFF^2 = #xFFFFFFFE00000001; the 68060 traps it (vector 61)
    (t1 m '(#x4C01 #x0402) nil :d '((0 . #xFFFFFFFF) (1 . #xFFFFFFFF))
        :check (lambda (c)
                 (if no64
                     (want m "mulu.l 64: vector 61" (m68k-pc c) (handler 61))
                     (progn (want m "mulu.l d1,d2:d0 low" (dreg c 0) 1)
                            (want m "mulu.l high" (dreg c 2) #xFFFFFFFE)
                            (want m "mulu.l ccr N" (ccr c) #x08)))))
    ;; DIVS.L D1,D2:D0: -100 / 7 = -14 rem -2
    (t1 m '(#x4C41 #x0C02) nil :d '((0 . #xFFFFFF9C) (2 . #xFFFFFFFF) (1 . 7))
        :check (lambda (c)
                 (if no64
                     (want m "divs.l 64: vector 61" (m68k-pc c) (handler 61))
                     (progn (want m "divs.l quotient" (dreg c 0) #xFFFFFFF2)
                            (want m "divs.l remainder" (dreg c 2) #xFFFFFFFE)))))
    ;; DIVU.L D1,D0 (Dr = Dq: no remainder)
    (t1 m '(#x4C41 #x0000) "divu.l" :d '((0 . 100) (1 . 7))
        :check (lambda (c) (want m "divu.l d1,d0" (dreg c 0) 14)))
    ;; BFEXTU D0{4:8},D1
    (t1 m '(#xE9C0 #x1108) "bfextu" :d '((0 . #x12345678))
        :check (lambda (c) (want m "bfextu d0{4:8}" (dreg c 1) #x23)))
    ;; BFINS D1,(A0){0:12}: #xABC over #x1234 -> #xABC4
    (t1 m '(#xEFD0 #x100C) "bfins" :d '((1 . #xABC)) :a '((0 . #x3000)) :mem '((#x3000 16 #x1234))
        :check (lambda (c) (want m "bfins (a0){0:12}" (mem-read 16 #x3000) #xABC4)
                 (want m "bfins ccr N" (ccr c) #x08)))
    ;; BFFFO D0{D2:D3},D1: offset 4, width 8 of #x01000000: bit 24 is offset 7
    (t1 m '(#xEDC0 #x18A3) "bfffo" :d '((0 . #x01000000) (2 . 4) (3 . 8))
        :check (lambda (c) (want m "bfffo" (dreg c 1) 7)))
    ;; MOVE.L -(A1),(8,A2,D3.W*4)
    (t1 m '(#x25A1 #x3408) "move.l" :a '((1 . #x3004) (2 . #x3100)) :d '((3 . 2)) :mem '((#x3000 32 #xCAFEF00D))
        :check (lambda (c) (want m "move.l -(a1),(8,a2,d3.w*4)" (mem-read 32 #x3110) #xCAFEF00D)))
    ;; LEA ([4,A0],D1.W,12),A1: memory indirect, post-indexed
    (t1 m '(#x43F0 #x1126 #x0004 #x000C) "lea" :a '((0 . #x100)) :d '((1 . #x10)) :mem '((#x104 32 #x3000))
        :check (lambda (c) (want m "lea ([4,a0],d1.w,12)" (areg c 1) #x301C)))
    ;; CHK2.W (A0),D0: the bounds 10 .. 20; the 68060 traps CHK2 (vector 61)
    (t1 m '(#x02D0 #x0800) nil :a '((0 . #x3000)) :d '((0 . 25)) :mem '((#x3000 16 10) (#x3002 16 20))
        :check (lambda (c) (want m "chk2.w 25 in 10..20: vector" (m68k-pc c) (handler (if no64 61 6)))))
    (unless no64
      (t1 m '(#x02D0 #x0800) "chk2" :a '((0 . #x3000)) :d '((0 . 15)) :mem '((#x3000 16 10) (#x3002 16 20))
          :check (lambda (c) (want m "chk2.w 15 in 10..20: C" (logand (ccr c) 1) 0))))
    ;; CAS.L D0,D1,(A0): equal: D1 written
    (t1 m '(#x0ED0 #x0040) "cas.l" :a '((0 . #x3000)) :d '((0 . 5) (1 . 9)) :mem '((#x3000 32 5))
        :check (lambda (c) (want m "cas.l equal: written" (mem-read 32 #x3000) 9) (want m "cas.l ccr Z" (ccr c) #x04)))
    ;; TRAPEQ.W #1 with Z: vector 7
    (t1 m '(#x57FA #x0001) nil :ccr #x04
        :check (lambda (c) (want m "trapeq.w: vector 7" (m68k-pc c) (handler 7))
                 (want m "trapeq.w: next PC" (mem-read 32 (+ (areg c 7) 2)) #x1004)))
    ;; MOVEC D0,CACR: the model's bits only
    (t1 m '(#x4E7B #x0002) "movec" :d '((0 . #xFFFFFFFF))
        :check (lambda (c) (want m "movec d0,cacr" (m68k-cacr c) (model-prop m :cacr-mask))))))

;;; ---- the 24-bit address bus --------------------------------------------------------

(dolist (m '(:m68000 :m68010 :m68ec020 :cpu32 :m68020))
  ;; MOVE.W (A0),D0 at #x01003000: #x003000 on a 24-bit bus
  (mem-write 16 #x3000 #x5A5A)
  (t1 m '(#x3010) "move.w 24-bit" :a '((0 . #x01003000))
      :check (lambda (c) (want m "move.w (#x01003000),d0" (dreg c 0)
                               (if (eq m :m68020) (mem-read 16 #x01003000) #x5A5A)))))

(summary)

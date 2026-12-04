;;;; sem.lisp - the 6502 family's semantics on sample values, per model: flags, decimal mode, quirks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each line is one short program at $0200 run for some steps on one model,
;;;; then A X Y P S PC and the cycles. The expected values are the sources'
;;;; (the line's comment): [MCS6500] for the documented operations, [DECIMAL]
;;;; for the decimal mode's flags per core, [NMOS-NMS] for the undocumented
;;;; opcodes, [NESDEV] for the 2A03, [MOS6510] for the port. Test m6502_sem.

(in-package :isa.m6502)

(defvar *cpu* (make-m6502))
(declaim (type m6502 *cpu*))

(defun sem-init (a x y p)
  (declare (type (unsigned-byte 8) a x y p))
  (let ((cpu *cpu*))
    (setf (aref (m6502-r cpu) 0) a (aref (m6502-r cpu) 1) x (aref (m6502-r cpu) 2) y
          (m6502-p cpu) p (m6502-s cpu) #xFD (m6502-pc cpu) #x200 (m6502-npc cpu) #x200
          (m6502-halt cpu) 0 (m6502-irq cpu) 0 (m6502-nmi cpu) 0 (m6502-rst cpu) 0
          (m6502-ipoll cpu) 0 (m6502-exc cpu) 0 (m6502-cyc cpu) 0
          (m6502-ddr cpu) 0 (m6502-por cpu) 0 (m6502-pin cpu) #xFF))
  nil)

(defun sem-print ()
  (let ((cpu *cpu*))
    (host-write-string " a=") (host-write-hex (aref (m6502-r cpu) 0) 2)
    (host-write-string " x=") (host-write-hex (aref (m6502-r cpu) 1) 2)
    (host-write-string " y=") (host-write-hex (aref (m6502-r cpu) 2) 2)
    (host-write-string " p=") (host-write-hex (m6502-p cpu) 2)
    (host-write-string " s=") (host-write-hex (m6502-s cpu) 2)
    (host-write-string " pc=") (host-write-hex (m6502-pc cpu) 4)
    (host-write-string " cyc=") (host-write-dec (m6502-cyc cpu))
    (host-newline))
  nil)

;; (sem MODEL NAME (A X Y P) STEPS (BYTE...) ((ADDR . BYTE)...)): BYTES at
;; $0200, POKES elsewhere, STEPS steps of MODEL, the state printed
(defmacro sem (model name (a x y p) steps bytes &optional pokes)
  `(progn
     (sem-init ,a ,x ,y ,p)
     ,@(loop for b in bytes for i from 0 collect `(mem-write 8 ,(+ #x200 i) ,b))
     ,@(loop for (ad . b) in pokes collect `(mem-write 8 ,ad ,b))
     (dotimes (k ,steps) (,(m6502-sym (m6502-model-isa model) "STEP") *cpu*))
     (host-write-string ,(format nil "~(~A~) ~A" model name))
     (sem-print)))

(define-entry main "main" ()
  ;; P: #x20 is bit 5 alone; C=#x01 Z=#x02 I=#x04 D=#x08 V=#x40 N=#x80
  ;; binary ADC: $50+$50 = $A0, V and N set, C clear [MCS6500] 2.2.1
  (sem :mos6502 "adc-v" (#x50 0 0 #x20) 1 (#x69 #x50))
  ;; decimal ADC: 58+46+1 = 105: A=$05, C set [MCS6500] 2.2.2 example
  (sem :mos6502 "adc-d" (#x58 0 0 #x29) 1 (#x69 #x46))
  ;; decimal 99+01 on NMOS: A=$00 C=1; Z from the binary sum $9A (clear),
  ;; N from the high digit before its fix ($A0: set) [DECIMAL] appendix A
  (sem :mos6502 "adc-d99" (#x99 0 0 #x28) 1 (#x69 #x01))
  ;; the 2A03 has no decimal mode: 99+01 = $9A, N set, D kept [NESDEV]
  (sem :rp2a03 "adc-d99" (#x99 0 0 #x28) 1 (#x69 #x01))
  ;; decimal 00-01 = 99, borrow (C clear); NMOS N and Z of the binary $FF [DECIMAL]
  (sem :mos6502 "sbc-d" (#x00 0 0 #x29) 1 (#xE9 #x01))
  ;; CMP: A=$40 against $41: C clear, N set (the difference $FF) [MCS6500] 4.2.1
  (sem :mos6502 "cmp" (#x40 0 0 #x20) 1 (#xC9 #x41))
  ;; JMP ($02FF): the high byte from $0200 (the opcode $6C): $6C34 [MCS6500] appendix A
  (sem :mos6502 "jmp-ind" (0 0 0 #x20) 1 (#x6C #xFF #x02) ((#x2FF . #x34)))
  ;; BRK: PC+2 and P with B pushed, I set, the vector $FFFE; 7 cycles [MCS6500] 9.11
  (sem :mos6502 "brk" (0 0 0 #x20) 1 (#x00 #xEA) ((#xFFFE . #x00) (#xFFFF . #x30)))
  ;; the BRK's pushes: $02 $02 $30 at $01FD $01FC $01FB
  (sem :mos6502 "brk-stack" (0 0 0 #x20) 2 (#x00 #xEA #xAD #xFC #x01) ((#xFFFE . #x02) (#xFFFF . #x02)))
  ;; JSR then RTS: back after the JSR; 6 + 6 cycles [MCS6500] 8.1
  (sem :mos6502 "jsr-rts" (0 0 0 #x20) 2 (#x20 #x10 #x02) ((#x210 . #x60)))
  ;; LAX $10 (zero page) loads A and X [NMOS-NMS]
  (sem :mos6502 "lax" (0 0 0 #x20) 1 (#xA7 #x10) ((#x10 . #x81)))
  ;; DCP $10: $11 -> $10, compared with A=$10: Z and C set
  (sem :mos6502 "dcp" (#x10 0 0 #x20) 1 (#xC7 #x10) ((#x10 . #x11)))
  ;; ARR #$FF with A=$FF, C=1: (A and $FF) ROR = $FF; C = bit 6, V = bit 6 xor bit 5 [NMOS-NMS]
  (sem :mos6502 "arr" (#xFF 0 0 #x21) 1 (#x6B #xFF))
  ;; SBX #$01: X = (A and X) - 1 = $0F, C set (no borrow) [NMOS-NMS]
  (sem :mos6502 "sbx" (#x1F #x30 0 #x20) 1 (#xCB #x01))
  ;; a JAM stops the core: PC stays on the next byte [NMOS-NMS]
  (sem :mos6502 "jam" (0 0 0 #x20) 2 (#x02 #xEA))
  ;; the 6510's port: DDR=$07, data $05, read back: (05 and 07) or (pins FF and F8) = $FD [MOS6510]
  (sem :mos6510 "port" (0 0 0 #x20) 5 (#xA9 #x07 #x85 #x00 #xA9 #x05 #x85 #x01 #xA5 #x01))
  ;; ... and the DDR reads back at $00
  (sem :mos6510 "ddr" (0 0 0 #x20) 3 (#xA9 #x07 #x85 #x00 #xA5 #x00))
  ;; the 6507 has 13 address lines: LDA $2010 reads $0010 [MOS6507]
  (sem :mos6507 "a13" (0 0 0 #x20) 1 (#xAD #x10 #x20) ((#x10 . #x42) (#x2010 . #x99)))
  ;; the 8502's port is the 6510's, one pin more (P6) [MOS8502]
  (sem :mos8502 "port" (0 0 0 #x20) 5 (#xA9 #x40 #x85 #x00 #xA9 #x00 #x85 #x01 #xA5 #x01))
  ;; the 2A07 (PAL NES) has no decimal mode either [NESDEV]
  (sem :rp2a07 "sbc-d" (#x00 0 0 #x29) 1 (#xE9 #x01))
  ;; the 65C02: decimal 99+01 with valid flags, Z set, N clear, one cycle more [W65C02S] [DECIMAL]
  (sem :w65c02s "adc-d99" (#x99 0 0 #x28) 1 (#x69 #x01))
  ;; decimal 00-01 = 99: N set from the result [DECIMAL] seq. 4
  (sem :w65c02s "sbc-d" (#x00 0 0 #x29) 1 (#xE9 #x01))
  ;; JMP ($02FF) carries into the high byte: the pointer at $02FF/$0300 [W65C02S]
  (sem :w65c02s "jmp-ind" (0 0 0 #x20) 1 (#x6C #xFF #x02) ((#x2FF . #x34) (#x300 . #x12)))
  ;; BRK clears D on the 65C02 [W65C02S]
  (sem :w65c02s "brk" (0 0 0 #x28) 1 (#x00 #xEA) ((#xFFFE . #x00) (#xFFFF . #x30)))
  ;; BIT #$80 with A=$7F: Z set, N and V kept clear [W65C02S]
  (sem :w65c02s "bit-imm" (#x7F 0 0 #x20) 1 (#x89 #x80))
  ;; TSB $10: $0F or A=$F0 -> $FF; LDA $10 reads the byte back [W65C02S]
  (sem :w65c02s "tsb" (#xF0 0 0 #x20) 2 (#x04 #x10 #xA5 #x10) ((#x10 . #x0F)))
  ;; STZ $10 then LDA $10: zero [W65C02S]
  (sem :w65c02s "stz" (#xFF 0 0 #x20) 2 (#x64 #x10 #xA5 #x10) ((#x10 . #x5A)))
  ;; PHX, PLY: Y = X [W65C02S]
  (sem :w65c02s "phx-ply" (0 #x81 0 #x20) 2 (#xDA #x7A))
  ;; SMB3 $10, BBS3 $10 taken by +2 to $0207 [R65C02]
  (sem :r65c02 "smb-bbs" (0 0 0 #x20) 2 (#xB7 #x10 #xBF #x10 #x02) ((#x10 . #x00)))
  ;; on the SY65C02 $B7 is a NOP that reads zero page: $10 is kept [SST65X02]
  (sem :sy65c02 "nop-b7" (0 0 0 #x20) 2 (#xB7 #x10 #xA5 #x10) ((#x10 . #x00)))
  ;; WAI halts the W65C02S; the next step is an idle cycle [W65C02S]
  (sem :w65c02s "wai" (0 0 0 #x20) 2 (#xCB #xEA))
  ;; the 6502 has no port: $01 is memory
  (sem :mos6502 "noport" (0 0 0 #x20) 3 (#xA9 #x07 #x85 #x01 #xA5 #x01)))

#-ctil (main)

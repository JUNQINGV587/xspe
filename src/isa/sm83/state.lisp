;;;; state.lisp - the SM83's state: registers, flags, interrupt enable, HALT, control flow, the bus.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Game Boy's CPU core [PANDOCS] "CPU Registers and Flags": eight 8-bit
;;;; registers A F B C D E H L, paired as AF BC DE HL, a 16-bit SP and PC.
;;;; F holds the flags Z (bit 7), N (6), H (5), C (4); its low nybble reads 0.
;;;; IME, the interrupt master enable, is set by EI one instruction late
;;;; (eidelay) and by RETI at once ("Interrupts", "EI"). HALT stops the CPU
;;;; until an interrupt is pending; the machine wakes it (halt 0). An
;;;; illegal opcode locks it up for good (locked) ("CPU Instruction Set").
;;;;
;;;; Memory (docs/norm.md topic 8): every access is one byte on the bus, as
;;;; the SM83's is: the machine's bus (bus.lisp, SM83-BUS-READ8 and -WRITE8,
;;;; which a machine defines again: the cartridge, video RAM, the I/O
;;;; registers live there), little-endian for a 16-bit operand read or
;;;; written a byte at a time. cycles counts the T-cycles the instructions
;;;; ran (the table's counts, the shorter for a conditional one not taken),
;;;; for the machine's timers and video.
;;;;
;;;; Control flow (topic 4): pc is the opcode; the step sets npc past it, and
;;;; each immediate byte the instruction reads moves npc on (NEXT-BYTE).

(in-package :isa.sm83)

(defisa sm83 :width 8 :endian :little :state sm83
  :doc "the SM83 (the Game Boy's CPU): its opcodes, the first byte")
(defisa sm83cb :width 8 :endian :little :state sm83
  :doc "the SM83's opcodes after the prefix #xCB")

(defstruct (sm83 (:conc-name sm83-))
  (a 0 :type (unsigned-byte 8)) (f 0 :type (unsigned-byte 8))
  (b 0 :type (unsigned-byte 8)) (c 0 :type (unsigned-byte 8))
  (d 0 :type (unsigned-byte 8)) (e 0 :type (unsigned-byte 8))
  (h 0 :type (unsigned-byte 8)) (l 0 :type (unsigned-byte 8))
  (sp 0 :type (unsigned-byte 16))
  (pc 0 :type (unsigned-byte 16))
  (npc 0 :type (unsigned-byte 16))
  (ime 0 :type (unsigned-byte 8))
  (eidelay 0 :type (unsigned-byte 8))      ; EI: 1 in its own step, 2 in the next, then IME
  (halt 0 :type (unsigned-byte 8))         ; 1: stopped by HALT (or STOP) until the machine wakes it
  (haltbug 0 :type (unsigned-byte 8))      ; 1: the next fetch does not move pc (HALT with IME 0, a request pending)
  (locked 0 :type (unsigned-byte 8))       ; 1: an illegal opcode locked the CPU up
  (took 0 :type (unsigned-byte 8))         ; 1: this conditional instruction's branch was taken
  (cycles 0 :type (unsigned-byte 64))      ; T-cycles run
  (exc 0 :type (unsigned-byte 8))
  (refused 0 :type (unsigned-byte 8)))

(defconstant +exc-refused+ 1)

(defregs sm83
  (a :width 8) (b :width 8) (c :width 8) (d :width 8) (e :width 8) (h :width 8) (l :width 8)
  (f :width 8 :role :flags :fields ((cf 4) (hf 5) (nf 6) (zf 7)))
  (sp :width 16))

(defexceptions sm83 :place (sm83-exc cpu) :exit (return-from sm83-sem 0)
  :kinds ((:not-described +exc-refused+)))

(defcontrol sm83 :pc (sm83-pc cpu) :npc (sm83-npc cpu) :addr-width 16 :insn-bytes 1 :rel-base :pc)

(defmem sm83 :order :le :addr-width 16 :bus sm83-bus)

;; the byte at npc, npc moved past it (an immediate operand)
(defmacro next-byte ()
  (let ((v (gensym "B")))
    `(let ((,v (mem 8 (sm83-npc cpu))))
       (setf (sm83-npc cpu) (wrap 16 (+ (sm83-npc cpu) 1)))
       ,v)))

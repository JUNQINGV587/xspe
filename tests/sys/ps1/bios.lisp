;;;; bios.lisp - the HLE BIOS's functions on hand-made calls: memory cards, boot_cnf, the control blocks, the timers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each case sets the argument registers, calls the function of the B
;;;; table as the trap does (CALL-B), and prints the result in v0, the
;;;; events the call raised (delivered at the next interrupt) and what
;;;; B(5Ch) _card_status answers next. The values are those of [PSXSPX]
;;;; "BIOS Memory Card Functions": B(4Eh) _card_write and B(4Fh) _card_read
;;;; return 1 when the transfer starts and 0 only for an invalid sector (400h
;;;; is taken); without a card the transfer ends in a timeout, EvSpTIMOUT
;;;; (100h) of the classes F4000001h (SwCARD) and F0000011h (HwCARD), status
;;;; 11h; a card answers sector 400h with its end byte FFh=BadSector ("Memory
;;;; Card Read/Write Commands"), EvSpERROR (8000h), status 21h.
;;;;
;;;; boot_cnf_values: the code [PSXSPX] lists as "set_conf_without_realloc"
;;;; (its words as the document prints them) reads the A(9Dh) GetConf entry
;;;; of the A table, takes the address from GetConf's first two opcodes (lui
;;;; msw; lw lsw+8) and writes num_TCB, num_EvCB and stacktop there; GetConf
;;;; then returns them, and the code raised no exception.
;;;;
;;;; The control blocks where the table of tables says ("BIOS Memory Map",
;;;; "Table of Tables"), as a game that makes them itself leaves them (as
;;;; SetConf does): C(08h) SysInitMemory moves kernel memory, B(00h) takes
;;;; from it, and the table's TCB and EvCB entries moved there are where
;;;; OpenThread, ChangeThread and OpenEvent work.
;;;;
;;;; B(02h) init_timer (SetRCnt) writes the MODE [PSXSPX] gives it, 48h with
;;;; the flags' bits: bit 0 clear the counter's own clock, which for timer 1
;;;; is the hblank ("Timers"), so a target of 15 with the IRQ raises IRQ5 at
;;;; the 15th hblank and restarts the count.

(in-package :sys.ps1.bios)

(defvar *fails* 0)

(defun want (what got expected)
  (format t "~60A ~8,'0X~:[  WRONG, want ~8,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun bios-call (table n a0 a1 a2)
  "A(N) or B(N) (TABLE #xA or #xB) with A0..A2, the events raised before it dropped -> v0"
  (setq *async-n* 0)
  (set-reg r-a0 a0) (set-reg r-a1 a1) (set-reg r-a2 a2) (set-reg r-ra #x80001234)
  (case table (#xA (call-a n)) (#xB (call-b n)) (t (call-c n)))
  (reg r-v0))

(defun b-call (n a0 a1 a2) (bios-call #xB n a0 a1 a2))

(defun want-events (what pairs)
  "the events the last call raised, as PAIRS of class and spec"
  (want (format nil "~A: events raised" what) *async-n* (length pairs))
  (loop for p in pairs for i from 0
        do (want (format nil "~A: event ~D class" what i) (aref *async* (* 2 i)) (first p))
           (want (format nil "~A: event ~D spec" what i) (aref *async* (+ 1 (* 2 i))) (second p))))

(defun bios-main ()
  (ps1-reset)
  (setf (aref *card-on* 0) 0 (aref *card-on* 1) 0)
  ;; no card in slot 1: the write starts, and ends in a timeout
  (want "no card: B(4Eh)(00h, 3Fh, buf) returns" (b-call #x4E 0 #x3F #x80010000) 1)
  (want "no card: back at ra" (mips-pc *cpu*) #x80001234)
  (want-events "no card" '((#xF4000001 #x100) (#xF0000011 #x100)))
  (want "no card: B(5Ch)(0) _card_status" (b-call #x5C 0 0 0) #x11)
  (want "no card: B(5Dh)(0) _card_wait" (b-call #x5D 0 0 0) #x11)
  (want "no card: B(4Fh)(00h, 0, buf) returns" (b-call #x4F 0 0 #x80010000) 1)
  ;; an invalid sector: refused, nothing raised
  (want "sector 401h: B(4Eh) returns" (b-call #x4E 0 #x401 #x80010000) 0)
  (want-events "sector 401h" nil)
  (want "sector FFFFFFFFh: B(4Fh) returns" (b-call #x4F 0 #xFFFFFFFF #x80010000) 0)
  ;; a card in slot 2: a frame read, status ready; sector 400h, taken, ends in an error
  (setf (aref *card-on* 1) 1)
  (dotimes (i 128) (setf (aref *card-data* (+ card-bytes (* 3 128) i)) (logand (+ i #x40) #xFF)))
  (want "card: B(4Fh)(10h, 3, buf) returns" (b-call #x4F #x10 3 #x80010000) 1)
  (want "card: the frame's byte 5 in buf" (rd8 #x80010005) #x45)
  (want-events "card" '((#xF4000001 #x4) (#xF0000011 #x4)))
  (want "card: B(5Ch)(1) _card_status" (b-call #x5C 1 0 0) 1)
  (want "card, sector 400h: B(4Eh)(10h, 400h, buf) returns" (b-call #x4E #x10 #x400 #x80010000) 1)
  (want-events "card, sector 400h" '((#xF4000001 #x8000) (#xF0000011 #x8000)))
  (want "card, sector 400h: B(5Ch)(1) _card_status" (b-call #x5C 1 0 0) #x21)
  (want "slot 1 still: B(5Ch)(0) _card_status" (b-call #x5C 0 0 0) #x11)
  ;; ---- boot_cnf_values through GetConf's opcodes
  (kernel-setup 4 16)
  (want "GetConf's lui in the A(9Dh) entry's word" (ram-read32 #x1FC12274) #x3C088000)
  (want "GetConf's lw lsw+8 in the next word" (ram-read32 #x1FC12278) #x8D080A08)
  (loop for w in '(#x8C030474 #x00000000 #x94620000 #x84630004 #x00021400 #x2442FFF8 #x00431021
                   #xAC450000 #xAC440004 #x03E00008 #xAC460008)
        for i from 0 do (ram-write32 (+ #x10000 (* 4 i)) w))
  (mips-reset *cpu* #x80010000)
  (setf (cop0r 12) 0 (cop0r 13) 0)
  (set-reg r-a0 9) (set-reg r-a1 3) (set-reg r-a2 #x801FF000) (set-reg r-ra #x80020000)
  (r3000a-sys-run *cpu* #x80020000 100)
  (want "set_conf_without_realloc: back at ra" (mips-pc *cpu*) #x80020000)
  (want "set_conf_without_realloc: Cause's ExcCode" (logand (ash (cop0r 13) -2) 31) 0)
  (bios-call #xA #x9D #x80030000 #x80030004 #x80030008)
  (want "then GetConf: num_EvCB" (rd32 #x80030000) 9)
  (want "then GetConf: num_TCB" (rd32 #x80030004) 3)
  (want "then GetConf: stacktop" (rd32 #x80030008) #x801FF000)
  (bios-call #xA #x9C 12 2 #x801FFF00)
  (want "SetConf(12, 2, 801FFF00h): num_TCB in boot_cnf_values" (rd32 #x80000A00) 2)
  (want "SetConf: num_EvCB" (rd32 #x80000A04) 12)
  (want "SetConf: stacktop" (rd32 #x80000A08) #x801FFF00)
  ;; ---- the control blocks through the table of tables
  (kernel-setup 4 16)
  (bios-call #xC #x08 #xA000E800 #x1000 0)
  (let ((tcbs (bios-call #xB #x00 (* 2 #xC0) 0 0)) (evcbs (bios-call #xB #x00 (* 4 #x1C) 0 0)))
    (want "after SysInitMemory(A000E800h, 1000h): B(00h)'s first block" tcbs #xA000E800)
    (want "and the next, after the 180h of the first" evcbs #xA000E980)
    (wr32 #x110 tcbs) (wr32 #x114 (* 2 #xC0)) (wr32 #x120 evcbs) (wr32 #x124 (* 4 #x1C))
    (wr32 tcbs #x4000) (wr32 (+ tcbs #xC0) #x1000) (wr32 (rd32 #x108) (logior (logand tcbs #x1FFFFF) #x80000000))
    (want "OpenThread takes the table's second TCB" (bios-call #xB #x0E #x80012340 #x801F0000 0) #xFF000001)
    (want "its pc in that TCB's EPC" (rd32 (+ tcbs #xC0 #x88)) #x80012340)
    (want "a third: none (the table holds two)" (bios-call #xB #x0E #x80012340 #x801F0000 0) #xFFFFFFFF)
    (bios-call #xB #x10 #xFF000001 0 0)
    (want "ChangeThread(FF000001h): the PCB at the table's second TCB" (rd32 (rd32 #x108)) (logior (+ (logand tcbs #x1FFFFF) #xC0) #x80000000))
    (want "and the thread runs at its pc" (mips-pc *cpu*) #x80012340)
    (want "OpenEvent: the table's first EvCB" (bios-call #xB #x08 #xF4000001 4 #x2000) #xF1000000)
    (want "its class in it" (rd32 evcbs) #xF4000001))
  ;; ---- B(02h) SetRCnt: the MODE it writes (INTF, bit 10, reads 1 after a write), then timer 1 in that mode
  (ps1-reset)
  (want "SetRCnt(F2000001h, 15, 1000h) returns" (b-call #x02 #xF2000001 15 #x1000) 1)
  (want "timer 1's MODE: 48h, hblanks 100h, IRQ at the target 10h" (io-read16 #x1F801114) #x558)
  (want "timer 1's target" (io-read16 #x1F801118) 15)
  (b-call #x02 #xF2000000 #x100 #x1001)
  (want "SetRCnt(F2000000h, 100h, 1001h): MODE, the system clock" (io-read16 #x1F801104) #x458)
  (b-call #x02 #xF2000002 0 #x10)
  (want "SetRCnt(F2000002h, 0, 10h): MODE, the gate and bit 8" (io-read16 #x1F801124) #x549)
  (want "SetRCnt(F2000003h, 0, 0) returns" (b-call #x02 #xF2000003 0 0) 0)
  ;; hblanks start at cycle 1615 and every 2152.9 cycles (a line, 3413 GPU clocks)
  (setq *now* 30500) (sys.ps1::run-events)
  (want "timer 1 after 14 hblanks" (io-read16 #x1F801110) 14)
  (want "and no IRQ5 yet" (logand (io-read32 #x1F801070) #x20) 0)
  (setq *now* 32500) (sys.ps1::run-events)
  (want "after 15: at the target" (io-read16 #x1F801110) 15)
  (want "IRQ5" (logand (io-read32 #x1F801070) #x20) #x20)
  (setq *now* 34500) (sys.ps1::run-events)
  (want "after 16: back at 0" (io-read16 #x1F801110) 0)
  (format t "~D wrong~%" *fails*)
  nil)

(bios-main)

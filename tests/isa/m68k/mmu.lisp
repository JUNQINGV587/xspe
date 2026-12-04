;;;; mmu.lisp - the 68040's and 68060's MMU: transparent translation, the table search, faults, PTEST, PLPA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Opcodes from m68k-elf-as (binutils 2.44, -m68040 / -m68060). The
;;;; tables and the expected values follow [MC68040UM] 3 (descriptor
;;;; formats, the three-level search, U and M) and the fault bits Linux
;;;; reads ([LINUX-M68K-TRAPS]: the 68040's SSW ATC_040 #x400, RW #x100;
;;;; the 68060's FSLW PF #x200, SP #x100, WP #x80, RW 24-23, TM 18-16).
;;;; Every handler of vector V is at #x2000 + 4V.

(in-package :isa.m68k)

(defconstant +h+ #x2000)
(defun handler (v) (+ +h+ (* 4 v)))
(loop for v from 2 below 64 do (mem-write 32 (* 4 v) (handler v)))

;; the tables: root at #x10000 (entry #x40 -> the pointer table at #x10200),
;; pointer entry 16 (logical #x80400000) -> the page table at #x10400; its
;; pages: 0 -> #x50000, 1 invalid, 2 -> #x51000 write protected, 3 ->
;; #x52000 supervisor only
(defun mmu-tables ()
  (loop for a from #x10000 below #x10500 by 4 do (mem-write 32 a 0))
  (mem-write 32 #x10100 (logior #x10200 3))
  (mem-write 32 (+ #x10200 (* 4 16)) (logior #x10400 3))
  (mem-write 32 #x10400 (logior #x50000 1))
  (mem-write 32 #x10404 0)
  (mem-write 32 #x10408 (logior #x51000 5))
  (mem-write 32 #x1040C (logior #x52000 #x81))
  (mem-write 32 #x50010 #xCAFEBABE))

(defun tm (m words what &key (tc #x8000) (dtt0 0) d a (sr nil) (dfc 5) check)
  "WORDS once in model M with the tables, TC, ITT0 transparent for every
   program access, DTT1 for #x00xxxxxx, DTT0; D, A ((n . v) ...), SR; CHECK a function of the CPU"
  (mmu-tables)
  (let ((cpu (setup m words)))
    (setf (m68k-tc cpu) tc (m68k-urp cpu) #x10000 (m68k-srp cpu) #x10000
          (m68k-itt0 cpu) #x00FFE000 (m68k-dtt0 cpu) dtt0 (m68k-dfc cpu) dfc
          ;; the vectors, the stacks, the tables: #x00xxxxxx untranslated
          (m68k-dtt1 cpu) #x0000E000)
    (dolist (y d) (set-d cpu (car y) (cdr y)))
    (dolist (y a) (set-a cpu (car y) (cdr y)))
    (when sr (setf (m68k-sr cpu) sr))
    (steps m cpu)
    (funcall check cpu)
    (when (and what (/= (m68k-stop cpu) 0))
      (want m (format nil "~A: stop" what) (m68k-stop cpu) 0))
    cpu))

;; the access error's frame: vector 2, the faulting address, the status word
(defun access-error (m c what fa status)
  (let ((sp (areg c 7)))
    (want m (format nil "~A: vector 2" what) (m68k-pc c) (handler 2))
    (want m (format nil "~A: fault address" what) (mem-read 32 (+ sp 8)) fa)
    (if (eq m :m68040)
        (want m (format nil "~A: SSW" what) (mem-read 16 (+ sp 12)) status)
        (want m (format nil "~A: FSLW" what) (mem-read 32 (+ sp 12)) status))))

(dolist (m '(:m68040 :m68060))
  ;; move.l (a0),d0: #x80400010 -> #x50010; U set in each descriptor
  (tm m '(#x2010) "read" :a '((0 . #x80400010))
      :check (lambda (c) (want m "read: d0" (dreg c 0) #xCAFEBABE)
               (want m "read: root U" (mem-read 32 #x10100) #x1020B)
               (want m "read: pointer U" (mem-read 32 (+ #x10200 64)) #x1040B)
               (want m "read: page U" (mem-read 32 #x10400) #x50009)))
  ;; move.l d0,(a0): the physical address written, M set
  (tm m '(#x2080) "write" :a '((0 . #x80400020)) :d '((0 . #x12345678))
      :check (lambda (c) (want m "write: memory" (mem-read 32 #x50020) #x12345678)
               (want m "write: page U M" (mem-read 32 #x10400) #x50019)))
  ;; 8K pages (TC P): #x80401010 is in page 0 (#x50000 + #x1010)
  (mem-write 32 #x51010 #x0BADF00D)
  (tm m '(#x2010) "8K" :tc #xC000 :a '((0 . #x80401010))
      :check (lambda (c) (want m "8K: d0" (dreg c 0) #x0BADF00D)))
  ;; DTT0 base #x80 mask 0, both modes: #x80400010 untranslated
  (mem-write 32 #x80400010 #x600DCAFE)
  (tm m '(#x2010) "dtt" :dtt0 #x8000E000 :a '((0 . #x80400010))
      :check (lambda (c) (want m "dtt: d0" (dreg c 0) #x600DCAFE)))
  ;; translation disabled: untranslated
  (tm m '(#x2010) "off" :tc 0 :a '((0 . #x80400010))
      :check (lambda (c) (want m "off: d0" (dreg c 0) #x600DCAFE)))
  ;; an invalid page: read (supervisor data, FC 5)
  (access-error m (tm m '(#x2010) nil :a '((0 . #x80401000)) :check #'identity) "invalid" #x80401000
                (if (eq m :m68040) #x0505 #x01050200))
  ;; a write-protected page: write
  (access-error m (tm m '(#x2080) nil :a '((0 . #x80402000)) :check #'identity) "write protect" #x80402000
                (if (eq m :m68040) #x0405 #x00850080))
  ;; a supervisor-only page from user mode (FC 1)
  (access-error m (tm m '(#x2010) nil :sr 0 :a '((0 . #x80403000) (7 . #x7000)) :check #'identity) "supervisor" #x80403000
                (if (eq m :m68040) #x0501 #x01010100))
  ;; the same page from supervisor mode
  (tm m '(#x2010) "supervisor page" :a '((0 . #x80403000))
      :check (lambda (c) (declare (ignore c)) nil))
  ;; pflusha: privileged
  (tm m '(#xF518) nil :sr 0 :a '((7 . #x7000))
      :check (lambda (c) (want m "pflusha user: vector 8" (m68k-pc c) (handler 8))))
  (tm m '(#xF518) "pflusha" :check (lambda (c) (want m "pflusha" (m68k-pc c) #x1002))))

;; PTESTR (a0) (68040): MMUSR the page frame, W, R; 0 when invalid
(tm :m68040 '(#xF568) "ptestr" :a '((0 . #x80402000))
    :check (lambda (c) (want :m68040 "ptestr: mmusr" (m68k-mmusr c) #x51005)))
(tm :m68040 '(#xF568) "ptestr" :a '((0 . #x80401000))
    :check (lambda (c) (want :m68040 "ptestr invalid: mmusr" (m68k-mmusr c) 0)))
(tm :m68040 '(#xF568) "ptestr" :dtt0 #x8000E000 :a '((0 . #x80401000))
    :check (lambda (c) (want :m68040 "ptestr tt: mmusr T R" (m68k-mmusr c) #x80401003)))
;; PLPAR (a0) (68060): a0 its physical address
(tm :m68060 '(#xF5C8) "plpar" :a '((0 . #x80400010))
    :check (lambda (c) (want :m68060 "plpar: a0" (areg c 0) #x50010)))
(access-error :m68060 (tm :m68060 '(#xF5C8) nil :a '((0 . #x80401000)) :check #'identity) "plpar invalid" #x80401000
              #x01050200)

(summary)

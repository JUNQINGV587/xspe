;;;; board.lisp - the board's clock, its events, the CPU's interrupts, and the hooks the machine defines again.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Time is counted in *CYCLES*, the machine's unit: the GBA's CPU cycles, the
;;;; DS's bus cycles (+BOARD-HZ+ a second; the clock per instruction is
;;;; cpu.lisp's). Each part of the board that acts at a time of its own keeps
;;;; one event slot (the machine's sched.lisp numbers them, +EV-COUNT+ of
;;;; them): the cycle of its next event, or none. *NEXT-EVENT* is the
;;;; earliest; the run loop (cpu.lisp) runs every event due before the next
;;;; instruction, through the machine's BOARD-EVENT. Everything happens in that
;;;; one order: a run is the same for the same image and input.
;;;;
;;;; The CPU's interrupt controller: IME (bit 0), IE and IF (a 1 written to IF
;;;; clears a bit; the machine's io.lisp has the registers, its sched.lisp the
;;;; bits). The CPU's IRQ line is IME on and IE AND IF not zero, in the bits
;;;; +IRQ-MASK+ keeps (the GBA's 14).
;;;;
;;;; A board of +BOARD-CPUS+ CPUs (the DS's ARM9 and ARM7) gives each its own
;;;; controller and its own four timers (timers.lisp). *IME*, *IE* and *IF*
;;;; are the running CPU's (*RUNNING-CPU*: 0 the first, the GBA's only one);
;;;; BOARD-CPU-SWITCH keeps them for the CPU that stops and takes the other's.
;;;; A device raises an interrupt on its CPU (BOARD-IRQ-RAISE-CPU), which
;;;; lands in that CPU's kept bits when another runs.
;;;;
;;;; The hooks at the end are the machine's (bus.lisp, io.lisp, sched.lisp)
;;;; and its HLE BIOS's (bios/): each file defines them again. Their versions
;;;; here are what a build without them does.

(in-package :sys.gbads)

;; (board-say level item...): SAY with the machine's name first, and :CPU the CPU's name ("gba: the CPU ...",
;; "nds: the ARM9 ..."), both strings of the machine's base.lisp
(defmacro board-say (level &rest items)
  `(say ,level ,*board-name* ": " ,@(mapcar (lambda (i) (if (eq i :cpu) *board-cpu* i)) items)))

;;; ---- the CPU (cpu.lisp runs it; the bus and the BIOS read its registers) ------------------------------

(declaim (type arm *cpu*))
(defparameter *cpu* (make-arm))
;; a board's second CPU, the DS's ARM7 that runs its program (src/sys/nds/arm7cpu.lisp)
(defmacro define-second-cpu ()
  (when (> +board-cpus+ 1) '(progn (declaim (type arm *arm7*)) (defparameter *arm7* (make-arm)))))
(define-second-cpu)

;; the running CPU's state (*RUNNING-CPU*, below): what the BIOS's code and the privileged state's calls work on
(defmacro running-arm () (if (= +board-cpus+ 1) '*cpu* '(if (= *running-cpu* 0) *cpu* *arm7*)))

(defmacro gr (n) "register N of the running CPU" `(aref (arm-r (running-arm)) ,n))

;;; ---- the clock and the events ----------------------------------------------------------------------------

(defconstant +ev-never+ #xFFFFFFFFFFFFFFFF)
(defconstant +code-none+ #xFFFFFFFF)     ; CODE-DIRTY-NEXT: no line of code was stored to
(defconstant +code-all+ #xFFFFFFFE)      ; more lines of code were stored to than were kept: every block dropped
(defconstant +ev-timer0+ 1)              ; to 4: the four timers' slots (timers.lisp), on both machines

;; the slots' array, sized by the machine's +EV-COUNT+ (lib's DEFINE-EVENT-SLOTS is another clock's: it runs
;; each event at its deadline and puts the clock back, where the GBA's bus adds an event's own cycles to it)
(defmacro define-board-slots ()
  `(progn
     (declaim (type (simple-array u64 (,+ev-count+)) *ev-at*))
     (defparameter *ev-at* (make-array ,+ev-count+ :element-type 'u64 :initial-element +ev-never+))))
(define-board-slots)

(declaim (type u64 *cycles* *next-event* *insns* *frames*) (type u8 *board-stop* *frame-done* *halted* *half*))
(defparameter *cycles* 0)
(defparameter *next-event* +ev-never+)
(defparameter *insns* 0)                 ; instructions run
(defparameter *frames* 0)                ; frames whole (the vertical blank began)
(defparameter *board-stop* 0)            ; 0 the run goes on; 1 a limit; 2 the program ended; 3 a fault
(defparameter *frame-done* 0)            ; 1 once the vertical blank began in this run of a frame
(defparameter *halted* 0)                ; 1 while the CPU waits for an interrupt
(defparameter *half* 0)                  ; an instruction run in this cycle (+INSNS-PER-CYCLE+ 2)

(defun board-schedule (slot at)
  "event SLOT due at cycle AT (+EV-NEVER+: none)"
  (declare (type u8 slot) (type u64 at))
  (setf (aref *ev-at* slot) at)
  (let ((m +ev-never+))
    (declare (type u64 m))
    (dotimes (i +ev-count+) (when (< (aref *ev-at* i) m) (setq m (aref *ev-at* i))))
    (setq *next-event* m))
  nil)

;;; ---- the CPU's interrupts --------------------------------------------------------------------------------

(defconstant +irq-timer0+ 3)             ; to 6: the timers' interrupt bits, on both machines

(declaim (type u32 *ime* *ie* *if*))
(defparameter *ime* 0)
(defparameter *ie* 0)
(defparameter *if* 0)

(declaim (type u8 *running-cpu*))
(defparameter *running-cpu* 0)           ; the CPU running, whose IME, IE and IF are *IME*, *IE*, *IF*
;; each CPU's IME, IE and IF while another runs: 3 words a CPU
(defmacro define-irq-bank ()
  `(progn (declaim (type (simple-array u32 (,(* 3 +board-cpus+))) *irq-bank*))
          (defparameter *irq-bank* (make-array ,(* 3 +board-cpus+) :element-type 'u32 :initial-element 0))))
(define-irq-bank)

(defun board-cpu-switch (c)
  "CPU C runs now: the running CPU's IME, IE and IF kept, C's taken"
  (declare (type u8 c))
  (let ((o (* 3 *running-cpu*)) (n (* 3 c)))
    (setf (aref *irq-bank* o) *ime* (aref *irq-bank* (+ o 1)) *ie* (aref *irq-bank* (+ o 2)) *if*)
    (setq *ime* (aref *irq-bank* n) *ie* (aref *irq-bank* (+ n 1)) *if* (aref *irq-bank* (+ n 2)) *running-cpu* c))
  nil)

(defun board-irq-raise-cpu (c bit)
  "interrupt BIT of CPU C's IF set (a device's request)"
  (declare (type u8 c bit))
  (if (= c *running-cpu*)
      (setq *if* (logior *if* (ash 1 bit)))
      (setf (aref *irq-bank* (+ (* 3 c) 2)) (logior (aref *irq-bank* (+ (* 3 c) 2)) (ash 1 bit))))
  nil)

(defun board-irq-raise (bit)
  "interrupt BIT of the first CPU's IF set (a device's request)"
  (declare (type u8 bit))
  (board-irq-raise-cpu 0 bit))

(defun irq-pending-p ()
  "an interrupt the CPU takes when its CPSR's I bit is clear: IME on and IE AND IF not zero"
  (and (= (logand *ime* 1) 1) (/= (logand *ie* *if* +irq-mask+) 0)))

;;; ---- what the board says one time --------------------------------------------------------------------------

(declaim (type (simple-array u8 (64)) *told*))
(defparameter *told* (make-array 64 :element-type 'u8 :initial-element 0))

(defun once (key)
  "T the first time KEY (0-63) is asked: a line the board says one time"
  (declare (type u8 key))
  (if (= (aref *told* key) 0)
      (progn (setf (aref *told* key) 1) t)
      nil))

;; the machine's options that its devices read: --saves (the save memory in its file), --deterministic (a
;; clock from the guest's time)
(declaim (type u64 *opt-saves*) (type u8 *board-deterministic*))
(defparameter *opt-saves* 0)
(defparameter *board-deterministic* 0)

;;; ---- the hooks ----------------------------------------------------------------------------------------------

(declaim (notinline io-read io-write cpu-read cpu-write peek board-event bios-call bios-reset bios-say-summary
                    timer-fifo board-run-others cpu-block cpu-block-say fetch-cycles fetch-take code-block-p code-line
                    code-line-address))
(defun io-read (width a) "a register at 04000000h read (io.lisp)" (declare (type u8 width) (type u32 a) (ignore width a)) 0)
(defun io-write (width a v) "a register written" (declare (type u8 width) (type u32 a v) (ignore width a v)) nil)
(defun cpu-read (width a) "the CPU's read through the bus (bus.lisp)" (declare (type u8 width) (type u32 a) (ignore width a)) 0)
(defun cpu-write (width a v) "the CPU's write" (declare (type u8 width) (type u32 a v) (ignore width a v)) nil)
(defun peek (width a) "a read that changes nothing (a stop's report)" (declare (type u8 width) (type u32 a) (ignore width a)) 0)
(defun board-event (slot at)
  "the event of SLOT, due at cycle AT, run (sched.lisp names the slots)"
  (declare (type u8 slot) (type u64 at) (ignore slot at))
  nil)
(defun bios-call (pc)
  "the CPU reached PC in the BIOS's range: an exception vector, or a return address the HLE BIOS left -> T
   when the BIOS ran it, NIL when nothing did (the run stops)"
  (declare (type u32 pc))
  (when (once 0) (board-say 0 :cpu " reached the BIOS at " (hex pc 8) ", and this build has no BIOS (hle off)"))
  nil)
(defun timer-fifo (i)
  "timer I (0 or 1) overflowed: the sound FIFOs it clocks take a sample (the GBA's apu.lisp; the DS has none)"
  (declare (type u8 i) (ignore i))
  nil)
(defun board-run-others ()
  "a board of more than one CPU: the others run up to the first's time, *CYCLES* (cpu.lisp)"
  nil)
(defun bios-reset () nil)
(defun bios-say-summary () nil)

;;; ---- the recompiler's hooks -------------------------------------------------------------------------------
;;; A build with the recompiler (src/rec/a32x86.lisp) runs the first CPU's code a block at a time (cpu.lisp,
;;; CPU-STEPS): CPU-BLOCK is the recompiler's, the others the machine's bus.lisp's, which knows where code may
;;; be held in a block and what it costs to fetch it

(defun cpu-block (c pc)
  "the recompiler's block of the code at PC run on C, the first CPU -> the instructions it ran, 0 when none
   (src/rec/a32x86.lisp)"
  (declare (type arm c) (type u32 pc) (ignore c pc))
  0)
(defun cpu-block-say ()
  "at a run's end: the recompiler's counts of the board's own (src/rec/a32x86.lisp)"
  nil)
(defun fetch-cycles (pc n bytes)
  "the cycles of N fetches of instructions of BYTES bytes one after the other from PC, as the bus would count
   them now (a machine whose bus counts the CPU's fetches: +INSNS-PER-CYCLE+ 0); nothing counted"
  (declare (type u32 pc n bytes) (ignore pc n bytes))
  0)
(defun fetch-take (pc n bytes)
  "the N fetches of FETCH-CYCLES counted"
  (declare (type u32 pc n bytes) (ignore pc n bytes))
  nil)
(defun code-block-p (a)
  "may a block of the recompiler hold the instruction at A? Code whose words may change with no store the bus
   sees (a device's registers), or that is seen at more than one address (a mirror), is interpreted"
  (declare (type u32 a) (ignore a))
  nil)
(defun code-line (a)
  "the line of *CODE-LINES* (below) holding the code the CPU fetches at A, +CODE-LINES+ for none"
  (declare (type u32 a) (ignore a))
  +code-lines+)
(defun code-line-address (ln)
  "the address a block reads line LN's first byte at"
  (declare (type u32 ln) (ignore ln))
  0)

;;; ---- the recompiler's lines of code ---------------------------------------------------------------------
;;; The recompiler marks the 4-byte lines (+CODE-LINE-SHIFT+) of the machine's writable memories it read a block's
;;; code from
;;; (*CODE-LINES*, +CODE-LINES+ of them: base.lisp; the machine's CODE-LINE). A store to a marked line, by the CPU, a
;;; DMA or the HLE (the machine's bus calls CODE-STORE with the line), unmarks it and queues it (*CODE-DIRTY*), and
;;; the recompiler drops the blocks that may hold its code before it runs another (CODE-DIRTY-NEXT, the line's
;;; address the machine's CODE-LINE-ADDRESS); every block when more lines were stored to than the queue holds, or
;;; the machine's map of code changed (CODE-ALL-CHANGED), as the N64's RDRAM does (src/sys/n64/rdram.lisp). A mark
;;; outlives its blocks when the recompiler drops every block (its code region full, a state loaded): a store there
;;; then drops nothing. A build whose CPU runs in its interpreter only (the interp switch) stores to none.

;; a line is a word, an A32 instruction's: data beside code (a sound driver's work area that follows its routine in
;; IWRAM, written each frame) shares no line with it, so a store to the data drops no block. A store looks first at
;; the line's 256 bytes (*CODE-AREAS*, a map small enough to stay in the cache, as the lines were before they were
;; words), and at its word only where those hold code: a store far from code costs what it did with 256-byte lines
(defconstant +code-line-shift+ 2)
(defconstant +code-area-shift+ 6)        ; the lines of a 256-byte area
(defconstant +code-queue+ 64)
(defmacro define-code-lines ()
  (unless (= (logand +code-lines+ (- (ash 1 +code-area-shift+) 1)) 0)
    (error "+CODE-LINES+ is ~D, not a whole number of ~D-line areas" +code-lines+ (ash 1 +code-area-shift+)))
  `(progn
     (declaim (type (simple-array u8 (,+code-lines+)) *code-lines*)
              (type (simple-array u8 (,(ash +code-lines+ (- +code-area-shift+)))) *code-areas*)
              (type (simple-array u32 (,+code-queue+)) *code-dirty*))
     (defparameter *code-lines* (make-array ,+code-lines+ :element-type 'u8 :initial-element 0)
       "1 for each line a block holds code of")
     (defparameter *code-areas* (make-array ,(ash +code-lines+ (- +code-area-shift+)) :element-type 'u8
                                                                                        :initial-element 0)
       "1 for each 256-byte area a line of code was marked in since the run began (CODE-MARK)")
     (defparameter *code-dirty* (make-array ,+code-queue+ :element-type 'u32 :initial-element 0)
       "the marked lines stored to since the recompiler last looked")))
(define-code-lines)
(declaim (type u8 *code-ndirty* *code-taken* *code-overflow* *code-stored*))
(defparameter *code-ndirty* 0)
(defparameter *code-taken* 0 "the queued lines CODE-DIRTY-NEXT gave since the last store to a marked one")
(defparameter *code-overflow* 0 "1: more lines were stored to than *CODE-DIRTY* holds, or the map of code changed")
;; 1 once a store reached a line of code, until the recompiler drops its blocks: a block running then (a DMA an
;; event ran in a load's read of a register) leaves at once (CPU-LOOP-ACTS-P)
(defparameter *code-stored* 0)

(defun code-mark (a)
  "the recompiler read code at A for a block: a store to its line drops the block (CODE-DIRTY-NEXT)"
  (declare (type u32 a))
  (let ((ln (code-line a)))
    (when (< ln +code-lines+)
      (setf (aref *code-lines* ln) 1 (aref *code-areas* (ash ln (- +code-area-shift+))) 1)))
  nil)

(defun code-stored-line (ln)
  "a store to line LN (+CODE-LINES+: no line of code): a line a block holds code of unmarked and queued"
  (declare (type u32 ln))
  (when (and (< ln +code-lines+) (/= (aref *code-areas* (ash ln (- +code-area-shift+))) 0)
             (/= (aref *code-lines* ln) 0))
    (setf (aref *code-lines* ln) 0)
    (if (< *code-ndirty* +code-queue+)
        (setf (aref *code-dirty* *code-ndirty*) ln *code-ndirty* (+ *code-ndirty* 1))
        (setq *code-overflow* 1))
    (setq *code-stored* 1))
  nil)

(defmacro code-store (ln)
  "a store to line LN, in a build with the recompiler"
  `(build-case (:interp nil) (t (code-stored-line ,ln))))

(defun code-all-changed ()
  "the machine's map of code changed (what an address fetches): every block dropped before the next one runs"
  (setq *code-overflow* 1 *code-stored* 1)
  nil)

(defun code-dirty-next ()
  "the first address of the next line of code a store reached since the last call (its blocks are dropped
   before the next one runs), +CODE-NONE+ when none, +CODE-ALL+ when every block is to be dropped"
  (cond ((= *code-overflow* 1)
         (setq *code-overflow* 0 *code-ndirty* 0 *code-taken* 0)
         +code-all+)
        ((< *code-taken* *code-ndirty*)
         (let ((ln (aref *code-dirty* *code-taken*)))
           (setq *code-taken* (+ *code-taken* 1))
           (code-line-address ln)))
        (t (setq *code-ndirty* 0 *code-taken* 0) +code-none+)))

;;;; timers.lisp - the four timers of the GBA and of the DS's ARM9: 04000100h-0400010Fh, the GBA's sound FIFOs' clock.
;;;; SPDX-License-Identifier: GPL-3.0-or-later AND BSD-2-Clause
;;;; Copyright 2026 the ScarletNX contributors
;;;; Copyright 2026 Mireille Meyer, Gloria Goertz
;;;;
;;;; TMxCNT_L (the count read, the reload written) and TMxCNT_H (bits 0-1
;;;; the prescaler: the board's clock (*CYCLES*: the GBA's CPU clock, the DS's
;;;; bus clock) / 1, 64, 256, 1024; bit 2 count-up: the timer counts the
;;;; overflows of the one below it, not timer 0's; bit 6 an interrupt at
;;;; overflow; bit 7 on) (GBATEK "GBA Timers", "DS Timers": the DS's are the
;;;; GBA's *(unverified)*). A port of [SCARLETNX-AGB] src/agb/board/timers.c,
;;;; whose times of a write and of a timer's first count follow [NBA]
;;;; Sources/HW/Timer.cc (its BSD-2-Clause notice below); those times are the
;;;; GBA's, taken for the DS's too, which no test on a DS has checked:
;;;;
;;;; - A timer that counts the clock is not stepped: its count is what it
;;;;   held at SINCE plus a tick per prescaler period since; its overflow is
;;;;   an event at the cycle it comes (the timer's slot, board.lisp). A
;;;;   count-up timer steps at the overflows of the one below it.
;;;; - A write reaches a timer a cycle after the CPU's store: the reload and
;;;;   the control wait, each with the cycle it lands at. At one cycle an
;;;;   overflow comes first, then a reload's write, then a control's.
;;;; - A timer started takes its reload a cycle after its control lands, in
;;;;   phase with the board's clock for its prescaler (the store at cycle t
;;;;   gives its first count at t + 2 at a prescaler of 1); one that held
;;;;   FFFFh on the prescaler's edge keeps counting from there.
;;;; - Each CPU of the board has its four (the DS's ARM9 and ARM7): timer K is
;;;;   the CPU K / 4's timer K mod 4; the registers reach the running CPU's
;;;;   (board.lisp's *RUNNING-CPU*), an overflow's interrupt its own CPU's.
;;;; - At an overflow: the reload, timer 0's and 1's sample to the sound
;;;;   FIFOs that take them (TIMER-FIFO, the GBA's apu.lisp; none on the DS),
;;;;   the interrupt, a tick of the next timer where it counts this one's.
;;;;
;;;; NanoBoyAdvance's notice: Redistribution and use in source and binary
;;;; forms, with or without modification, are permitted provided that the
;;;; following conditions are met: 1. Redistributions of source code must
;;;; retain the above copyright notice, this list of conditions and the
;;;; following disclaimer. 2. Redistributions in binary form must reproduce
;;;; the above copyright notice, this list of conditions and the following
;;;; disclaimer in the documentation and/or other materials provided with the
;;;; distribution. THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND
;;;; CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT
;;;; NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
;;;; A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
;;;; HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
;;;; SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED
;;;; TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
;;;; PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
;;;; LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
;;;; NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
;;;; SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

(in-package :sys.gbads)

;; the timers of every CPU of the board: K = 4 x the CPU + its timer (0-3), the running CPU's at its registers
(defmacro define-timer-arrays ()
  (let ((n (* 4 +board-cpus+)))
    `(progn
       (declaim (type (simple-array u16 (,n)) *tm-reload* *tm-control* *tm-next-reload* *tm-next-control*)
                (type (simple-array u32 (,n)) *tm-counter*)
                (type (simple-array u64 (,n)) *tm-since* *tm-reload-at* *tm-control-at*))
       (defparameter *tm-reload* (make-array ,n :element-type 'u16 :initial-element 0))
       (defparameter *tm-control* (make-array ,n :element-type 'u16 :initial-element 0))
       (defparameter *tm-next-reload* (make-array ,n :element-type 'u16 :initial-element 0))
       (defparameter *tm-next-control* (make-array ,n :element-type 'u16 :initial-element 0))
       (defparameter *tm-counter* (make-array ,n :element-type 'u32 :initial-element 0))   ; its count at SINCE
       (defparameter *tm-since* (make-array ,n :element-type 'u64 :initial-element 0))
       ;; the cycle a write lands, 0 none
       (defparameter *tm-reload-at* (make-array ,n :element-type 'u64 :initial-element 0))
       (defparameter *tm-control-at* (make-array ,n :element-type 'u64 :initial-element 0)))))
(define-timer-arrays)

;; timer K's event slot: the first CPU's from +EV-TIMER0+, a second's from +EV-TIMER7+ (base.lisp)
(defmacro timer-slot (k)
  (if (= +board-cpus+ 1) `(+ +ev-timer0+ ,k) `(if (< ,k 4) (+ +ev-timer0+ ,k) (+ +ev-timer7+ (- ,k 4)))))
;; timer I (0-3) of the running CPU
(defmacro timer-of (i) (if (= +board-cpus+ 1) i `(+ (* 4 *running-cpu*) ,i)))

(defmacro tm-shift (c) `(case (logand ,c 3) (0 0) (1 6) (2 8) (t 10)))

(defun tm-clocked-p (i)
  "timer I counts the clock: on, and not counting the timer below it (a CPU's timer 0 has none)"
  (declare (type u8 i))
  (let ((c (aref *tm-control* i)))
    (and (logbitp 7 c) (not (and (/= (logand i 3) 0) (logbitp 2 c))))))

(defun tm-count-at (i at)
  "timer I's count at cycle AT (a clocked one's); a read the cycle before it starts gives one less"
  (declare (type u8 i) (type u64 at))
  (let ((since (aref *tm-since* i)) (c (aref *tm-counter* i)))
    (declare (type u64 since) (type u32 c))
    (if (>= at since)
        (+ c (ash (- at since) (- (tm-shift (aref *tm-control* i)))))
        (logand (- (+ c #x10000) 1) #xFFFF))))

(defun tm-overflow-at (i)
  (declare (type u8 i))
  (+ (aref *tm-since* i) (ash (- #x10000 (aref *tm-counter* i)) (tm-shift (aref *tm-control* i)))))

(defun tm-arm (i)
  "timer I's next event: its overflow (a clocked one's), or a write landing"
  (declare (type u8 i))
  (let ((at +ev-never+))
    (declare (type u64 at))
    (when (tm-clocked-p i) (setq at (tm-overflow-at i)))
    (when (and (/= (aref *tm-reload-at* i) 0) (< (aref *tm-reload-at* i) at)) (setq at (aref *tm-reload-at* i)))
    (when (and (/= (aref *tm-control-at* i) 0) (< (aref *tm-control-at* i) at)) (setq at (aref *tm-control-at* i)))
    (board-schedule (timer-slot i) at))
  nil)

(defun tm-overflow (i at)
  "timer I's count passed FFFFh at cycle AT: the reload, the FIFOs, the interrupt, the next timer's count-up (in
   turn, no recursion)"
  (declare (type u8 i) (type u64 at))
  (let ((k i) (go-on t))
    (declare (type u8 k))
    (loop while go-on
          do (setf (aref *tm-counter* k) (aref *tm-reload* k) (aref *tm-since* k) at)
             (when (< k 2) (timer-fifo k))
             (when (logbitp 6 (aref *tm-control* k)) (board-irq-raise-cpu (ash k -2) (+ +irq-timer0+ (logand k 3))))
             (setq go-on nil)
             (when (< (logand k 3) 3)
               (let ((c (aref *tm-control* (+ k 1))))
                 (when (and (logbitp 7 c) (logbitp 2 c))
                   (setf (aref *tm-counter* (+ k 1)) (+ (aref *tm-counter* (+ k 1)) 1))
                   (if (>= (aref *tm-counter* (+ k 1)) #x10000)
                       (setq k (+ k 1) go-on t)
                       (tm-arm (+ k 1))))))))
  nil)

(defun tm-control-lands (i at)
  "TMxCNT_H of timer I lands at cycle AT"
  (declare (type u8 i) (type u64 at))
  (let ((was (logbitp 7 (aref *tm-control* i))))
    (when (tm-clocked-p i)
      (setf (aref *tm-counter* i) (tm-count-at i at))
      (when (>= (aref *tm-counter* i) #x10000) (tm-overflow i at)))
    (setf (aref *tm-control* i) (logand (aref *tm-next-control* i) #xC7) (aref *tm-control-at* i) 0)
    (when (logbitp 7 (aref *tm-control* i))
      (let ((phase (logand at (- (ash 1 (tm-shift (aref *tm-control* i))) 1)))
            (cascade (and (/= i 0) (logbitp 2 (aref *tm-control* i)))))
        (declare (type u64 phase))
        (cond (was (unless cascade (setf (aref *tm-since* i) (- at phase))))
              (cascade (setf (aref *tm-counter* i) (aref *tm-reload* i)))
              ((and (= (aref *tm-counter* i) #xFFFF) (= phase 0)) (setf (aref *tm-since* i) at))
              (t (setf (aref *tm-counter* i) (aref *tm-reload* i) (aref *tm-since* i) (+ (- at phase) 1)))))))
  nil)

(defun timer-event (i at)
  "timer I's event due at AT: its overflow first, then a reload's write landing, then a control's"
  (declare (type u8 i) (type u64 at))
  (cond ((and (tm-clocked-p i) (= (tm-overflow-at i) at)) (tm-overflow i at))
        ((= (aref *tm-reload-at* i) at)
         (setf (aref *tm-reload* i) (aref *tm-next-reload* i) (aref *tm-reload-at* i) 0))
        ((= (aref *tm-control-at* i) at) (tm-control-lands i at)))
  (tm-arm i)
  nil)

(defun timer-write (byte v)
  "TMxCNT_L (the reload) or TMxCNT_H of the timer at BYTE (100h-10Eh) written: it lands a cycle later"
  (declare (type u32 byte) (type u16 v))
  (let ((i (timer-of (ash (- byte #x100) -2))))
    (declare (type u8 i))
    (if (= (logand byte 2) 0)
        (setf (aref *tm-next-reload* i) v (aref *tm-reload-at* i) (+ *cycles* 1))
        (setf (aref *tm-next-control* i) v (aref *tm-control-at* i) (+ *cycles* 1)))
    (tm-arm i))
  nil)

(defun timer-written (byte)
  "the register at BYTE as last written (a byte's write merges into it)"
  (declare (type u32 byte))
  (let ((i (timer-of (ash (- byte #x100) -2))))
    (declare (type u8 i))
    (if (= (logand byte 2) 0)
        (if (/= (aref *tm-reload-at* i) 0) (aref *tm-next-reload* i) (aref *tm-reload* i))
        (if (/= (aref *tm-control-at* i) 0) (aref *tm-next-control* i) (aref *tm-control* i)))))

(defun timer-read (byte)
  "the register at BYTE as a read gives it: the count now, or the control"
  (declare (type u32 byte))
  (let ((i (timer-of (ash (- byte #x100) -2))))
    (declare (type u8 i))
    (cond ((/= (logand byte 2) 0) (aref *tm-control* i))
          ((tm-clocked-p i) (logand (tm-count-at i *cycles*) #xFFFF))
          (t (logand (aref *tm-counter* i) #xFFFF)))))

(defun timers-reset ()
  (dotimes (i (* 4 +board-cpus+))
    (setf (aref *tm-reload* i) 0 (aref *tm-control* i) 0 (aref *tm-next-reload* i) 0 (aref *tm-next-control* i) 0
          (aref *tm-counter* i) 0 (aref *tm-since* i) 0 (aref *tm-reload-at* i) 0 (aref *tm-control-at* i) 0)
    (board-schedule (timer-slot i) +ev-never+))
  nil)

;;;; boot.lisp - the DS board on a program of its own: the direct boot's MAC address, the IPC send FIFO's bits, interrupt and latency.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Only the static subset (docs/lisp.md): ctil evaluates it (nds_boot, with
;;;; runboot.lisp) and lowers it to C (lower_nds_boot); both must print
;;;; tests/golden/nds_boot.out. No card image: the program below is put in
;;;; main memory and the direct boot (boot.lisp) starts the ARM9 at it, with
;;;; the HLE ARM7 (arm7/) on the FIFO's other side.
;;;;
;;;; - the boot leaves a MAC address at 027FFCF4h *(unverified)*, never all
;;;;   zero (Golden Sun: Dark Dawn halts on an all-zero one)
;;;; - the ARM9 sends the OS service's request 1000h (service 12, which the HLE
;;;;   ARM7 answers with the same word): right after the store the send FIFO
;;;;   is not empty, the receive FIFO is, and no IPC interrupt is pending; the
;;;;   ARM7 takes the word +IPC-LATENCY+ bus cycles later, then the send FIFO
;;;;   is empty (its interrupt, IF bit 17) and the answer waits (IF bit 18).
;;;;   An answer within the store let a thread that sleeps for it never sleep
;;;;   (Animal Crossing: Wild World's save reads began again for ever).
;;;; - 16 words fill the send FIFO (bit 1), a 17th sets the error bit (14),
;;;;   the clear bit (3) empties it, and writing bit 14 acknowledges the error
;;;;   (GBATEK "DS Inter Process Communication" *(unverified)*). A word's read
;;;;   of IPCFIFOCNT reads its high half as 0, no unknown register.
;;;; - no$gba's debug port (04FFFA1Ch): a character a write, the low byte of
;;;;   a word's, said a line at a time at its line feed or at 4095 characters.
;;;;
;;;; The program, assembled by llvm-mc (LLVM 19.1.7, -triple=armv5te) at
;;;; 02000000h:
;;;;
;;;;   start: ldr r0, =0x04000184   ; IPCFIFOCNT
;;;;          ldr r5, =0x04000214   ; IF
;;;;          ldr r1, =0x8404       ; the FIFOs on, the send-empty and the receive interrupts on
;;;;          strh r1, [r0]
;;;;          mvn r7, #0
;;;;          str r7, [r5]          ; every request acknowledged
;;;;          ldr r2, =0x0004000C   ; service 12, request 1000h
;;;;          str r2, [r0, #4]      ; IPCFIFOSEND
;;;;          ldrh r3, [r0]
;;;;          mov r4, #0x02100000
;;;;          str r3, [r4]          ; IPCFIFOCNT right after the send
;;;;          ldr r6, [r5]
;;;;          str r6, [r4, #4]      ; IF right after the send
;;;;   done:  b done

(in-package :sys.nds)

(defconstant +t-org+ #x02000000)
(defconstant +t-done+ #x02000034)
(defconstant +t-out+ #x02100000)
(defparameter *t-prog*
  (coerce
   (list #xE59F0030 #xE59F5030 #xE59F1030 #xE1C010B0 #xE3E07000 #xE5857000 #xE59F2024 #xE5802004
         #xE1D030B0 #xE3A04621 #xE5843000 #xE5956000 #xE5846004 #xEAFFFFFE
         #x04000184 #x04000214 #x00008404 #x0004000C)
   'vector))
(declaim (type (simple-array (unsigned-byte 32) (18)) *t-prog*))

(defun t-step ()
  "the next event due, or one instruction (cpu.lisp's run loop, without its interrupts: IME stays 0)"
  (if (>= *cycles* *next-event*) (run-events) (cpu-step))
  nil)

(defun t-fifo () (bus-read 16 #x04000184))
(defun t-ipc-if () (logand (bus-read 32 #x04000214) #x60000))

(declaim (type (simple-array u8 (5)) *t-hello*))
(defparameter *t-hello* (make-array 5 :element-type 'u8 :initial-contents '(104 101 108 108 111)))

(defun t-say (name fifo irq)
  (declare (type u32 fifo irq))
  (host-write-string name)
  (host-write-string ": IPCFIFOCNT ")
  (host-write-hex fifo 4)
  (host-write-string ", IF's IPC bits ")
  (host-write-hex irq 8)
  (host-newline)
  nil)

(define-entry main "main" ()
  (setq *fmt-verbose* 0)
  (board-power-on)
  (dotimes (i 18) (mem-write 32 (+ +t-org+ (* 4 i)) (aref *t-prog* i) :le))
  (setq *arm9-entry* +t-org+)
  (board-boot)
  ;; the MAC address
  (host-write-string "mac")
  (dotimes (i 6)
    (host-write-string " ")
    (host-write-hex (bus-read 8 (+ #x027FFCF4 i)) 2))
  (host-newline)
  ;; the program to its loop
  (let ((n 0))
    (declare (type u32 n))
    (loop while (and (/= (arm-pc *cpu*) +t-done+) (< n 1000))
          do (t-step) (setq n (+ n 1))))
  (host-write-string "pc ")
  (host-write-hex (arm-pc *cpu*) 8)
  (host-newline)
  (t-say "after the send" (bus-read 32 +t-out+) (logand (bus-read 32 (+ +t-out+ 4)) #x60000))
  ;; the ARM7 takes the word at its event, +IPC-LATENCY+ after the send
  (let ((due (aref *ev-at* +ev-ipc+)))
    (declare (type u64 due))
    (host-write-string "the ARM7 takes it in ")
    (host-write-udec (- due *cycles*))
    (host-write-string " cycles")
    (host-newline)
    (loop while (< (+ *cycles* 1) due) do (t-step))
    (t-say "a cycle before" (t-fifo) (t-ipc-if))
    (loop while (< *cycles* (+ due 1)) do (t-step)))
  (t-say "after it" (t-fifo) (t-ipc-if))
  (host-write-string "answer ")
  (host-write-hex (bus-read 32 #x04100000) 8)
  (host-newline)
  ;; the FIFO full, its error, its clear
  (bus-write 32 #x04000214 #xFFFFFFFF)
  (dotimes (i 16) (bus-write 32 #x04000188 #x0000000C))
  (t-say "16 words" (t-fifo) (t-ipc-if))
  (bus-write 32 #x04000188 #x0000000C)
  (t-say "a 17th" (t-fifo) (t-ipc-if))
  (bus-write 16 #x04000184 #x8408)
  (t-say "cleared" (t-fifo) (t-ipc-if))
  (bus-write 16 #x04000184 #xC400)
  (t-say "error acknowledged" (t-fifo) (t-ipc-if))
  (let ((before *io-unknown*))
    (host-write-string "a word's read: IPCFIFOCNT ")
    (host-write-hex (bus-read 32 #x04000184) 8)
    (host-write-string ", unknown registers read ")
    (host-write-udec (- *io-unknown* before))
    (host-newline))
  (host-write-string "ipc sent ")
  (host-write-udec *ipc-sent*)
  (host-write-string ", answered ")
  (host-write-udec *ipc-replied*)
  (host-newline)
  ;; no$gba's debug port: "hello" a byte at a time, "x" as a word's low byte, the line feed; 300 characters, one
  ;; line; then 4100, said as 4095 and 5
  (dotimes (i 5) (bus-write 8 #x04FFFA1C (aref *t-hello* i)))
  (bus-write 32 #x04FFFA1C #x12345678)
  (bus-write 8 #x04FFFA1C 10)
  (dotimes (i 300) (bus-write 8 #x04FFFA1C (+ 48 (mod i 10))))
  (bus-write 8 #x04FFFA1C 10)
  (dotimes (i 4100) (bus-write 8 #x04FFFA1C (+ 97 (mod i 26))))
  (bus-write 8 #x04FFFA1C 10)
  0)

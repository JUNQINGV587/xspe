;;;; dol.lisp - a DOL into MEM1, and the CPU and low memory as the IPL leaves them for it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A DOL ([DOLPHIN] Source/Core/Core/Boot/DolReader.cpp) is a header of
;;;; 100h bytes, big-endian: the file offsets of 7 text and 11 data
;;;; sections (00, 1C), their addresses (48, 64) and sizes (90, AC), the
;;;; BSS's address and size (D8, DC) and the entry (E0). Each section is
;;;; copied to MEM1 at its address's physical one (the BATs' 80000000h and
;;;; C0000000h both map MEM1 from 0: the address without its top two
;;;; bits), and the BSS zeroed; a section or a BSS outside MEM1 or the file
;;;; is refused, said.
;;;;
;;;; No IPL runs (the hle mode). The program starts as the IPL leaves a
;;;; program it boots ([DOLPHIN] Boot/Boot_BS2Emu.cpp, the executable's
;;;; boot in Boot.cpp: SetupMSR, SetupHID, SetupBAT, SetupGCMemory,
;;;; CopyDefaultExceptionHandlers):
;;;;
;;;;   MSR    FP, IR, DR, RI
;;;;   HID0   #x0011C464 (BHT, BTIC, DCFA, DCE, ICE, NHR, DPM, DCFI written:
;;;;          it reads 0), HID1 #x80000000, HID2 #xE0000000 (LSQE, WPE, PSE)
;;;;   BATs   IBAT0, DBAT0 80000000h -> 0 (256 MiB, cached), DBAT1
;;;;          C0000000h -> 0 (256 MiB, cache-inhibited, guarded)
;;;;   low memory  0D15EA5Eh at 20 (booted by the boot ROM), MEM1's size at
;;;;          28, the console type at 2C (3: a retail console, the
;;;;          revision C Flipper's, pi.lisp), NTSC at CC, ARAM's size at D0,
;;;;          the bus's and the core's clocks at F8 and FC; rfi at 300, 800
;;;;          and C00 (the default DSI, FP unavailable and system call
;;;;          handlers)
;;;;   pc     the entry
;;;;
;;;; [DOLPHIN] gives the console type of a development kit (it notes games
;;;; that fail with the retail ID); this machine is a retail console.

(in-package :sys.gc)

(declaim (type u32 *dol-entry* *dol-ea*))
(defparameter *dol-entry* 0)
(defparameter *dol-ea* 0)              ; the file in staging memory

(defun dol-phys (a)
  "a DOL section's address in MEM1"
  (declare (type u32 a))
  (logand a #x3FFFFFFF))

(defun dol-section-ok (off addr size file-size)
  (declare (type u32 off addr size file-size))
  (or (= size 0)
      (and (<= (+ off size) file-size) (<= (+ (dol-phys addr) size) +mem1-size+))))

(defun dol-load (path-arg)
  "the DOL named by command-line argument PATH-ARG into MEM1 -> 0, or an error (said)"
  (declare (type u32 path-arg))
  (let* ((name (stage-alloc 4096)) (len (host-arg path-arg name 4000))
         (h (if (< len 0) -1 (host-file-open name len))))
    (declare (type s32 len h))
    (if (< h 0)
        (progn (say 0 "dol: cannot open the DOL") fmt-e-io)
        (let ((size (host-file-size h)))
          (declare (type s64 size))
          (cond ((or (< size #x100) (> size +mem1-size+))
                 (host-file-close h)
                 (say 0 "dol: a DOL of " (dec size) " bytes is outside 256 to " (udec +mem1-size+) " bytes")
                 fmt-e-format)
                (t (setq *dol-ea* (stage-alloc size))
                   (let ((n (host-file-read h 0 *dol-ea* size)))
                     (host-file-close h)
                     (if (< n size) fmt-e-io (dol-parse size)))))))))

;; the header's word at O of the DOL at D
(defmacro dol-word (o) `(mem-read 32 (+ d ,o)))

(defun dol-parse (size)
  "the DOL at *DOL-EA* (SIZE bytes) into MEM1 -> 0, or fmt-e-format (said)"
  (declare (type u32 size))
  (let ((d *dol-ea*) (bad 0))
    (declare (type u32 d) (type u8 bad))
    (progn
      (dotimes (i 18)
        (let ((off (dol-word (* 4 i))) (addr (dol-word (+ #x48 (* 4 i)))) (sz (dol-word (+ #x90 (* 4 i)))))
          (declare (type u32 off addr sz))
          (if (dol-section-ok off addr sz size)
              (dotimes (k sz) (mem-write 8 (+ (dol-phys addr) k) (mem-read 8 (+ d off k))))
              (progn
                (say 0 "dol: section " (udec i) " (offset " (hex off 8) ", address " (hex addr 8) ", "
                     (udec sz) " bytes) is outside the file or MEM1")
                (setq bad 1)))))
      (let ((bss (dol-word #xD8)) (bss-size (dol-word #xDC)))
        (declare (type u32 bss bss-size))
        (if (> (+ (dol-phys bss) bss-size) +mem1-size+)
            (progn (say 0 "dol: the BSS (" (hex bss 8) ", " (udec bss-size) " bytes) is outside MEM1")
                   (setq bad 1))
            (dotimes (k bss-size) (mem-write 8 (+ (dol-phys bss) k) 0))))
      (setq *dol-entry* (dol-word #xE0)))
    (if (= bad 1)
        fmt-e-format
        (progn (say 1 "dol: " (udec size) " bytes, entry " (hex *dol-entry* 8)) 0))))

(defun dol-boot ()
  "the CPU and low memory as the IPL leaves them, pc at the entry"
  (let ((cpu *cpu*))
    (setf (ppu-msr cpu) #x2032                            ; FP IR DR RI
          (aref (ppu-spr cpu) 1008) #x0011C464            ; HID0 (DCFI reads 0)
          (aref (ppu-spr cpu) 1009) #x80000000            ; HID1
          (aref (ppu-spr cpu) 920) #xE0000000             ; HID2: LSQE WPE PSE
          (aref (ppu-spr cpu) 528) #x80001FFF (aref (ppu-spr cpu) 529) #x00000002
          (aref (ppu-spr cpu) 536) #x80001FFF (aref (ppu-spr cpu) 537) #x00000002
          (aref (ppu-spr cpu) 538) #xC0001FFF (aref (ppu-spr cpu) 539) #x0000002A
          (ppu-pc cpu) *dol-entry* (ppu-npc cpu) *dol-entry*)
    (mem-write 32 #x20 #x0D15EA5E)
    (mem-write 32 #x28 +mem1-size+)
    (mem-write 32 #x2C 3)
    (mem-write 32 #xCC 0)
    (mem-write 32 #xD0 +aram-size+)
    (mem-write 32 #xF8 #x09A7EC80)                       ; 162 MHz
    (mem-write 32 #xFC #x1CF7C580)                       ; 486 MHz
    (mem-write 32 #x300 #x4C000064)                      ; rfi
    (mem-write 32 #x800 #x4C000064)
    (mem-write 32 #xC00 #x4C000064))
  nil)

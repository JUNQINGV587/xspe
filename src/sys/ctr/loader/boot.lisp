;;;; boot.lisp - the process as the kernel starts it: the configuration and shared pages, the main stack, the entry.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (ctr-boot path len): the image at the host path PATH loaded (cia.lisp),
;;;; then what the kernel gives a new process [SCARLETNX
;;;; src/3ds/runtime/process.c] (unverified against the console):
;;;;
;;;;   * the configuration page at #x1FF80000, read-only [3DBREW
;;;;     "Configuration Memory"]: the kernel's version (minor, major at 2, 3,
;;;;     and again at #x62, #x63), the update flag at #x14, the environment
;;;;     (#x16: 1 retail), the unit (#x10, #x64: 2), the firmware's version at
;;;;     #x68 (#x50 revision, #xF4 ...: the kernel's), the memory type
;;;;     (APPMEMTYPE: the system mode) at #x30, the regions' sizes at #x40
;;;;     (application), #x44 (system), #x48 (base);
;;;;   * the shared page at #x1FF81000, read-only [3DBREW "Configuration
;;;;     Memory", "Shared page"]: the date and time (two entries, at #x20 and
;;;;     #x40: milliseconds since 1900-01-01, the tick they were taken at, the
;;;;     tick rate as a double... kept as ScarletNX writes them), the running
;;;;     hardware (#x4: 1, product), the Wi-Fi level (#x66: 3), the 3D slider
;;;;     (#x80: 0.0), the LEDs (#x84...), the headset (#x86);
;;;;   * the main thread's stack, the ExHeader's size below #x10000000; the
;;;;     TLS slots' page; VRAM and DSP RAM mapped as the console has them.
;;;;
;;;; The date is fixed at 2000-01-01 00:00 at tick 0, so that a run is the
;;;; same each time; the guest's clock goes from there.
;;;;
;;;; The linear heap's base is the kernel version's: #x30000000 from 2.44
;;;; (#x22C), #x14000000 before [3DBREW "Memory layout"].

(in-package :sys.ctr)

;; milliseconds from 1900-01-01 to 2000-01-01: 36524 days
(defconstant +date-2000-ms+ (* 36524 86400000))

(defun page-ro (va) (declare (type u32 va)) (ctr-map va +page+ +ms-static+ +perm-r+))

(defun config-init ()
  (let ((v (if (= *kernel-version* 0) #x0234 *kernel-version*)) (a +config-page+))
    (declare (type u32 v a))
    (guest-zero a +page+)
    (wr8 (+ a 2) (logand v #xFF)) (wr8 (+ a 3) (ash v -8))
    (wr8 (+ a #x62) (logand v #xFF)) (wr8 (+ a #x63) (ash v -8))
    (wr8 (+ a #x10) 2) (wr8 (+ a #x64) 2)
    (wr8 (+ a #x14) 1) (wr8 (+ a #x16) 1)
    (wr8 (+ a #x18) #x50) (wr8 (+ a #x19) #xF4) (wr8 (+ a #x68) #x50) (wr8 (+ a #x69) #xF4)
    (wr32 (+ a #x30) *system-mode*)
    (wr32 (+ a #x40) *app-size*) (wr32 (+ a #x44) *sys-size*) (wr32 (+ a #x48) *base-size*)
    (page-ro a))
  nil)

(defun shared-time (at)
  "the shared page's date and time entry at AT, as of the tick now: the milliseconds since 1900, the tick
   they were taken at, the tick rate in Hz (an integer: libctru's osTimeRef_s.sysclock_hz, which its
   osGetTime divides the ticks since by) and no drift [SCARLETNX src/3ds/runtime/process.c]"
  (declare (type u32 at))
  (wr64 at (+ +date-2000-ms+ (floor *ticks* (floor +cpu-hz+ 1000))))
  (wr64 (+ at 8) *ticks*)
  (wr64 (+ at 16) +cpu-hz+)
  (wr64 (+ at 24) 0)
  nil)

(defun shared-init ()
  (let ((a +shared-page+))
    (guest-zero a +page+)
    (wr32 (+ a 4) 1)
    (shared-time (+ a #x20))
    (shared-time (+ a #x40))
    (wr8 (+ a #x66) 3) (wr8 (+ a #x67) 2) (wr8 (+ a #x85) #x17) (wr8 (+ a #x86) 1)
    (page-ro a))
  nil)

(defun ctr-boot (path len)
  "the program at the host path PATH (LEN bytes) loaded and its process made, the CPU at its entry -> FMT-OK
   or an error (said)"
  (declare (type u32 path len))
  (let ((r (ctr-load-image path len)))
    (when (= r fmt-ok)
      (say-title)
      (config-init)
      (shared-init)
      (ctr-map +vram-base+ +vram-size+ +ms-io+ (logior +perm-r+ +perm-w+))
      (ctr-map +dspram-base+ +dspram-size+ +ms-io+ (logior +perm-r+ +perm-w+))
      (ctr-map +tls-base+ (* +max-threads+ +tls-slot+) +ms-private+ (logior +perm-r+ +perm-w+))
      (guest-zero +tls-base+ (* +max-threads+ +tls-slot+))
      (let* ((stack (* +page+ (ceiling (max *stack-size* #x1000) +page+))) (bottom (- +stack-top+ stack)))
        (declare (type u32 stack bottom))
        (fc-alloc bottom stack 0)
        (ctr-map bottom stack +ms-private+ (logior +perm-r+ +perm-w+))
        (guest-zero bottom stack)
        (say 1 "ctr: title " (hex *title-id* 16) ", kernel " (hex *kernel-version* 4) ", system mode "
             (udec *system-mode*) ", main priority " (hex *main-prio* 2) ", stack " (hex stack 1)
             ", linear heap at " (hex *linear-base* 8))
        (ctr-start (aref *seg-addr* 0) +stack-top+)))
    r))

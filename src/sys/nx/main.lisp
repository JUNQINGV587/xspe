;;;; main.lisp - the Switch as a program: load a program, run its main thread until the first SVC.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Switch's part of the emulator binary of XSPE_MACHINE=nx; the command
;;;; line's shared options, the run loop and save states are the run
;;;; interface's (src/run/machine.lisp). IMAGE is an NRO (a name that ends
;;;; in .nro) or an ExeFS folder (main.npdm, rtld, main, subsdk*, sdk):
;;;; Horizon's loader (src/sys/horizon/loader) places and relocates it in the
;;;; wide space. The main thread starts at the first module's base, its
;;;; stack pointer at +CODE-BASE+ (the stack grows down below the code).
;;;;
;;;;   * In a build with the kernel (the services switch: the mle and hle
;;;;     modes, hle the default), the step
;;;;     that boots the kernel (horizon-boot, src/sys/horizon/kernel/boot.lisp)
;;;;     resets the kernel, IPC and the services, launches the file system
;;;;     (the temporary storage emptied, the RomFS of the game folder: the
;;;;     parent of the ExeFS folder, as the extraction leaves it; an NRO has
;;;;     none) and makes the main thread. The threads then run on the kernel
;;;;     until the process exits or a stop (said).
;;;;   * In a build with neither the kernel nor the hardware
;;;;     (-DXSPE_SERVICES=OFF), the main thread runs in the A64 interpreter
;;;;     until an SVC: there is no kernel, so the run ends there and says
;;;;     which (src/sys/nx/README.md, "Plan").
;;;;   * In an lle build (the devices and boot-direct switches), IMAGE is a payload for
;;;;     the BPMP (Hekate's, say), placed in IRAM with the T210 and the board
;;;;     at reset and the SD card's image from --sd (soc/boot.lisp), run by
;;;;     the BPMP (bpmp/bpmp.lisp) a frame of the display at a time, the DC's
;;;;     picture shown; no Horizon program is loaded.
;;;;
;;;; A save state does not hold the kernel's, IPC's and fs's state yet: a
;;;; build with the kernel refuses to load one.

(defpackage :sys.nx.main
  (:use :cl :core :lib :isa.a64 :sys.horizon :sys.nx :run))

(in-package :sys.nx.main)

(declaim (type u32 *opt-sd*))
(defparameter *opt-sd* arg-none)
(declaim (type u32 *opt-keys*))
(defparameter *opt-keys* arg-none)
(declaim (type u32 *opt-emmc*))
(defparameter *opt-emmc* arg-none)

(build-case
  (:boot-direct
   (define-machine-options "IMAGE: a payload for the BPMP (as RCM loads one: Hekate's, say)"
     (:path "--sd" *opt-sd* "FILE" "the SD card's backing image, raw or Android sparse (img2simg), in SDMMC1's slot; writes last the run")
     (:path "--emmc" *opt-emmc* "FILE|@SECTOR" "the eMMC in SDMMC4: an image laid out as an emuMMC (BOOT0, BOOT1, the user area; its writes refused), or @SECTOR: the SD card's image from that sector (an emuMMC there; writes as the card's)")
     (:path "--keys" *opt-keys* "FILE" "a keys file (name = hex): with tsec_key and tsec_root_key_0N the TSEC answers its keygen firmware (HLE, an open issue)")))
  (t (define-machine-options "IMAGE: a Switch program, an NRO or an ExeFS folder (main.npdm, main, subsdk*)")))

;; the save state: with the kernel, the thread machinery's too (sched's define-machine-state); sched is loaded
;; with the kernel only, so its macro is found when this expands, not named where a build without it reads it
(defmacro nx-define-state ()
  (if (build-has :services)
      `(,(find-symbol "DEFINE-MACHINE-STATE" "SCHED") :packages (:sys.horizon :sys.nx))
      `(define-state :packages (:sys.horizon :sys.nx))))

(nx-define-state)

;; the main thread's stack: below the code region
(defconstant +stack-top+ +code-base+)

(defun apply-options ()
  (setq *fmt-verbose* (min *opt-log* 3) *horizon-trace* (if (>= *opt-log* 4) 1 0))
  ;; the kernel's threads on host threads, unless the run is to be the same every time (--deterministic)
  (build-case (:services (horizon-threads *opt-deterministic*)) (t nil)))

(defun machine-deterministic-p ()
  "the kernel's threads on the deterministic scheduler: --deterministic, or a build without host threads"
  (build-case (:services (or (= *opt-deterministic* 1) (not (build-has :threads-host)))) (t t)))

(defun machine-size ()
  ;; boot-direct: the panel as the console shows it, 1280 x 720, at half its size
  (build-case (:boot-direct (+ 640 (* 65536 360))) (t (+ 1280 (* 65536 720)))))
(define-machine-counters :frames *nx-frames* :insns *nx-insns* :clock (build-case (:services (horizon-clock)) (t 0))
                         :loaded ((apply-options)))

(defun nro-name-p (p n)
  (declare (type u32 p n))
  (and (>= n 4) (= (mem-read 8 (+ p (- n 4))) 46)
       (= (upcase8 (mem-read 8 (+ p (- n 3)))) 78) (= (upcase8 (mem-read 8 (+ p (- n 2)))) 82)
       (= (upcase8 (mem-read 8 (+ p (- n 1)))) 79)))

(declaim (type u32 *game-dir-len*))
(defparameter *game-dir-len* 0)

(defun game-dir-len (p n)
  "the length of the game folder of the ExeFS folder named by the N bytes at
   flat P: its parent, \"/\" for a folder at the root. 0 when the name has no
   \"/\" (the caller gives \".\")"
  (declare (type u32 p n))
  (let ((k n))
    (declare (type u32 k))
    (loop while (and (> k 1) (= (mem-read 8 (+ p (- k 1))) 47)) do (setq k (- k 1)))
    (loop while (and (> k 0) (/= (mem-read 8 (+ p (- k 1))) 47)) do (setq k (- k 1)))
    (cond ((= k 0) 0)
          ((= k 1) 1)
          (t (- k 1)))))

(defun game-dir (p n nro)
  "the game folder of the program named by the N bytes at flat P (an NRO
   when NRO is 1): the parent of the ExeFS folder, as the extraction leaves
   it, \".\" for a name with no \"/\" -> its flat address; its length in
   *GAME-DIR-LEN*, 0 for an NRO (it has none)"
  (declare (type u32 p n nro))
  (setq *game-dir-len* (if (= nro 1) 0 (game-dir-len p n)))
  (if (and (= nro 0) (= *game-dir-len* 0))
      (let ((d (stage-alloc 1)))
        (setq *game-dir-len* (put-literal d "."))
        d)
      p))

(defun machine-boot-direct ()
  "the payload into IRAM, the T210 at reset (soc/boot.lisp): the wide space holds IRAM and DRAM at their
   physical addresses"
  (host-wmem-reserve +aspace-bits+)
  (stage-reset)
  (let* ((p (stage-alloc 4096)) (n (host-arg *opt-image* p 4096))
         (sd (stage-alloc 4096)) (sdn (if (= *opt-sd* arg-none) 0 (host-arg *opt-sd* sd 4096)))
         (ks (stage-alloc 4096)) (ksn (if (= *opt-keys* arg-none) 0 (host-arg *opt-keys* ks 4096)))
         (em (stage-alloc 4096)) (emn (if (= *opt-emmc* arg-none) 0 (host-arg *opt-emmc* em 4096))))
    (declare (type (signed-byte 32) n sdn ksn emn))
    (cond ((<= n 0) fmt-e-io)
          ((/= (nx-boot-direct p n sd (max sdn 0) ks (max ksn 0) em (max emn 0)) 0) fmt-e-io)
          (t (nx-cpu-direct-reset) fmt-ok))))

(defun machine-boot ()
  (apply-options)
  (build-case
    (:boot-direct (machine-boot-direct))
    (t (machine-boot-program))))

(defun machine-boot-program ()
  (host-wmem-reserve +aspace-bits+)
  (stage-reset)
  (let* ((p (stage-alloc 4096)) (n (host-arg *opt-image* p 4096)))
    (if (<= n 0)
        fmt-e-io
        (let* ((nro (if (nro-name-p p n) 1 0))
               (r (if (= nro 1) (program-load-nro p n) (program-load-exefs p n))))
          (declare (type u32 nro) (type (signed-byte 32) r))
          (when (= r fmt-ok)
            (say 0 "nx: " (udec *mod-count*) " modules from " (hex *program-entry* 10)
                 "; the program relocates itself, as on the console")
            (build-case
              ;; the step that boots the kernel
              (:services (let ((d (game-dir p n nro)))
                           (when (/= (horizon-boot *program-entry* d *game-dir-len* +stack-top+) 0)
                             (setq r fmt-e-unsupported))))
              (t (let ((cpu *nx-cpu*))
                   (setf (a64-pc cpu) *program-entry*
                         (aref (a64-x cpu) 31) +stack-top+)))))
          r))))

(defun machine-run (until)
  "with the kernel: its threads up to virtual time UNTIL or a million
   instructions; boot-direct: the BPMP for a frame of the display; else: the
   main thread until an exception, where the run ends"
  (declare (type u64 until) (ignorable until))
  (build-case
    (:services (let ((r (horizon-run until 1000000)))
                 (setq *nx-insns* (+ *nx-insns* *horizon-ran*))
                 (case r (0 +run-go+) (1 +run-exit+) (t +run-fault+))))
    (:boot-direct
     (let ((r (nx-run-direct *opt-insns*)))
       (setq *nx-insns* (nx-direct-insns) *nx-frames* (+ *nx-frames* 1))
       (case r (0 +run-go+) (1 +run-exit+) (t +run-fault+))))
    (t (machine-run-interp))))

(defun machine-run-interp ()
  "the main thread in the A64 interpreter until an exception: no kernel, so the run ends there"
  (let* ((cpu *nx-cpu*) (n (a64-run cpu 0 1000000)))
    (setq *nx-insns* (+ *nx-insns* n))
    (cond ((= (a64-exc cpu) 0) +run-go+)
          ((= (a64-exc cpu) +exc-syscall+)
           (let ((n (ldb (byte 16 5) (wmem-read 32 (ldb (byte +aspace-bits+ 0) (a64-pc cpu))))))
             (host-write-string "nx: svc #")
             (host-write-hex n 2)
             (host-write-string " ")
             (svc-say-name n)
             (say 0 " at " (hex (a64-pc cpu) 10) ": no kernel in this build"))
           +run-exit+)
          (t (say 0 "nx: exception " (udec (a64-exc cpu)) " at " (hex (a64-pc cpu) 10))
             +run-fault+))))

(defun machine-state-check (r)
  "a build with the kernel refuses a state (-4, run.lisp's +STATE-REFUSED+):
   it does not hold the kernel's, IPC's and fs's state"
  (declare (type (signed-byte 32) r))
  (build-case
    (:services (if (= r 0)
                   (progn (say 0 "nx: a save state does not hold the kernel's state yet: refused") -4)
                   r))
    (t r)))

(defun machine-status ()
  (say 0 "ok frame " (udec *nx-frames*) " insns " (udec *nx-insns*)))

(defun machine-summary (real-us)
  (declare (type u64 real-us) (ignorable real-us))
  (build-case (:boot-direct (nx-direct-summary)))
  (nvn-lookups-say)                                     ; at --log 4, when no frame was shown
  (say 0 "run: instructions " (udec *nx-insns*) ", frames " (udec *nx-frames*)))

(define-machine-entry)

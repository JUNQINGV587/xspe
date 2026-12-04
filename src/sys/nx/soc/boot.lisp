;;;; boot.lisp - the boot-direct start of the Switch (mle): a payload placed where the boot ROM's RCM leaves it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; In a build with the boot-direct switch (mle) the emulator runs no boot
;;;; ROM: IMAGE is a payload (Hekate's, say: a flat binary for the BPMP, an
;;;; ARM7TDMI), placed in IRAM at 4001_0000h as the boot ROM's RCM mode
;;;; places a payload ([HEKATE] bdk/memory_map.h: IPL_LOAD_ADDR; its link
;;;; script starts there), with the SoC and the board at reset (SOC-RESET)
;;;; and the SD card's image from --sd. The payload is at most the IRAM
;;;; above it (192 KiB).
;;;;
;;;; The BPMP does not run yet: src/isa/a32 has the arm7tdmi model and the
;;;; a32-bus switch (a machine's map under the a32 loads and stores), but
;;;; the nx machine has a32 as no guest and puts no bus under it (SOC-READ,
;;;; SOC-WRITE). NX-RUN-DIRECT says so and ends the run, once the payload
;;;; is placed. The devices are tested without a CPU
;;;; (tests/dev, tests/sys/nx), driven as Hekate's drivers drive them.

(in-package :sys.nx.soc)

(defconstant +payload+ #x40010000)

(defun nx-boot-direct (p n sd sdn)
  "the payload named by the N bytes at flat P into IRAM at 4001_0000h, the SoC at reset, the SD card's image
   named by the SDN bytes at flat SD (none when SDN is 0) -> 0, or -1 (said) when the payload cannot be read"
  (declare (type u32 p n sd sdn))
  (soc-reset)
  (when (and (> sdn 0) (= (soc-insert-sd sd sdn) 0))
    (say 0 "nx: the SD card's image cannot be opened: no card in the slot"))
  (let ((h (host-file-open p n)))
    (if (< h 0)
        (progn (say 0 "nx: the payload cannot be opened") -1)
        (let* ((size (host-file-size h)) (room (- (+ +iram+ +iram-size+) +payload+)))
          (if (or (<= size 0) (> size room))
              (progn (say 0 "nx: a payload is 1 to " (udec room) " bytes; this one is " (udec size))
                     (host-file-close h) -1)
              (let ((buf (stage-alloc room)))
                (host-file-read h 0 buf size)
                (host-file-close h)
                (dev-dma-from-flat +payload+ buf size)
                (if (sd-present-p (sdhci-card *sdmmc1*))
                    (say 0 "nx: payload of " (udec size) " bytes at " (hex +payload+ 8) ", T210 at reset, SD card in")
                    (say 0 "nx: payload of " (udec size) " bytes at " (hex +payload+ 8) ", T210 at reset, no SD card"))
                0))))))

(defun nx-run-direct ()
  "the BPMP from the payload: not yet (the header's reasons) -> 1, the run ends"
  (say 0 "nx: the BPMP cannot run the payload yet: the nx machine has no a32 guest (the arm7tdmi model) "
       "with the soc's bus under it")
  1)

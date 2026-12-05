;;;; boot.lisp - the boot-direct start of the Switch (lle): a payload placed where the boot ROM's RCM leaves it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; In a build with the boot-direct switch (lle) the emulator runs no boot
;;;; ROM: IMAGE is a payload (Hekate's, say: a flat binary for the BPMP, an
;;;; ARM7TDMI), placed in IRAM at 4001_0000h as the boot ROM's RCM mode
;;;; places a payload ([HEKATE] bdk/memory_map.h: IPL_LOAD_ADDR; its link
;;;; script starts there), with the SoC and the board at reset (SOC-RESET)
;;;; and the SD card's image from --sd. The payload is at most the IRAM
;;;; above it (192 KiB).
;;;;
;;;; The BPMP runs it (src/sys/nx/bpmp, an ARM7TDMI on this bus).

(in-package :sys.nx.soc)

(defconstant +payload+ #x40010000)

(defun nx-emmc (em emn)
  "the eMMC as the EMN bytes at flat EM name it: @SECTOR (decimal, or hex after 0x) a window of the SD card's
   image, else a file"
  (declare (type u32 em emn))
  (if (and (> emn 1) (= (mem-read 8 em) 64))
      (let* ((base (if (and (> emn 3) (= (mem-read 8 (+ em 1)) 48) (= (logior (mem-read 8 (+ em 2)) 32) 120)) 16 10))
             (v 0) (ok 1))
        (declare (type u64 v) (type u32 ok base))
        (loop for i from (if (= base 16) 3 1) below emn do
          (let* ((ch (logior (mem-read 8 (+ em i)) 32))
                 (d (cond ((and (>= ch 48) (<= ch 57)) (- ch 48)) ((and (= base 16) (>= ch 97) (<= ch 102)) (- ch 87)) (t 99))))
            (if (= d 99) (setq ok 0) (setq v (+ (* v base) d)))))
        (if (and (= ok 1) (= (soc-share-emmc v) 1))
            (say 0 "nx: the eMMC is the SD card's image from sector " (hex v 8))
            (say 0 "nx: --emmc @SECTOR: not a sector of the SD card's image: no eMMC")))
      (if (= (soc-insert-emmc em emn) 1)
          (say 0 "nx: the eMMC's image opened (its writes refused)")
          (say 0 "nx: the eMMC's image cannot be opened: no eMMC")))
  nil)

(defun nx-boot-direct (p n sd sdn keys keysn em emn)
  "the payload named by the N bytes at flat P into IRAM at 4001_0000h, the SoC at reset, the SD card's image
   named by the SDN bytes at flat SD (none when SDN is 0), the eMMC as the EMN bytes at EM give it (NX-EMMC;
   none when 0), the keys file named by the KEYSN bytes at KEYS (none when 0: NX-LOAD-KEYS) -> 0, or -1 (said)
   when the payload cannot be read"
  (declare (type u32 p n sd sdn keys keysn em emn))
  (soc-reset)
  (when (and (> sdn 0) (= (soc-insert-sd sd sdn) 0))
    (say 0 "nx: the SD card's image cannot be opened: no card in the slot"))
  (when (> emn 0) (nx-emmc em emn))
  (when (> keysn 0) (nx-load-keys keys keysn))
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

;;; ---- keys: what a TSEC keygen firmware would leave (an HLE answer, an open issue) ---------------

(defmacro bytes-at-p (ea str)
  "the bytes of STR (ASCII, known when compiled) at flat EA"
  `(and ,@(loop for ch across str for i from 0 collect `(= (mem-read 8 (+ ,ea ,i)) ,(char-code ch)))))

(defun hex-digit (c)
  "the value of hex digit C, 16 when it is none"
  (declare (type u32 c))
  (cond ((and (>= c 48) (<= c 57)) (- c 48))
        ((and (>= c 97) (<= c 102)) (- c 87))
        ((and (>= c 65) (<= c 70)) (- c 55))
        (t 16)))

(defun keys-value (ea end k)
  "the 16-byte key after the name at EA (spaces, =, 32 hex digits) into *TSEC-KEYS* words K..K+3 -> 1, 0 when
   the line has no such key"
  (declare (type u32 ea end k))
  (let ((p ea) (ok 1))
    (loop while (and (< p end) (or (= (mem-read 8 p) 32) (= (mem-read 8 p) 61) (= (mem-read 8 p) 9))) do (setq p (+ p 1)))
    (if (> (+ p 32) end)
        0
        (progn
          (dotimes (i 4)
            (let ((w 0))
              (dotimes (j 4)
                (let ((hi (hex-digit (mem-read 8 (+ p (* 8 i) (* 2 j))))) (lo (hex-digit (mem-read 8 (+ p (* 8 i) (* 2 j) 1)))))
                  (when (or (= hi 16) (= lo 16)) (setq ok 0))
                  (setq w (logior w (ash (logior (ash (logand hi 15) 4) (logand lo 15)) (* 8 j))))))
              (setf (aref *tsec-keys* (+ k i)) (wrap 32 w))))
          ok))))

(defun name-end-p (ea)
  "a key's name ends at EA: a space, a tab or ="
  (declare (type u32 ea))
  (let ((c (mem-read 8 ea))) (or (= c 32) (= c 9) (= c 61))))

(defun nx-load-keys (path len)
  "the TSEC key and TSEC root key from the keys file named by the LEN bytes at flat PATH (lines name = hex,
   as Lockpick_RCM writes them: tsec_key, and the newest of tsec_root_key_02, _01, _00) -> 1 when both are
   there; the TSEC then answers STARTCPU (HLE, an open issue: dev/tegra/tsec.lisp). A secure_boot_key line
   gives key slot 14 (SOC-SBK), zeros without one"
  (declare (type u32 path len))
  (let ((h (host-file-open path len)))
    (if (< h 0)
        (progn (say 0 "nx: the keys file cannot be opened") 0)
        (let* ((size (min (host-file-size h) 65536)) (buf (stage-alloc 65600)) (end (+ buf size))
               (tsec 0) (root 0) (sbk 0) (p buf))
          (host-file-read h 0 buf size)
          (host-file-close h)
          (loop while (< p end) do
            (cond ((and (bytes-at-p p "secure_boot_key") (name-end-p (+ p 15)))
                   (setq sbk (keys-value (+ p 15) end 8)))
                  ((and (bytes-at-p p "tsec_key") (name-end-p (+ p 8)))
                   (setq tsec (keys-value (+ p 8) end 0)))
                  ((and (< root 3) (bytes-at-p p "tsec_root_key_02") (name-end-p (+ p 16)))
                   (when (= (keys-value (+ p 16) end 4) 1) (setq root 3)))
                  ((and (< root 2) (bytes-at-p p "tsec_root_key_01") (name-end-p (+ p 16)))
                   (when (= (keys-value (+ p 16) end 4) 1) (setq root 2)))
                  ((and (< root 1) (bytes-at-p p "tsec_root_key_00") (name-end-p (+ p 16)))
                   (when (= (keys-value (+ p 16) end 4) 1) (setq root 1))))
            ;; the next line
            (loop while (and (< p end) (/= (mem-read 8 p) 10)) do (setq p (+ p 1)))
            (setq p (+ p 1)))
          (unless (= sbk 1) (dotimes (i 4) (setf (aref *tsec-keys* (+ 8 i)) 0)))
          (soc-sbk)
          (if (= sbk 1)
              (say 0 "nx: keys: the SBK from secure_boot_key in key slot 14")
              (say 0 "nx: keys: no secure_boot_key: key slot 14 (the SBK) zeros, a console of its own"))
          (if (and (= tsec 1) (> root 0))
              (progn (setf (ttsec-answer *tsec*) 1)
                     (say 0 "nx: keys: the TSEC answers its keygen firmware (HLE, an open issue), root key "
                          (udec (- root 1)))
                     1)
              (progn (say 0 "nx: keys: no tsec_key and tsec_root_key_0N in the file: the TSEC stays refused") 0))))))

;;;; hosts.lisp - the PS3 loader's host interfaces: the keys the user supplies.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Host files, the console and the command line are src/lib/hosts.lisp's.
;;;; The references below keep the keys in memory (tests set them); a
;;;; resolute reads the user's files (unix: unix.c).

(in-package :sys.ps3.loader)

(defvar *ref-disc-key* nil "Reference only: the disc key, 16 octets, or NIL")
(defvar *ref-licenses* (make-hash-table :test 'equal)
  "Reference only: content id -> (kind . 16 octets), kind 1 a .rap, 2 a klicensee")

;;; ---- keys the user supplies ------------------------------------------------------------

;; the 16-byte disc key of the image being booted (a Redump .dkey, say) at
;; EA -> 0, or -1 when the user gave none
(defhost host-disc-key ((ea u32)) s32
  (if (null *ref-disc-key*)
      -1
      (progn (dotimes (i 16) (mem-write 8 (+ ea i) (elt *ref-disc-key* i))) 0)))

;; the user's license of NPDRM content: CID is the 0x30-byte content id
;; (NUL padded); the 16 key bytes go to EA -> 1 for the contents of the
;; .rap file, 2 for a klicensee the host derived itself (from act.dat and
;; the console's IDPS, say), -1 when there is no license
(defhost host-npdrm-license ((cid u32) (ea u32)) s32
  (let* ((name (string-right-trim (list (code-char 0)) (ref-host-string cid 48)))
         (lic (gethash name *ref-licenses*)))
    (if (null lic)
        -1
        (progn (dotimes (i 16) (mem-write 8 (+ ea i) (elt (cdr lic) i)))
               (car lic)))))

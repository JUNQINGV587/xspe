;;;; util.lisp - the loader's status codes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 0 is success, every failure a negative code: those of the file formats
;;;; (src/lib/util.lisp), under the loader's names. The log (SAY), the
;;;; staging area and the guest byte helpers are src/lib/util.lisp's.

(in-package :sys.ps3.loader)

(defconstant ldr-ok fmt-ok)
(defconstant ldr-e-io fmt-e-io)                   ; a host file is missing or unreadable
(defconstant ldr-e-format fmt-e-format)           ; not the format expected / malformed
(defconstant ldr-e-nokey fmt-e-nokey)             ; no key: unknown revision, no license, no disc key
(defconstant ldr-e-decrypt fmt-e-decrypt)         ; decryption gave garbage (wrong key)
(defconstant ldr-e-inflate fmt-e-inflate)         ; a zlib stream is corrupt
(defconstant ldr-e-space fmt-e-space)             ; the staging area or a table is full
(defconstant ldr-e-unsupported fmt-e-unsupported) ; a valid file this loader cannot handle yet
(defconstant ldr-e-notfound fmt-e-notfound)       ; no such file in the disc image

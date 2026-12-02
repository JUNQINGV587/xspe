;;;; params.lisp - the PS5's build-time parameters of the Orbis family's shared area.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; src/sys/orbis is shared by the PS4 and the PS5; what differs is a
;;;; constant of the machine's params.lisp (XSPE_ORBIS_PARAMS), never a
;;;; run-time test (docs/design.md, "Zero cost"). The names are those of
;;;; src/sys/ps4/params.lisp.
;;;;
;;;; The SELF magics: the PS5 loads SELFs with either of two, read as the
;;;; first word big-endian (as the PS4's): #x5414F5EE (bytes 54 14 F5 EE)
;;;; and the PS4's #x4F153D1D (bytes 4F 15 3D 1D: PS4 executables, which
;;;; the PS5 runs, and fake-signed ones). [ANYPS5] tools/unwrap_self.py
;;;; accepts both (SELF_MAGIC_KERNEL = 0xEEF51454 and SELF_MAGIC
;;;; = 0x1D3D154F, little-endian) and reads the header and segment records
;;;; that follow alike. *SELF-MAGICS* lists them, a build-time list that
;;;; src/sys/orbis/self.lisp's SELF-MAGIC-P expands into one comparison
;;;; each. The version byte after the magic: 0, as the PS4's, unverified.
;;;;
;;;; The address layout is the PS4's in the core's flat 4 GiB
;;;; (src/core/mem.lisp): the console's own layouts differ, but nothing a
;;;; program can rely on does; see src/sys/ps4/params.lisp for the map.

(in-package :sys.orbis)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *self-magics* '(#x5414F5EE #x4F153D1D)
    "the SELF magics the PS5 loads, as the first word read big-endian"))
(defconstant +self-version+ 0)

(defconstant +thunk-base+ #x00010000)
(defconstant +thunk-size+ #x00100000)
(defconstant +module-base+ #x00400000)
(defconstant +module-end+ #x60000000)
(defconstant +kmem-base+ #x80000000)
(defconstant +kmem-end+ #xE0000000)
(defconstant +stack-base+ #xE0000000)
(defconstant +stack-end+ #xF0000000)
(defconstant +tcb-base+ #xF0000000)
(defconstant +tcb-end+ #xFFF00000)
(defconstant +kdata-base+ #xFFF00000)
(defconstant +kdata-end+ #xFFFFF000)
;; the staging area's size: module files read from the host land there
;; (src/sys/orbis/module.lisp), as on the PS4 (src/sys/ps4/params.lisp)
(defconstant +stage-limit+ #x02000000)

;; the direct memory the kernel reports: the share of the console's that
;; the kernel's range of the flat space holds, as on the PS4
(defconstant +direct-memory-size+ #x50000000)

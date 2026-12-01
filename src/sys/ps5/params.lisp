;;;; params.lisp - the PS5's build-time parameters of the Orbis family's shared area.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; src/sys/orbis is shared by the PS4 and the PS5; what differs is a
;;;; constant of the machine's params.lisp (XSPE_ORBIS_PARAMS), never a
;;;; run-time test (docs/design.md, "Zero cost"). The names are those of
;;;; src/sys/ps4/params.lisp.
;;;;
;;;; The SELF magic: [ANYPS5] tools/unwrap_self.py accepts two, read as
;;;; little-endian words: #x1D3D154F (bytes 4F 15 3D 1D, the PS4's, also
;;;; what fake-signed executables carry) and #xEEF51454 (bytes 54 14 F5
;;;; EE), and reads the header and segment records that follow alike. The
;;;; PS5's constant is the second, as the first word read big-endian (as
;;;; the PS4's is). The shared loader takes one magic per machine so far:
;;;; a PS5 build that also loads the PS4 magic (PS4 executables, fake-signed
;;;; ones) needs a second constant there (src/sys/ps5/README.md, a decision
;;;; to confirm). The version byte after it: 0, as the PS4's, unverified.
;;;;
;;;; The address layout is the PS4's in the core's flat 4 GiB
;;;; (src/core/mem.lisp): the console's own layouts differ, but nothing a
;;;; program can rely on does; see src/sys/ps4/params.lisp for the map.

(in-package :sys.orbis)

(defconstant +self-magic+ #x5414F5EE)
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

;; the direct memory the kernel reports: the share of the console's that
;; the kernel's range of the flat space holds, as on the PS4
(defconstant +direct-memory-size+ #x50000000)

;;;; model.lisp - which console this area is built for: the Game Boy here; a machine on it sets its own.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A machine built on src/sys/gb (XSPE_MACHINE_BASE) gives its own model file
;;;; in XSPE_GB_MODEL, loaded right after the package (the Color's:
;;;; src/sys/gbc/model.lisp). +GB-COLOR+ 1 is the Color's hardware, whatever
;;;; mode it runs a cartridge in; *CGB* (sched.lisp) is its own mode.
(in-package :sys.gb)

(defconstant +gb-color+ 0)              ; 0 the Game Boy, 1 the Game Boy Color

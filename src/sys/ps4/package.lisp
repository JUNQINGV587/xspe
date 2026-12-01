;;;; package.lisp - the SYS.PS4 package: the PlayStation 4 machine.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PS4's own parts (src/sys/ps4/README.md), on top of the Orbis
;;;; family's shared area (SYS.ORBIS): its libraries (video out, Gnm), its
;;;; GPU's command processor glue, the run loop.

(defpackage :sys.ps4
  (:use :cl :core :lib :sys.orbis)
  (:export))

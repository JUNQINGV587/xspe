;;;; package.lisp - the SYS.XBOX.KERNEL package: xboxkrnl.exe's exports, answered by xspe.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Xbox's kernel as the program sees it (src/sys/xbox/kernel/README.md):
;;;; its exports by ordinal (gen/exports.lisp, from [NXDK]), each function a
;;;; trap of the machine (sys/xbox/cpu.lisp) that a body here answers
;;;; (abi.lisp, DEFKERNEL), each datum a place in the kernel's part of RAM
;;;; (data.lisp). A service area (docs/design.md, "HLE, MLE and LLE"): in the
;;;; build in mle; the machine does not depend on it.

(defpackage :sys.xbox.kernel
  (:use :cl :core :lib :isa.i386 :sys.xbox))

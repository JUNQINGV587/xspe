;;;; params.lisp - Windows x64's build-time parameters of the shared x86-64 area (src/sys/x64).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The guest's calling convention is Microsoft's x64 one ([MSX64ABI],
;;;; src/core/hook.lisp's :win64). The thunks are 2 MiB from #x10000, 16
;;;; bytes each: one for each function of the virtual DLLs (+HLE-MAX+), then
;;;; the unknown imports' (src/sys/x64/pe.lisp), the exit and return thunks
;;;; the last two. The images go from +IMAGE-BASE+ to +IMAGE-END+, 256
;;;; modules at most; the loader's names from +KDATA-BASE+ (nt/layout.lisp
;;;; has the whole map). No API-set prefixes: the virtual DLLs' API-set map
;;;; (dll/apisetschema.lisp) resolves a name (nt/dlls.lisp's DLL-HASH).

(in-package :sys.x64)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *x64-abi* :win64 "the guest's calling convention, a constant of the build")
  (defparameter *api-sets* nil "no prefixes: the API-set map"))

(defconstant +thunk-base+ #x00010000)
(defconstant +thunk-size+ #x00200000)
(defconstant +image-base+ #x00400000)
(defconstant +image-end+ #x10000000)
(defconstant +kdata-base+ #x14800000)
(defconstant +max-modules+ 256)
;; the loader's use of the staging area (src/lib/util.lisp, at 60000000h): the bytes of the largest file it reads at
;; once (a PE image, apisetschema.dll), as the PS4's and the PS5's +stage-limit+; the rest of the area is the
;; process's regions (a Unity player's UnityPlayer.dll is 31 MB)
(defconstant +stage-limit+ #x04000000)
(defconstant +hle-max+ #x18000)

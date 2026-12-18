;;;; params.lisp - the Xbox Series X|S's build-time parameters of the shared x86-64 area (src/sys/x64).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The guest's calling convention is Microsoft's x64 one ([MSX64ABI],
;;;; src/core/hook.lisp's :win64); the HLE thunks are 1 MiB from #x10000,
;;;; 16 bytes each, below the images (layout.lisp has the whole map); the
;;;; loader's (src/sys/x64/pe.lisp): the images' range, its data, 16
;;;; modules, 8192 HLE functions, and the API-set prefixes.

(in-package :sys.x64)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *x64-abi* :win64 "the guest's calling convention, a constant of the build")
  ;; the API-set prefixes and their host DLLs, in the order they are tried ([BLACKWALL] pe_mapper.cpp);
  ;; api-ms-win-mm- is winmm.dll, the DLL Microsoft's timeGetTime page names [MSTIMEAPI] *(an inference)*
  (defparameter *api-sets*
    '(("api-ms-win-crt-" "ucrtbase.dll") ("api-ms-win-core-com-" "combase.dll")
      ("api-ms-win-core-winrt-" "combase.dll") ("api-ms-win-security-" "advapi32.dll")
      ("api-ms-win-core-registry-" "advapi32.dll") ("api-ms-win-core-psm-appnotify-" "twinapi.appcore.dll")
      ("ext-ms-win-rtcore-ntuser-" "user32.dll") ("api-ms-win-core-rtlsupport-" "ntdll.dll")
      ("api-ms-win-core-synch-l1-2-" "kernelbase.dll") ("api-ms-win-core-" "kernel32.dll")
      ("ext-ms-win-core-" "kernel32.dll") ("api-ms-win-mm-" "winmm.dll"))))

(defconstant +thunk-base+ #x00010000)
(defconstant +thunk-size+ #x00100000)
(defconstant +image-base+ #x00400000)
(defconstant +image-end+ #x20000000)
(defconstant +kdata-base+ #x22100000)
(defconstant +max-modules+ 16)
;; the loader's use of the staging area (src/lib/util.lisp): all of it
(defconstant +stage-limit+ stage-size)
(defconstant +hle-max+ 8192)

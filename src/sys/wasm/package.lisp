;;;; package.lisp - the SYS.WASM package: WebAssembly modules as a machine runs them, their store and their links.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.wasm
  (:use :cl :core :lib)
  (:export
    ;; the store, the registry of module names, instantiation (link.lisp)
    #:wasm-store-reset #:wasm-register #:wasm-instantiate #:wasm-export-index
    #:wasm-func-addr #:wasm-table-addr #:wasm-mem-addr #:wasm-global-addr
    #:*wl-why* #:*wl-arg* #:*wl-ninst* #:*wl-nfunc* #:*wl-ntable* #:*wl-nmem* #:*wl-nglobal* #:*wl-nspace*
    #:*wl-f-inst* #:*wl-g-val*
    #:+wl-ok+ #:+wl-format+ #:+wl-no-module+ #:+wl-no-export+ #:+wl-kind+ #:+wl-type+ #:+wl-full+))

;;;; package.lisp - the SYS.WASM package: WebAssembly modules as a machine runs them, their store and their links.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.wasm
  (:use :cl :core :lib :isa.wasm)
  (:export
    ;; the store, the registry of module names, instantiation (link.lisp)
    #:wasm-store-reset #:wasm-register #:wasm-instantiate #:wasm-export-index
    #:wasm-func-addr #:wasm-table-addr #:wasm-mem-addr #:wasm-global-addr
    #:*wl-why* #:*wl-arg* #:*wl-ninst* #:*wl-nfunc* #:*wl-ntable* #:*wl-nmem* #:*wl-nglobal* #:*wl-nspace*
    #:*wl-f-inst* #:*wl-g-val*
    #:+wl-ok+ #:+wl-format+ #:+wl-no-module+ #:+wl-no-export+ #:+wl-kind+ #:+wl-type+ #:+wl-full+
    #:+wl-table-room+ #:+wl-mem-room+ #:+wl-elem-bounds+ #:+wl-data-bounds+ #:+wl-page+
    ;; the memories' bytes, the tables' elements, their rooms (link.lisp)
    #:wasm-mem-grow #:*wl-mem-cap* #:*wl-table-cap* #:*wl-mem-region* #:*wl-mem-region-end* #:*wl-mem-high*
    #:*wl-m-base* #:*wl-m-pages* #:*wl-m-room* #:*wl-t-base* #:*wl-t-size* #:*wl-elems*
    ;; running the store's functions (run.lisp)
    #:wasm-call #:wasm-call-export #:wasm-run-start #:wasm-call-begin #:wasm-call-resume #:*wr-ran*
    #:*wr-fuel* #:*wr-args* #:*wr-results* #:*wr-nresults*
    #:*wr-trap* #:*wr-exit-code* #:*wr-arg* #:*wr-cpu*
    #:+wr-done+ #:+wr-trap+ #:+wr-exit+ #:+wr-fuel+ #:+wr-bad-call+ #:+wr-type-mismatch+ #:+wr-more+
    ;; the host's WASI functions (wasi.lisp)
    #:wasm-func-arity #:wasm-func-value-type
    #:wasi-instantiate #:wasi-set-args #:wasi-set-input))

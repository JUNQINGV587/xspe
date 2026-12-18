;;;; package.lisp - WebAssembly instruction set.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.wasm
  (:use :cl :core)
  (:export #:wasm #:make-wasm #:wasm-assemble #:wasm-read #:wasm-decode #:wasm-execute
           #:wasm-run #:wasm-sp #:wasm-stack #:wasm-exc #:wasm-pc #:wasm-locals #:wasm-globals
           ;; a runner's (src/sys/wasm/run.lisp): the fetch and the state it sets up
           #:wasm-fetch #:*wasm-at* #:*wasm-bad* #:wasm-fetch-leb #:wasm-npc #:wasm-imm #:wasm-index #:wasm-target
           #:wasm-taken #:wasm-mem-base #:wasm-pages #:wasm-limit #:wasm-table #:wasm-size #:wasm-elem-size
           #:wasm-data-size))

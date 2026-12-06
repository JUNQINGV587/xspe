;;;; sgxbuild.lisp - a build model whose GPU host is the SGX (the gpu-sgx switch), for the tests of the host role.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded right after core, as a build's gen/build.lisp is: the USSE's memory is then the SGX's
;;;; device memory (src/isa/usse/state.lisp, USSE-MEM-BUS).

(in-package :core)

(defmodel build :family build :role :build :machine :ps1 :mode :hle :modes (:hle) :host-map :flat
  :features (:gpu-sgx))

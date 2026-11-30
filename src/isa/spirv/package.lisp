;;;; package.lisp - the LPS3.SPIRV package: host target SPIR-V: encodings, semantics, module builder.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lps3.spirv
  (:use :cl :lps3)
  (:export
    #:defspv #:spv-eval #:spv-sem-lambda #:spv-module #:spv-op #:spv-op-in #:spv-open #:spv-close
    #:spv-finish))

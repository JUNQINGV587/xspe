;;;; package.lisp - the ISA.R700 package: the shader ISA of AMD's R700 family (TeraScale), the Wii U's GPU's.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.r700
  (:use :cl :core)
  (:export
    ;; the formats and their enumerations (defr700.lisp, gen/enc.lisp)
    #:defr7format #:defr7enum #:r700-formats #:r700-enums #:find-r700-format #:r700-field #:r700-opcodes
    #:r7f-name #:r7f-fields #:r7e-format #:r7e-fields #:r7e-value #:r7e-name #:r7e-desc
    #:r7o-name #:r7o-format #:r7o-field #:r7o-value #:r7o-index
    ;; the decoders (decode.lisp)
    #:r700-cf-kind #:r700-cf-op #:r700-alu-op #:r700-alu-op3-p #:r700-fetch-op #:r700-say-op))

;;;; fmtjudge-end.lisp - the counts of tests/isa/adreno/fmtjudge.lisp, after Mesa's table's forms.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "model ~(~A~): ~D rows of Mesa's table, ~D uses judged (~D plain, ~D of them channel by channel, ~D codecs), ~
           ~D disagree; ~D colour targets of tiled memory only, ~D depth and stencil rows kept as planes; uses of formats ~
           not described:~{ ~A ~D~}~%"
        (adreno-model) (getf *fj* :rows) (getf *fj* :uses) (getf *fj* :plain) (getf *fj* :channels) (getf *fj* :codec)
        (getf *fj* :bad) (getf *fj* :tiled) (getf *fj* :planes)
        (loop for (n . c) in (sort (copy-list *fj-none*) #'string< :key #'car) append (list n c)))

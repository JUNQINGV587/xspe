;; the PowerPC model mechanism: the build's model (cell) and what
;; ppc-model-case and ppc-model-feature-case expand to for it and for others
(in-package :isa.ppc)

(format t "model ~(~A~): features~{ ~(~A~)~}, line ~D, reservation ~D, timebase ~D Hz~%"
        *ppc-model* (getf *ppc-model-props* :features) (ppc-model-value :cache-line)
        (ppc-model-value :reservation) (ppc-model-value :timebase-hz))

(defun show (form) (let ((*print-pretty* nil)) (format t "~S~%" (macroexpand-1 form))))

(show '(ppc-model-case (:cell 1) (t 2)))
(show '(ppc-model-case ((:gekko :broadway) 1) (t 2)))
(show '(ppc-model-case ((:gekko :broadway) 1)))
(show '(ppc-model-feature-case (:estimate-tables 1) (t 2)))
(show '(ppc-model-feature-case (:paired-singles 1) (t 2)))

;; another model, as a Wii build would have it: the same forms, other branches
(let ((*ppc-model* :broadway) (*ppc-model-props* '(:features (:paired-singles) :cache-line 32)))
  (show '(ppc-model-case (:cell 1) ((:gekko :broadway) 3) (t 2)))
  (show '(ppc-model-feature-case (:estimate-tables 1) (t 2)))
  (show '(ppc-model-feature-case (:paired-singles 1) (t 2)))
  (show '(ppc-model-value :cache-line)))

;; the Cell's own instructions are there, as the cell model has them
(format t "lvlx ~A, fres ~A~%" (if (find-insn 'ppu 'lvlx) "defined" "absent")
        (if (find-insn 'ppu 'fres) "defined" "absent"))

;;;; tables.lisp - the genxml tables on the model's generation: counts, headers read back, registers, packed dwords.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 1. How many enums, structs, commands and registers the generation has, and the fields kept past an
;;;;    element's length (:outside).
;;;; 2. Every command's header (its defaults) read back by its opcode on each engine it runs on, as Mesa's
;;;;    decoder reads one (i915-cmd-of); the headers that name more than one command on an engine.
;;;; 3. The headers and lengths of the commands a submission takes, every register's MMIO offset.
;;;; 4. The run-time macros: a dword packed with constants and with a form, a field read, an enum value.

(in-package :isa.i915)

(format t "model ~(~A~): gen ~D, the ~A encoding, device 8086:~4,'0X~%" (i915-model) (i915-gen) (i915-encoding)
        (model-prop (i915-model) :device-id))

;;; 1. counts

(defun count-outside (items)
  (let ((n 0))
    (dolist (i items n)
      (cond ((eq (first i) :group)
             (multiple-value-bind (plist sub) (i915-split-options (cddddr i))
               (when (getf plist :outside) (incf n))
               (incf n (count-outside sub))))
            ((getf (cddddr i) :outside) (incf n))))))

(dolist (k '(:enum :struct :cmd :reg))
  (let ((forms (i915-forms-on k)))
    (format t "~(~A~): ~D forms~:[~;, ~:*~D fields or groups past the length~]~%" k (length forms)
            (let ((n (reduce #'+ (mapcar (lambda (f) (if (eq k :enum) 0 (count-outside (cddr f)))) forms))))
              (and (> n 0) n)))))

;;; 2. every header read back on its engines

(dolist (e '("render" "compute" "video" "blitter"))
  (let ((cmds (remove-if-not (lambda (c) (member e (i915-cmd-engines c) :test #'string=)) (i915-forms-on :cmd)))
        (shared nil) (unread nil))
    (dolist (c cmds)
      (let ((hits (i915-cmd-of (i915-pack-dword c 0 nil) e)))
        (unless (member (first c) hits :test #'string=) (push (first c) unread))
        (when (and (cdr hits) (not (member hits shared :test #'equal))) (push hits shared))))
    (format t "~A: ~D commands, ~D read back by their header~%" e (length cmds) (- (length cmds) (length unread)))
    (when unread (format t "  not read back:~{ ~A~}~%" (reverse unread)))
    (dolist (s (reverse shared)) (format t "  one header:~{ ~A~}~%" s))))

;;; 3. the commands a submission takes, the registers

(dolist (name '("MI_NOOP" "MI_BATCH_BUFFER_START" "MI_BATCH_BUFFER_END" "MI_LOAD_REGISTER_IMM" "MI_LOAD_REGISTER_REG"
                "MI_STORE_REGISTER_MEM" "MI_STORE_DATA_IMM" "MI_MATH" "PIPE_CONTROL" "PIPELINE_SELECT"
                "STATE_BASE_ADDRESS" "3DSTATE_VF" "3DPRIMITIVE" "GPGPU_WALKER" "COMPUTE_WALKER" "MEDIA_VFE_STATE"
                "CFE_STATE" "MI_FLUSH_DW" "XY_BLOCK_COPY_BLT"))
  (let ((c (find name (i915-forms-on :cmd) :key #'first :test #'string=)))
    (if c
        (destructuring-bind (op mask) (i915-cmd-opcode c)
          (format t "~A: header ~8,'0X, opcode ~8,'0X/~8,'0X, ~:[no fixed length~;~:*~D dwords~], bias ~D, ~A~%" name (i915-pack-dword c 0 nil)
                  op mask (getf (second c) :length) (getf (second c) :bias) (i915-cmd-engines c)))
        (format t "~A: not on gen ~D~%" name (i915-gen)))))

(dolist (r (sort (copy-list (i915-forms-on :reg)) #'< :key (lambda (r) (getf (second r) :num))))
  (format t "~5,'0X ~A (dwords ~D, fields ~D)~%" (getf (second r) :num) (first r) (getf (second r) :length)
          (length (i915-spec-fields r))))

;;; 4. the run-time macros, on what the generation has

(defmacro if-on-gen (things &body body)
  "BODY when every (kind name) of THINGS is on the generation, else a line saying which is not"
  (let ((missing (find-if-not (lambda (x) (find (second x) (i915-forms-on (first x)) :key #'first :test #'string=))
                              things)))
    (if missing
        `(format t "~A: not on gen ~D~%" ,(second missing) ,(i915-gen))
        `(progn ,@body))))

(if-on-gen ((:cmd "3DSTATE_VF"))
  (format t "3DSTATE_VF dword 0, indexed cut enabled: ~8,'0X~%" (i915-dword :cmd "3DSTATE_VF" 0 ("Indexed Draw Cut Index Enable" 1)))
  (format t "3DSTATE_VF dword 1, cut index 65535: ~8,'0X~%" (i915-dword :cmd "3DSTATE_VF" 1 ("Cut Index" 65535)))
  (let ((x 7))
    (format t "3DSTATE_VF dword 0, the sub opcode from a form (7): ~8,'0X~%"
            (i915-dword :cmd "3DSTATE_VF" 0 ("3D Command Sub Opcode" x)))))
(if-on-gen ((:cmd "MI_NOOP") (:cmd "MI_BATCH_BUFFER_END") (:cmd "PIPE_CONTROL"))
  (format t "MI_NOOP ~8,'0X, MI_BATCH_BUFFER_END ~8,'0X, PIPE_CONTROL ~8,'0X (~D dwords)~%" (i915-cmd-header "MI_NOOP")
          (i915-cmd-header "MI_BATCH_BUFFER_END") (i915-cmd-header "PIPE_CONTROL") (i915-cmd-length "PIPE_CONTROL"))
  (format t "PIPE_CONTROL's header's DWord Length: ~D~%" (i915-field :cmd "PIPE_CONTROL" "DWord Length" (i915-cmd-header "PIPE_CONTROL"))))
(if-on-gen ((:enum "3D_Prim_Topo_Type") (:enum "3D_Compare_Function"))
  (format t "TRILIST ~D, LEQUAL ~D~%" (i915-enum-value "3D_Prim_Topo_Type" "TRILIST")
          (i915-enum-value "3D_Compare_Function" "LEQUAL")))
(if-on-gen ((:reg "CACHE_MODE_1"))
  (format t "CACHE_MODE_1 at ~4,'0X~%" (i915-reg "CACHE_MODE_1")))

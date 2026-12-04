;;;; host.lisp - Metal 4 commands as host interfaces (resolute metal).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (define-mtl-host ("MTLProto" "selector:")) declares DEFHOST
;;;; HOST-MTL-<PROTO>-<SELECTOR>, taking the receiver handle (self u64)
;;;; followed by the command's parameters. With *MTL-TRACE* set to the
;;;; arena, reference calls print the command and all reachable C/bridge
;;;; structs; with *MTL-REFERENCE-MODEL* set, they run the DEFMTL semantics
;;;; on that model.

(in-package :isa.mtl)

(defvar *mtl-trace* nil "nil, or the arena whose structs the trace of each reference call prints")
(defvar *mtl-reference-model* nil "nil, or the mtl-model the reference calls change")
(defvar *mtl-reference-off* nil "the key hashes (MTL-KEY-HASH) the reference host-mtl-on turns off")

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mtl-host-name (proto selector)
    (intern (concatenate 'string "HOST-MTL-" (mtl-cmd-lisp-name proto selector)) :isa.mtl))

  (defun mtl-host-result (cmd)
    (let ((r (mtlc-result cmd)))
      (cond ((string= r "void") nil)
            (t (mtl-param-type (make-mtl-member :type r)))))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *mtl-hosts* nil "((host-function proto selector) ...): commands the resolute provides"))

(defmacro define-mtl-host (&rest specs)
  `(progn
     (eval-when (:compile-toplevel :load-toplevel :execute)
       ,@(mapcar (lambda (sp)
                   (destructuring-bind (proto selector) sp
                     (let* ((c (mtl-find-command proto selector))
                            (h (mtl-host-name (mtlc-proto c) (mtlc-selector c))))
                       `(setq *mtl-hosts* (append (remove ',h *mtl-hosts* :key #'car)
                                                  (list (list ',h ,(mtlc-proto c) ,(mtlc-selector c))))))))
                 specs))
     ,@(mapcar (lambda (sp)
                 (destructuring-bind (proto selector) sp
                   (let* ((cmd (mtl-find-command proto selector))
                          (params (mapcar (lambda (m) (intern (mtl-lisp-name (mtlm-name m)) :isa.mtl))
                                          (mtlc-params cmd)))
                          (h (mtl-host-name (mtlc-proto cmd) (mtlc-selector cmd))))
                     `(defhost ,h
                          ((self (unsigned-byte 64))
                           ,@(mapcar (lambda (p m) (list p (mtl-param-type m))) params (mtlc-params cmd)))
                          ,(mtl-host-result cmd)
                        (mtl-reference-call ,(mtlc-proto cmd) ,(mtlc-selector cmd)
                                            (list ,@params))))))
               specs)))

;;; ---- reference trace and semantics -----------------------------------------------------------------

(defun mtl-trace-value (m class addr-of)
  "the trace text of a scalar of CLASS read at ADDR-OF (arena offset) in arena M"
  (cond ((eq class :float) (format nil "~8,'0X" (mtla-get32 m addr-of)))
        ((eq class :double) (format nil "~16,'0X" (mtla-get64 m addr-of)))
        ((eq class :ptr) (let ((p (mtla-get64 m addr-of)))
                           (format nil "@~D" (if (= p 0) 0 (mtla-off m p)))))
        (t (let* ((bytes (second class))
                  (u (ecase bytes
                       (1 (mtla-get8 m addr-of))
                       (2 (mtla-get16 m addr-of))
                       (4 (mtla-get32 m addr-of))
                       (8 (mtla-get64 m addr-of)))))
             (format nil "~D" (if (and (third class) (logbitp (1- (* 8 bytes)) u))
                                  (- u (ash 1 (* 8 bytes)))
                                  u))))))

(defun mtl-trace-follow-p (mm)
  "does the trace follow pointer member MM (a struct/:desc pointer or counted array)?"
  (and (= (mtlm-ptr mm) 1)
       (not (string= (mtlm-type mm) "void"))
       (let ((ty (mtl-find-type (mtlm-type mm) nil)))
         (and ty (member (mtlt-kind ty) '(:struct :desc))))))

(defun mtl-sizeof* (type)
  (nth-value 0 (mtl-type-layout (mtlt-name (mtl-find-type type)))))

(defun mtl-trace-struct (m type off depth stream)
  "print the struct or :desc TYPE at arena offset OFF: {member ...}"
  (let* ((ty (mtl-find-type type)) (l (mtl-layout ty)) (members (mtlt-members ty)))
    (format stream "{")
    (let ((first t))
      (dolist (mm members)
        (let* ((e (assoc (mtlm-name mm) (third l) :test #'string=))
               (moff (+ off (second e)))
               (n (reduce #'* (mapcar #'mtl-dim (mtlm-array mm)) :initial-value 1))
               (esize (floor (third e) n)))
          (unless first (format stream " "))
          (setq first nil)
          (dotimes (i n)
            (when (> i 0) (format stream ","))
            (mtl-trace-member m mm (+ moff (* i esize)) depth stream))
          (when (and (mtl-trace-follow-p mm) (< depth 2))
            (let ((p (mtla-get64 m moff))
                  (count (if (mtlm-len mm)
                             (mtla-get32 m (+ off (second (assoc (mtlm-len mm) (third l) :test #'string=))))
                             1)))
              (unless (= p 0)
                (format stream "[")
                (dotimes (i count)
                  (mtl-trace-struct m (mtlm-type mm) (+ (mtla-off m p) (* i (mtl-sizeof* (mtlm-type mm))))
                                    (1+ depth) stream))
                (format stream "]")))))))
    (format stream "}")))

(defun mtl-trace-member (m mm off depth stream)
  (let ((class (mtl-scalar-class (mtlm-type mm) (mtlm-ptr mm))))
    (if (eq class :struct)
        (mtl-trace-struct m (mtlm-type mm) off depth stream)
        (format stream "~A" (mtl-trace-value m class off)))))

(defun mtl-trace-call (m cmd args stream)
  (format stream "~A.~A" (mtlc-proto cmd) (mtlc-selector cmd))
  (loop for p in (mtlc-params cmd) for v in args
        for raw = (mtlm-type p)
        for btype = (mtl-bridge-type raw)
        for ty = (and (not (string= raw "MTLResourceID")) (mtl-find-type btype nil))
        for struct-by-val = (and (= (mtlm-ptr p) 0) ty (member (mtlt-kind ty) '(:struct :desc)))
        do (format stream " ")
           (cond ((> (mtlm-ptr p) 0)
                  (if (= v 0)
                      (format stream "null")
                      (let* ((count (let ((idx (position-if (lambda (q) (string-equal (mtlm-name q) "count"))
                                                            (mtlc-params cmd))))
                                      (if idx (nth idx args) 1))))
                        (format stream "@~D=" (mtla-off m v))
                        (if (and ty (member (mtlt-kind ty) '(:struct :desc)))
                            (dotimes (i count)
                              (mtl-trace-struct m btype (+ (mtla-off m v) (* i (mtl-sizeof* btype))) 0 stream))
                            (format stream "ptr")))))
                 (struct-by-val
                  (if (= v 0)
                      (format stream "null")
                      (progn
                        (format stream "@~D=" (mtla-off m v))
                        (mtl-trace-struct m btype (mtla-off m v) 0 stream))))
                 ((typep v 'double-float) (format stream "~16,'0X" (f64-bits v)))
                 ((typep v 'single-float) (format stream "~8,'0X" (f32-bits v)))
                 (t (format stream "~D" v))))
  (terpri stream))

(defun mtl-reference-call (proto selector args)
  "what the reference Metal does with a call: trace it, apply its DEFMTL semantics"
  (let ((cmd (mtl-find-command proto selector))
        (m *mtl-reference-model*))
    (when *mtl-trace*
      (mtl-trace-call *mtl-trace* cmd args *standard-output*))
    (let ((sem (getf (mtlc-sem cmd) :fn)))
      (if (and m sem)
          (or (apply sem m args) 0)
          0))))

;;; ---- emitter host commands -------------------------------------------------------------------------

(define-mtl-host
  ("MTL4RenderCommandEncoder" "setViewports:count:")
  ("MTL4RenderCommandEncoder" "setScissorRects:count:")
  ("MTL4RenderCommandEncoder" "setCullMode:")
  ("MTL4RenderCommandEncoder" "setFrontFacingWinding:")
  ("MTL4RenderCommandEncoder" "setTriangleFillMode:")
  ("MTL4RenderCommandEncoder" "setDepthClipMode:")
  ("MTL4RenderCommandEncoder" "setDepthBias:slopeScale:clamp:")
  ("MTL4RenderCommandEncoder" "setDepthTestMinBound:maxBound:")
  ("MTL4RenderCommandEncoder" "setBlendColorRed:green:blue:alpha:")
  ("MTL4RenderCommandEncoder" "setStencilReferenceValue:")
  ("MTL4RenderCommandEncoder" "setStencilFrontReferenceValue:backReferenceValue:")
  ("MTL4RenderCommandEncoder" "setRenderPipelineState:")
  ("MTL4RenderCommandEncoder" "setDepthStencilState:")
  ("MTL4RenderCommandEncoder" "setArgumentTable:atStages:")
  ("MTL4RenderCommandEncoder" "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:")
  ("MTL4RenderCommandEncoder" "drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferLength:instanceCount:baseVertex:baseInstance:")
  ("MTL4CommandBuffer" "renderCommandEncoderWithDescriptor:")
  ("MTL4CommandBuffer" "useResidencySet:")
  ("MTL4CommandEncoder" "endEncoding")
  ("MTL4ArgumentTable" "setAddress:atIndex:")
  ("MTL4ArgumentTable" "setAddress:attributeStride:atIndex:")
  ("MTL4ArgumentTable" "setTexture:atIndex:")
  ("MTL4ArgumentTable" "setSamplerState:atIndex:")
  ("MTLResidencySet" "addAllocation:")
  ("MTLResidencySet" "commit")
  ("MTLDevice" "newRenderPipelineStateWithDescriptor:error:")
  ("MTLDevice" "newDepthStencilStateWithDescriptor:")
  ("MTLDevice" "newSamplerStateWithDescriptor:")
  ("MTLDevice" "newTextureWithDescriptor:")
  ("MTLDevice" "newArgumentTableWithDescriptor:error:")
  ("MTLDevice" "newLibraryWithSource:options:error:"))

;;; ---- runtime plan switch ---------------------------------------------------------------------------

(defhost host-mtl-on ((key (unsigned-byte 32))) (unsigned-byte 32)
  "1 when the Metal target enables KEY, else 0; the reference enables all except *MTL-REFERENCE-OFF*"
  (if (member key *mtl-reference-off*) 0 1))

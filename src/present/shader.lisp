;;;; shader.lisp - the placeholder shaders: untextured, coloured vertices, built as SPIR-V at run time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Until the RSX's vertex and fragment programs are translated, every draw
;;;; uses one fixed pair, written with the SPIR-V module builder of
;;;; src/target/spirv (emit.lisp):
;;;;
;;;;   vertex    location 0 (RSX array 0, the position) goes to Position as
;;;;             it is: the arrays are taken to hold clip coordinates
;;;;             location 3 (RSX array 3, the diffuse colour) goes to
;;;;             location 0 (the presenter feeds white when array 3 is off)
;;;;   fragment  location 0 in, colour attachment 0 out
;;;;
;;;; The words land in the arena, then in vkCreateShaderModule.

(in-package :lps3.present)

(defmacro define-present-spv ()
  `(progn
     (declaim (type lps3.spirv::spv-module *present-spv*)
              (type (simple-array (unsigned-byte 32) (,(lps3.spirv::spv-total-words))) *present-spv-words*))
     (defvar *present-spv* (lps3.spirv::make-spv-module))
     (defvar *present-spv-words* (lps3.spirv::make-spv-words))))
(define-present-spv)

(defun present-spv-clear (m)
  "make module M empty"
  (declare (type lps3.spirv::spv-module m))
  (setf (lps3.spirv::spvm-cap-n m) 0 (lps3.spirv::spvm-ext-n m) 0 (lps3.spirv::spvm-import-n m) 0
        (lps3.spirv::spvm-model-n m) 0 (lps3.spirv::spvm-entry-n m) 0 (lps3.spirv::spvm-mode-n m) 0
        (lps3.spirv::spvm-debug-n m) 0 (lps3.spirv::spvm-annot-n m) 0 (lps3.spirv::spvm-types-n m) 0
        (lps3.spirv::spvm-code-n m) 0 (lps3.spirv::spvm-bound m) 1 (lps3.spirv::spvm-overflow m) 0)
  nil)

(defun present-vertex-shader (m)
  "the vertex shader: position through, colour from location 3 to location 0"
  (declare (type lps3.spirv::spv-module m))
  (present-spv-clear m)
  (lps3.spirv:spv-op m OpCapability 'Shader)
  (lps3.spirv:spv-op m OpMemoryModel 'Logical 'GLSL450)
  (let* ((main (lps3.spirv::spv-id m))
         (void (lps3.spirv:spv-op m OpTypeVoid :new))
         (fn (lps3.spirv:spv-op m OpTypeFunction :new void))
         (f32 (lps3.spirv:spv-op m OpTypeFloat :new 32))
         (v4 (lps3.spirv:spv-op m OpTypeVector :new f32 4))
         (in (lps3.spirv:spv-op m OpTypePointer :new 'Input v4))
         (out (lps3.spirv:spv-op m OpTypePointer :new 'Output v4))
         (pos (lps3.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (col (lps3.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (glpos (lps3.spirv:spv-op-in m :types OpVariable out :new 'Output))
         (vcol (lps3.spirv:spv-op-in m :types OpVariable out :new 'Output)))
    (lps3.spirv:spv-op m OpEntryPoint 'Vertex main "main" pos col glpos vcol)
    (lps3.spirv:spv-op m OpDecorate pos 'Location 0)
    (lps3.spirv:spv-op m OpDecorate col 'Location 3)
    (lps3.spirv:spv-op m OpDecorate glpos 'BuiltIn 'Position)
    (lps3.spirv:spv-op m OpDecorate vcol 'Location 0)
    (lps3.spirv:spv-op m OpFunction void main 'None fn)
    (lps3.spirv:spv-op m OpLabel :new)
    ;; (an operand is a form evaluated while the instruction is written: load first)
    (let ((p (lps3.spirv:spv-op m OpLoad v4 :new pos)) (c (lps3.spirv:spv-op m OpLoad v4 :new col)))
      (lps3.spirv:spv-op m OpStore glpos p)
      (lps3.spirv:spv-op m OpStore vcol c))
    (lps3.spirv:spv-op m OpReturn)
    (lps3.spirv:spv-op m OpFunctionEnd))
  nil)

(defun present-fragment-shader (m)
  "the fragment shader: the interpolated colour to attachment 0"
  (declare (type lps3.spirv::spv-module m))
  (present-spv-clear m)
  (lps3.spirv:spv-op m OpCapability 'Shader)
  (lps3.spirv:spv-op m OpMemoryModel 'Logical 'GLSL450)
  (let* ((main (lps3.spirv::spv-id m))
         (void (lps3.spirv:spv-op m OpTypeVoid :new))
         (fn (lps3.spirv:spv-op m OpTypeFunction :new void))
         (f32 (lps3.spirv:spv-op m OpTypeFloat :new 32))
         (v4 (lps3.spirv:spv-op m OpTypeVector :new f32 4))
         (in (lps3.spirv:spv-op m OpTypePointer :new 'Input v4))
         (out (lps3.spirv:spv-op m OpTypePointer :new 'Output v4))
         (col (lps3.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (target (lps3.spirv:spv-op-in m :types OpVariable out :new 'Output)))
    (lps3.spirv:spv-op m OpEntryPoint 'Fragment main "main" col target)
    (lps3.spirv:spv-op m OpExecutionMode main 'OriginUpperLeft)
    (lps3.spirv:spv-op m OpDecorate col 'Location 0)
    (lps3.spirv:spv-op m OpDecorate target 'Location 0)
    (lps3.spirv:spv-op m OpFunction void main 'None fn)
    (lps3.spirv:spv-op m OpLabel :new)
    (let ((c (lps3.spirv:spv-op m OpLoad v4 :new col)))
      (lps3.spirv:spv-op m OpStore target c))
    (lps3.spirv:spv-op m OpReturn)
    (lps3.spirv:spv-op m OpFunctionEnd))
  nil)

(defun present-shader-module (a device fragment)
  "the vertex (FRAGMENT 0) or fragment (1) shader as a module -> its handle, 0 on failure"
  (declare (type vk-arena a) (type (unsigned-byte 64) device) (type (unsigned-byte 1) fragment))
  (let ((m *present-spv*) (words *present-spv-words*))
    (if (= fragment 1) (present-fragment-shader m) (present-vertex-shader m))
    (let ((n (lps3.spirv:spv-finish m words #x00010000)))
      (if (= n 0)
          0
          (let ((code (vk-alloc a "uint32_t" n)))
            (if (= (vka-overflow a) 1)
                0
                (progn
                  (dotimes (i n)
                    (vk-set a "uint32_t" (vk-elt "uint32_t" code i) (aref words i)))
                  (vk-emit-shader-module a device code (* 4 n)))))))))

;; the run-time emitter, lowered by ctil and run against a C trace of the
;; vulkan resolute (tests/isa/vk/trace.cmake), and run by ECL against the
;; reference trace: both must print the same calls and structs (after
;; tests/isa/vk/state.lisp)

(in-package :lps3.vk)

(defvar *arena* (make-vk-arena))
(declaim (type vk-arena *arena*))
(defvar *state* (make-gfx))
(declaim (type gfx *state*))

(define-entry main "lps3_main" ()
  (let ((a *arena*) (gfx *state*) (cb #xC0FFEE))
    (vka-init a)
    (set-up-state gfx)
    (let ((p (vk-emit-graphics-pipeline a #xDE71CE #x1A70
                                        gfx (logior (ash 1 (vk-dynamic-bit-of VK_DYNAMIC_STATE_VIEWPORT))
                                                    (ash 1 (vk-dynamic-bit-of VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE))))))
      (vk-emit-begin-rendering a cb gfx 1)
      (vk-emit-bind-pipeline a cb p))
    (gfx-clear gfx 1 0 0.25 0.5 0.75 1.0 0.0 0 4 8 16 32)
    (vk-emit-clear a cb gfx)
    (gfx-clear gfx 6 0 0.0 0.0 0.0 0.0 0.5 7 0 0 64 64)
    (vk-emit-clear a cb gfx)
    (let ((code (vk-alloc a "uint32_t" 2)))
      (vk-set a "uint32_t" code #x07230203)
      (vk-set a "uint32_t" (vk-elt "uint32_t" code 1) #x00010000)
      (vk-emit-shader-module a #xDE71CE code 8))
    (vk-emit-viewport a cb 0 0.0 0.0 640.0 -360.0 0.0 1.0)
    (vk-emit-scissor a cb 1 -8 16 32 64)
    (vk-emit-depth a cb 0 1 (gfx-code compare-op greater))
    (vk-emit-raster a cb (gfx-code cull-mode front-and-back) (gfx-code front-face counter-clockwise))
    (vk-emit-stencil-reference a cb 3 #x80)
    (vk-emit-blend-constants a cb 1.0 0.5 0.25 0.125)
    (vk-emit-blend-equation a cb gfx 0)
    (vk-emit-vertex-buffer a cb 1 #xBEEF 256)
    (vk-emit-index-buffer a cb #xF00D 64 (gfx-code index-type uint8))
    (vk-emit-draw a cb 3 1 0 0)
    (vk-emit-draw-indexed a cb 36 2 6 -4 1)
    (vk-emit-end-rendering a cb)
    (vka-reset a)))

#-ctil (progn (setq *vk-trace* *arena*) (main))

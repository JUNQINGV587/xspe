;;;; blend.lisp - the SGX's blend of a colour channel, as one description: the reference draws it, planners match it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SceGxmBlendInfo (sceGxmShaderPatcherCreateFragmentProgram's blend) gives a colour function and an
;;;; alpha function (none add subtract reverse-subtract min max) and four factors (zero one src-color
;;;; one-minus-src-color src-alpha one-minus-src-alpha dst-color one-minus-dst-color dst-alpha
;;;; one-minus-dst-alpha src-alpha-saturate dst-alpha-saturate); derive.lisp gives them as the abstract
;;;; state's blend (docs/gfx.md, "Combining": Vulkan's blending). On a channel:
;;;;
;;;;   stored = unorm_n(S * Fs (op) D * Fd)      add, subtract, reverse-subtract
;;;;   stored = unorm_n(min(S, D)), unorm_n(max(S, D))   (no factors)
;;;;
;;;; S the fragment's F32 channel, D the stored field read as F32 (n-bit unorm: x / (2^n - 1), as
;;;; TEXFMT-CONVERT-FORM reads one), each step an F32 operation rounded to nearest, unorm_n the nearest
;;;; n-bit unorm saturated (TEXFMT-F32-UNORM: the surface's write). SRC_ALPHA_SATURATE is
;;;; min(As, 1 - Ad) on the colour channels and one on alpha (Vulkan's). The precision and order of the
;;;; SGX's own blend (the shader patcher's code at the fragment program's end) are not documented: these
;;;; are the reference's *(unverified)*. The functions and factors: [VITAHEADERS] gxm.h.
;;;;
;;;;   (sgx-blend-form op sf df s d sa da)     -> the F32 result, a core-vocabulary form
;;;;   (sgx-blend-channel-form op sf df s dv bits sa dav abits) -> the stored field (DV its value, DAV the
;;;;                                                     stored alpha field's)
;;;;
;;;; OP, SF, DF are canonical codes (blend-op, blend-factor), or symbols: then the form chooses among
;;;; the SGX's (a CASE), for a planner that compiles one function of them.

(in-package :isa.gxm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *sgx-blend-factors* (remove-duplicates (loop for f below 12 collect (gxm-blend-factor f)))
    "the canonical blend factors SceGxm has")

  (defparameter *sgx-blend-ops* (remove-duplicates (loop for f from 1 to 5 collect (gxm-blend-op f)))
    "the canonical blend operations SceGxm has (none is the blend off)")

  (defun sgx-choose (x codes fn)
    "FN's form for code X, or for a symbol X a CASE over CODES"
    (if (symbolp x)
        `(case ,x ,@(mapcar (lambda (c) `(,c ,(funcall fn c))) codes) (otherwise 0))
        (funcall fn x)))

  (defun sgx-blend-factor-form (f s d sa da alpha)
    "factor F (canonical blend-factor) of the source S, destination D, their alphas SA DA (F32 forms);
     ALPHA: the alpha channel's (saturate is one there)"
    (let ((one #x3F800000))
      (flet ((inv (x) `(fsub :f32 :rne ,one ,x)))
        (sgx-choose f *sgx-blend-factors*
                    (lambda (f)
                      (cond ((= f (gfx-code blend-factor zero)) 0)
                            ((= f (gfx-code blend-factor one)) one)
                            ((= f (gfx-code blend-factor src-color)) s)
                            ((= f (gfx-code blend-factor one-minus-src-color)) (inv s))
                            ((= f (gfx-code blend-factor dst-color)) d)
                            ((= f (gfx-code blend-factor one-minus-dst-color)) (inv d))
                            ((= f (gfx-code blend-factor src-alpha)) sa)
                            ((= f (gfx-code blend-factor one-minus-src-alpha)) (inv sa))
                            ((= f (gfx-code blend-factor dst-alpha)) da)
                            ((= f (gfx-code blend-factor one-minus-dst-alpha)) (inv da))
                            ((= f (gfx-code blend-factor src-alpha-saturate))
                             (if alpha one `(if (= (flt :f32 ,sa ,(inv da)) 1) ,sa ,(inv da))))
                            (t (error "sgx-blend-factor-form: SceGxm has no factor ~S" f))))))))

  (defun sgx-blend-form (op sf df s d sa da &optional alpha)
    "the blend of S over D (F32 forms; SA DA the alphas) under OP SF DF -> its F32 form"
    (sgx-choose op *sgx-blend-ops*
                (lambda (op)
                  (let ((ps `(fmul :f32 :rne ,s ,(sgx-blend-factor-form sf s d sa da alpha)))
                        (pd `(fmul :f32 :rne ,d ,(sgx-blend-factor-form df s d sa da alpha))))
                    (cond ((= op (gfx-code blend-op add)) `(fadd :f32 :rne ,ps ,pd))
                          ((= op (gfx-code blend-op subtract)) `(fsub :f32 :rne ,ps ,pd))
                          ((= op (gfx-code blend-op reverse-subtract)) `(fsub :f32 :rne ,pd ,ps))
                          ((= op (gfx-code blend-op min)) `(if (= (flt :f32 ,s ,d) 1) ,s ,d))
                          ((= op (gfx-code blend-op max)) `(if (= (flt :f32 ,d ,s) 1) ,s ,d))
                          (t (error "sgx-blend-form: SceGxm has no operation ~S" op)))))))

  (defun sgx-unorm-f32-form (v bits)
    "the F32 of the BITS-bit unorm field V (a form), as the surface reads it"
    (core::texfmt-convert-form v bits 'unorm 32 'sfloat))

  (defun sgx-blend-channel-form (op sf df s dv bits sa dav abits &optional alpha)
    "the stored BITS-bit field of a channel: S (F32) blended over the field's value DV, SA the source alpha
     (F32), DAV the stored alpha field's value (ABITS bits); ALPHA: the alpha channel's"
    (let ((d (sgx-unorm-f32-form dv bits)) (da (sgx-unorm-f32-form dav abits)))
      `(texfmt-f32-unorm ,(sgx-blend-form op sf df s d sa da alpha) ,bits))))

;;;; sm53rdnagpu.lisp - SM53 programs both ways: SPIR-V on Vulkan and RDNA through ROCm (isel_sm53rdna_gpu).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Straight-line SM53 programs of the integer instructions both hosts
;;;; cover, translated by the SPIR-V path (SM53XL, tests/isel/sm53xl.lisp,
;;;; src/isel/spvxl.lisp) into NAME.spv and by the ROCm host's translator
;;;; (src/isel/rdnaxl.lisp, the plans of :rdna-scalar written by ISA.RDNA's
;;;; encoder) into NAME.s, and run on the interpreter (src/isa/sm53) for 64
;;;; invocations, as tests/isel/sm53gpu.lisp does: R0-R125, PR and CC in
;;;; words 0-127 (random; PR with PT set), what the interpreter leaves in them
;;;; in words 128-255 (NAME.want), banks 0 and 1 random (NAME.u0, NAME.u1).
;;;; tests/isel/rocmgpu.cmake runs the kernels through ROCm (hsarun.c) and
;;;; the modules on Vulkan (gpurun.c), each against the interpreter, and the
;;;; two result buffers against each other. NAME.s is the kernel's dwords as
;;;; .long data in a code object's text (its descriptor and metadata around
;;;; them): the assembler packs them, it does not choose them.
;;;;
;;;; A program the RDNA translator refuses is printed with its reason and
;;;; not run; the test requires the ones listed in *RG-MUST*. SHL and SHR by
;;;; an immediate below 32 are in them: the RDNA shifts read S0[4:0], and the
;;;; cover of the branch where the variant's static test holds knows the
;;;; immediate is its own five low bits there (tile.lisp's COVER-BRANCH).

(in-package :isel)

(defvar *rg-dir* (symbol-value (find-symbol "*ROCMGPU-DIR*" :cl-user)))
(defvar *rg-seed* 20261207)
(defun rg-rnd (bits)
  "BITS random bits from the high 15 of each step of the generator"
  (let ((r 0))
    (loop repeat (ceiling bits 15)
          do (setq *rg-seed* (mod (+ (* *rg-seed* 1103515245) 12345) 2147483648)
                   r (logior (ash r 15) (ash *rg-seed* -16))))
    (ldb (byte bits 0) r)))

(defconstant +rg-n+ 64)
(defconstant +rg-bank-words+ 4096)

(defparameter *rg-programs*
  '(("rdna-alu"
     (mov32i :rd 3 :imm32 #x12345678)
     (iadd-r :rd 4 :ra 1 :rb 2)
     (iadd32i :rd 5 :ra 4 :imm32 #xFFFFFF00)
     (iadd-r :rd 6 :ra 1 :rb 2 :avg 1)
     (iadd3-r :rd 7 :ra 1 :rb 2 :rc 3)
     (lop32i :rd 9 :ra 2 :imm32 #x00FF00FF :op 0)
     (mov-r :rd 11 :rb 10 :mask 15)
     (shl-i :rd 12 :ra 1 :imm 40 :w 0)
     (shl-i :rd 13 :ra 1 :imm 7 :w 1)
     (shr-i :rd 14 :ra 2 :imm 9 :w 1)
     (shr-i :rd 15 :ra 2 :imm 9 :w 0 :signed 1)
     (shr-i :rd 16 :ra 2 :imm 29 :w 0)
     (imul-r :rd 22 :ra 1 :rb 2)
     (imad-r :rd 23 :ra 1 :rb 2 :rc 3)
     (icmp-r :rd 27 :ra 1 :rb 2 :rc 3 :cmp 2)
     (imnmx-r :rd 28 :ra 1 :rb 2 :signed 1 :pred-s 7)
     (imnmx-r :rd 29 :ra 1 :rb 2 :signed 0 :pred-s 7)
     (iadd32i :rd 255 :ra 1 :imm32 5)
     (exit))
    ("rdna-chain"
     (iadd-r :rd 1 :ra 1 :rb 2)
     (imul-r :rd 2 :ra 1 :rb 1)
     (iadd3-r :rd 3 :ra 1 :rb 2 :rc 3)
     (imad-r :rd 1 :ra 2 :rb 3 :rc 1)
     (mov-r :rd 4 :rb 1 :mask 15)
     (exit))
    ("rdna-cbuf"
     (mov-c :rd 3 :cbuf-bank 0 :cbuf-offset 0 :mask 15)
     (mov-c :rd 4 :cbuf-bank 0 :cbuf-offset 100 :mask 15)
     (iadd-c :rd 5 :ra 1 :cbuf-bank 1 :cbuf-offset 8)
     (sel-c :rd 7 :ra 2 :cbuf-bank 1 :cbuf-offset 16 :pred-s 7)
     (exit))
    ("rdna-sel"
     (sel-r :rd 6 :ra 1 :rb 2 :pred-s 7)
     (sel-r :rd 7 :ra 1 :rb 2 :pred-s 7 :pred-s-not 1)
     (pset :rd 11 :pred-a 0 :pred-b 1 :bop-ab 0 :pred-c 7 :bop 0 :bf 0)
     (exit))))

(defparameter *rg-must* '("rdna-alu" "rdna-chain" "rdna-cbuf")
  "the programs the RDNA translator must take")

(defparameter *rg-names*
  '(isa.sm53::exit isa.sm53::mov-r isa.sm53::mov-c isa.sm53::mov32i isa.sm53::iadd-r isa.sm53::iadd-c
    isa.sm53::iadd32i isa.sm53::iadd3-r isa.sm53::lop32i isa.sm53::sel-r isa.sm53::sel-c isa.sm53::imnmx-r
    isa.sm53::shl-i isa.sm53::shr-i isa.sm53::imul-r isa.sm53::imad-r isa.sm53::icmp-r isa.sm53::pset))

(defvar *rg-rdna*
  (make-rdnaxl-for 'isa.sm53::sm53 *rg-names* :decode #'isa.sm53::sm53-decode
                   ;; the guard PT, which holds whatever the state: predicate 7, not negated
                   :guard-true (lambda (w) (and (= (ldb (byte 3 16) w) 7) (= (ldb (byte 1 19) w) 0)))
                   :skip (lambda (pc) (= (mod pc 4) 0))
                   :gprs 126 :zero 255 :slots '(("PR" . 126) ("CC" . 127)) :ends '(isa.sm53::exit)))
;; the constant bus (two scalar values): a v_cndmask_b32 of two 32-bit SGPRs and a mask keeps the mask in
;; its SGPR (src2) and moves one of the others to a VGPR
(let ((x *rg-rdna*))
  (setf (rdnaxl-out x) nil (rdnaxl-vnext x) +rdnaxl-vtemp0+ (rdnaxl-snext x) +rdnaxl-stemp0+)
  (rdnaxl-step x "v_cndmask_b32" '((:s 30) (:s 31) (:s 32)) '(:u32 :u32 :bool) :u32)
  (let* ((out (reverse (rdnaxl-out x))) (hi (car (last out)))
         (srcs (list (ldb (byte 9 0) hi) (ldb (byte 9 9) hi) (ldb (byte 9 18) hi))))
    (unless (and (= (length out) 3) (= (third srcs) 32) (= (count-if (lambda (c) (>= c 256)) srcs) 1))
      (error "the constant bus: v_cndmask_b32's sources are ~S in ~D dwords" srcs (length out)))
    (format t "constant bus: v_cndmask_b32 of s30, s31 and the mask s32 reads ~{~D~^, ~} after a v_mov_b32~%" srcs)))

(defvar *rg-spv* (make-sm53xl-xl))
(defvar *rg-warp* (isa.sm53::make-sm53-warp))
(defvar *rg-cases* nil)

(defun rg-write (name ext words)
  (with-open-file (f (format nil "~A/~A.~A" *rg-dir* name ext) :direction :output
                                                               :element-type '(unsigned-byte 8) :if-exists :supersede)
    (map nil (lambda (w) (dotimes (b 4) (write-byte (ldb (byte 8 (* 8 b)) w) f))) words)))

(defun rg-inputs ()
  "64 invocations' input words: R0-R125 random (a few small), PR with PT, CC"
  (loop for g below +rg-n+
        collect (append (loop for r below 126 collect (if (< (rg-rnd 3) 2) (rg-rnd 6) (rg-rnd 32)))
                        (list (logior #x80 (rg-rnd 7)) (rg-rnd 4)))))

(defun rg-run (words inputs)
  "WORDS on the interpreter for each of INPUTS -> the 128 words each leaves (sm53gpu.lisp's XG-RUN)"
  (let ((code #x10000) (out nil) (w *rg-warp*))
    (loop for word in words for i from 0
          do (with-isa (isa.sm53::sm53) (set-mem 64 (+ code (* 8 i)) word)))
    (loop for base from 0 below +rg-n+ by 32
          do (dotimes (lane 32)
               (let ((cpu (aref (isa.sm53::sm53-warp-lanes w) lane)) (in (nth (+ base lane) inputs)))
                 (dotimes (r 256) (setf (aref (isa.sm53::sm53-r cpu) r) (if (< r 126) (nth r in) 0)))
                 (setf (isa.sm53::sm53-pr cpu) (nth 126 in) (isa.sm53::sm53-cc cpu) (nth 127 in))))
             (isa.sm53::sm53-warp-start w #xFFFFFFFF code 0)
             (isa.sm53::sm53-warp-run w 10000)
             (dotimes (lane 32)
               (let ((cpu (aref (isa.sm53::sm53-warp-lanes w) lane)))
                 (unless (and (= (isa.sm53::sm53-warp-exc w) 0) (= (isa.sm53::sm53-done cpu) 1))
                   (error "the interpreter stopped: exc ~D, lane ~D done ~D" (isa.sm53::sm53-warp-exc w) lane
                          (isa.sm53::sm53-done cpu)))
                 (push (append (loop for r below 126 collect (aref (isa.sm53::sm53-r cpu) r))
                               (list (isa.sm53::sm53-pr cpu) (isa.sm53::sm53-cc cpu)))
                       out))))
    (reverse out)))

(defun rg-kernel (dwords)
  "the code object's assembly: DWORDS as the kernel's text, its descriptor (the VGPRs and SGPRs it uses) and
   metadata (hsasmoke.s's harness ABI)"
  (with-output-to-string (o)
    (format o "// the dwords of src/isel/rdnaxl.lisp (tests/isel/sm53rdnagpu.lisp)~%.text~%.globl xspe_main~%")
    (format o ".p2align 8~%.type xspe_main,@function~%xspe_main:~%")
    (loop for d in dwords do (format o "  .long 0x~8,'0X~%" d))
    (format o ".Lend:~%.size xspe_main, .Lend-xspe_main~%~%.rodata~%.p2align 6~%.amdhsa_kernel xspe_main~%")
    (format o "  .amdhsa_kernarg_size 24~%  .amdhsa_user_sgpr_kernarg_segment_ptr 1~%")
    (format o "  .amdhsa_system_sgpr_workgroup_id_x 1~%  .amdhsa_next_free_vgpr ~D~%  .amdhsa_next_free_sgpr ~D~%"
            (rdnaxl-vgprs *rg-rdna*) (rdnaxl-sgprs *rg-rdna*))
    (format o "  .amdhsa_wavefront_size32 1~%.end_amdhsa_kernel~%~%.amdgpu_metadata~%---~%amdhsa.version: [ 1, 2 ]~%")
    (format o "amdhsa.kernels:~%  - .name: xspe_main~%    .symbol: xspe_main.kd~%    .kernarg_segment_size: 24~%")
    (format o "    .group_segment_fixed_size: 0~%    .private_segment_fixed_size: 0~%    .kernarg_segment_align: 8~%")
    (format o "    .wavefront_size: 32~%    .sgpr_count: ~D~%    .vgpr_count: ~D~%    .max_flat_workgroup_size: 64~%"
            (rdnaxl-sgprs *rg-rdna*) (rdnaxl-vgprs *rg-rdna*))
    (format o "    .args:~%")
    (dotimes (i 3)
      (format o "      - { .size: 8, .offset: ~D, .value_kind: global_buffer, .address_space: global }~%" (* 8 i)))
    (format o "...~%.end_amdgpu_metadata~%")))

(defun rg-case (name items)
  "translate ITEMS' program both ways, run it on the interpreter, write the case; nil when RDNA refuses it"
  (let* ((words (xl-program items)) (dwords (rdnaxl-translate *rg-rdna* words)))
    (unless dwords
      (format t "~A: the RDNA translator refuses it: why ~D at word ~D (~(~A~))~%" name (rdnaxl-why *rg-rdna*)
              (rdnaxl-fail-pc *rg-rdna*) (rdnaxl-fail-op *rg-rdna*))
      (return-from rg-case nil))
    (with-open-file (f (format nil "~A/~A.s" *rg-dir* name) :direction :output :if-exists :supersede)
      (write-string (rg-kernel dwords) f))
    (loop for word in words for i from 0 do (setf (aref (sm53xl-code *rg-spv*) i) word))
    (let ((m (sm53xl-translate *rg-spv* (length words) 0 1)))
      (when (= m 0) (error "~A: the SPIR-V translator refuses it: why ~D" name (sm53xl-why *rg-spv*)))
      (rg-write name "spv" (loop for i below m collect (aref (sm53xl-words *rg-spv*) i))))
    (dotimes (bank 2)
      (dotimes (i +rg-bank-words+) (setf (aref isa.sm53:*sm53-cb* (+ (* bank 16384) i)) (rg-rnd 32)))
      (rg-write name (if (= bank 0) "u0" "u1")
                (loop for i below +rg-bank-words+ collect (aref isa.sm53:*sm53-cb* (+ (* bank 16384) i)))))
    (let* ((inputs (rg-inputs)) (outputs (rg-run words inputs)))
      (rg-write name "in" (loop for in in inputs append in append (make-list 128 :initial-element 0)))
      (rg-write name "want" (loop for in in inputs for o in outputs append in append o)))
    (push (format nil "~A ~D ~8,'0X -1 0" name +rg-n+ #xFFFFFFFF) *rg-cases*)
    (format t "~A: ~D SM53 words, ~D RDNA dwords (~D VGPRs, ~D SGPRs)~%" name (length words) (length dwords)
            (rdnaxl-vgprs *rg-rdna*) (rdnaxl-sgprs *rg-rdna*))
    t))

(let ((taken nil))
  (dolist (p *rg-programs*)
    (when (rg-case (car p) (cdr p)) (push (car p) taken)))
  (dolist (m *rg-must*)
    (unless (member m taken :test #'string=) (error "the RDNA translator refused ~A, which it must take" m)))
  (with-open-file (f (format nil "~A/cases" *rg-dir*) :direction :output :if-exists :supersede)
    (dolist (c (reverse *rg-cases*)) (format f "~A~%" c)))
  (format t "~D of ~D programs both ways~%" (length taken) (length *rg-programs*)))

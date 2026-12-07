;;;; elf.lisp - the code object writer (src/isa/rdna/elf.lisp) read back (rdna_elf, rdna_elf_llvm).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A two-instruction kernel as a code object for gfx1030: the header, the
;;;; segments, the sections by their names, both symbol tables, the kernel
;;;; descriptor's fields and the metadata note are read out of the bytes and
;;;; printed; the descriptor's VGPR granules for 6, 8, 9 and 130 VGPRs. When
;;;; *RDNA-ELF-FILE* names a file (tests/isa/rdna/elf.cmake, rdna_elf_llvm)
;;;; the bytes go there for llvm-readelf to read too.

(in-package :isa.rdna)

(defvar *el-bytes* nil)
(defun el (off n) (loop for i below n sum (ash (nth (+ off i) *el-bytes*) (* 8 i))))
(defun el-string (off) (coerce (loop for i from off until (= (nth i *el-bytes*) 0) collect (code-char (nth i *el-bytes*))) 'string))

(defun el-kernel ()
  (let ((out nil))
    (dolist (w (list (rdna-encode 'v_add_nc_u32 :vdst 1 :src0 (rdna-vgpr-operand 1) :vsrc1 2) (rdna-encode 's_endpgm)))
      (push w out))
    (reverse out)))

(setq *el-bytes* (rdna-code-object (el-kernel) :vgprs 6 :sgprs 13))
(format t "~D bytes: class ~D, data ~D, OS ABI ~D, ABI version ~D, type ~D, machine ~D, flags ~2,'0Xh~%"
        (length *el-bytes*) (el 4 1) (el 5 1) (el 7 1) (el 8 1) (el 16 2) (el 18 2) (el 48 4))
(let ((phoff (el 32 8)) (shoff (el 40 8)) (phnum (el 56 2)) (shnum (el 60 2)) (shstr (el 62 2)) (sections nil))
  (dotimes (i phnum)
    (let ((p (+ phoff (* 56 i))))
      (format t "segment ~D: type ~D flags ~D offset ~4,'0Xh address ~4,'0Xh file ~D memory ~D align ~D~%" i
              (el p 4) (el (+ p 4) 4) (el (+ p 8) 8) (el (+ p 16) 8) (el (+ p 32) 8) (el (+ p 40) 8) (el (+ p 48) 8))))
  (let ((names (el (+ shoff (* 64 shstr) 24) 8)))
    (dotimes (i shnum)
      (let* ((s (+ shoff (* 64 i))) (name (el-string (+ names (el s 4)))))
        (push (list name (el (+ s 16) 8) (el (+ s 24) 8) (el (+ s 32) 8)) sections)
        (format t "section ~D ~S: type ~D flags ~D address ~4,'0Xh offset ~4,'0Xh size ~D link ~D align ~D~%" i name
                (el (+ s 4) 4) (el (+ s 8) 8) (el (+ s 16) 8) (el (+ s 24) 8) (el (+ s 32) 8) (el (+ s 40) 4)
                (el (+ s 48) 8)))))
  (flet ((section (name) (or (assoc name sections :test #'string=) (error "no section ~A" name))))
    (loop for (table strings) in '((".dynsym" ".dynstr") (".symtab" ".strtab"))
          do (destructuring-bind (name addr off size) (section table)
               (declare (ignore name addr))
               (loop for s from (+ off 24) below (+ off size) by 24
                     do (format t "~A: ~S info ~2,'0Xh other ~D section ~D value ~4,'0Xh size ~D~%" table
                                (el-string (+ (third (section strings)) (el s 4))) (el (+ s 4) 1) (el (+ s 5) 1)
                                (el (+ s 6) 2) (el (+ s 8) 8) (el (+ s 16) 8)))))
    (let ((kd (third (section ".rodata"))) (text (second (section ".text"))))
      (format t "descriptor: kernarg ~D, entry +~Xh (the code at ~Xh: ~A), RSRC1 ~8,'0Xh, RSRC2 ~8,'0Xh, properties ~4,'0Xh~%"
              (el (+ kd 8) 4) (el (+ kd 16) 8) text (if (= (+ kd (el (+ kd 16) 8)) text) "agrees" "DIFFERS")
              (el (+ kd 48) 4) (el (+ kd 52) 4) (el (+ kd 56) 2)))
    (let ((n (third (section ".note"))))
      (format t "note: owner ~S (~D bytes), type ~D, ~D bytes of metadata, a map of ~D with ~S first~%"
              (el-string (+ n 12)) (el n 4) (el (+ n 8) 4) (el (+ n 4) 4) (- (el (+ n 20) 1) #x80)
              (coerce (loop for i from (+ n 22) repeat (- (el (+ n 21) 1) #xA0) collect (code-char (nth i *el-bytes*)))
                      'string)))
    (let ((text (third (section ".text"))))
      (format t "text: ~{~8,'0X~^ ~}~%" (loop for i below (fourth (section ".text")) by 4 collect (el (+ text i) 4))))))
(let ((s (find-symbol "*RDNA-ELF-FILE*" :cl-user)))
  (when (and s (boundp s))
    (with-open-file (f (symbol-value s) :direction :output :element-type '(unsigned-byte 8) :if-exists :supersede)
      (dolist (b *el-bytes*) (write-byte b f)))))
;; the VGPRs in granules of 8, less one, in RSRC1's low six bits
(dolist (v '(1 6 8 9 130 256))
  (setq *el-bytes* (rdna-code-object (el-kernel) :vgprs v :sgprs 13 :processor "gfx1031"))
  (format t "~D VGPRs for gfx1031: flags ~2,'0Xh, RSRC1's VGPR granules ~D~%" v (el 48 4)
          (ldb (byte 6 0) (el (+ (el (+ (el 40 8) (* 64 5) 24) 8) 48) 4))))

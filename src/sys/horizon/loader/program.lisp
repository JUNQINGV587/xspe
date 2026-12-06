;;;; program.lisp - a program loaded: an NRO, or an ExeFS's NPDM and NSOs, placed and relocated.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (program-load-nro path len): the NRO named by the LEN bytes at PATH (a
;;;; host path staged in the flat space), at +CODE-BASE+, with the NPDM
;;;; defaults. (program-load-exefs dir len): the ExeFS folder DIR: its
;;;; main.npdm if it has one, then the NSOs it has of rtld, main, subsdk0 to
;;;; subsdk9 and sdk, in that order, one after another (ScarletNX's
;;;; loader.c, module_names and load_modules). Both read each module's MOD0
;;;; -> FMT-OK, or a negative FMT-E- code. *PROGRAM-ENTRY* is then the first
;;;; module's base, where the main thread starts (an ExeFS's rtld, else main).
;;;;
;;;; Who relocates: on the console the loader only places the modules, and
;;;; the program's first code applies the relocations. An ExeFS's rtld
;;;; relocates itself and then each module, and binds their symbols
;;;; ([SWITCHBREW] "Rtld"). A homebrew NRO relocates itself in its crt0
;;;; (libnx's __nx_dynamic, RELA, REL and RELR). ScarletNX's runtime does
;;;; not relocate an NRO, and it relocates an ExeFS only when it runs it
;;;; in place of rtld, which then does not run ([SCARLETNX] linker.c,
;;;; own_linker). So the loader here applies no relocation to an NRO or to
;;;; an ExeFS with rtld: applied two times, a RELR or REL word gets the
;;;; base two times. It relocates an ExeFS with no rtld (relocate.lisp),
;;;; because no code of the program does it. *REL-BY-PROGRAM* is 1 when the
;;;; program relocates itself.

(in-package :sys.horizon)

(declaim (type u64 *program-entry*))
(defparameter *program-entry* 0)
(declaim (type u32 *rel-by-program*))
(defparameter *rel-by-program* 0)

;; the staged copy of the host file named by the LEN bytes at PATH -> its
;; address in the flat space, its size in *STAGED-SIZE*; 0 when it is missing
(declaim (type u32 *staged-size*))
(defparameter *staged-size* 0)

(defun stage-file (path len)
  (declare (type u32 path len))
  (let ((h (host-file-open path len)))
    (if (< h 0)
        0
        (let* ((size (host-file-size h)) (f (if (and (> size 0) (< size stage-size)) (stage-alloc size) 0)))
          (when (/= f 0)
            (if (= (host-file-read h 0 f size) size)
                (setq *staged-size* size)
                (setq f 0)))
          (host-file-close h)
          f))))

(defun program-finish (by-program)
  "read each module's MOD0; relocate them all unless BY-PROGRAM is 1 -> FMT-OK or a FMT-E- code"
  (declare (type u32 by-program))
  (let ((r fmt-ok))
    (dotimes (m *mod-count*)
      (when (= r fmt-ok) (setq r (mod0-read m))))
    (when (= r fmt-ok)
      (setq *rel-by-program* by-program)
      (if (= by-program 1)
          (relocate-reset)
          (relocate-all))
      (setq *program-entry* (aref *mod-base* 0)))
    r))

(defun program-load-nro (path len)
  (declare (type u32 path len))
  (module-reset)
  (npdm-default)
  (let ((f (stage-file path len)))
    (if (= f 0)
        fmt-e-io
        (let ((m (nro-load f *staged-size* path len)))
          (if (< m 0) m (program-finish 1))))))


;; stage DIR's path joined to the literal NAME -> the path's address; its
;; length in *JOINED-LEN*
(declaim (type u32 *joined-len*))
(defparameter *joined-len* 0)
(defmacro join-path (dir len name)
  (let ((p (gensym "P")))
    `(let ((,p (stage-alloc (+ ,len ,(+ 1 (length name))))))
       (when (/= ,p 0)
         (guest-move ,p ,dir ,len)
         (mem-write 8 (+ ,p ,len) 47)                     ; /
         (put-literal (+ ,p ,len 1) ,name)
         (setq *joined-len* (+ ,len ,(+ 1 (length name)))))
       ,p)))

(defmacro load-exefs-module (dir len name r)
  `(when (= ,r fmt-ok)
     (let ((p (join-path ,dir ,len ,name)))
       (when (/= p 0)
         (let ((f (stage-file p *joined-len*)))
           (when (/= f 0)
             (let ((m (nso-load f *staged-size* (+ p ,len 1) ,(length name))))
               (when (< m 0) (setq ,r m)))))))))

(defun program-load-exefs (dir len)
  (declare (type u32 dir len))
  (module-reset)
  (npdm-default)
  (let ((r fmt-ok) (rtld 0))
    (declare (type (signed-byte 32) r) (type u32 rtld))
    (let ((p (join-path dir len "main.npdm")))
      (when (/= p 0)
        (let ((f (stage-file p *joined-len*)))
          (when (/= f 0) (setq r (npdm-read f *staged-size*))))))
    (load-exefs-module dir len "rtld" r)
    (when (> *mod-count* 0) (setq rtld 1))
    (load-exefs-module dir len "main" r)
    (load-exefs-module dir len "subsdk0" r)
    (load-exefs-module dir len "subsdk1" r)
    (load-exefs-module dir len "subsdk2" r)
    (load-exefs-module dir len "subsdk3" r)
    (load-exefs-module dir len "subsdk4" r)
    (load-exefs-module dir len "subsdk5" r)
    (load-exefs-module dir len "subsdk6" r)
    (load-exefs-module dir len "subsdk7" r)
    (load-exefs-module dir len "subsdk8" r)
    (load-exefs-module dir len "subsdk9" r)
    (load-exefs-module dir len "sdk" r)
    (cond ((/= r fmt-ok) r)
          ((= *mod-count* 0) fmt-e-notfound)
          ((= *npdm-is64* 0) fmt-e-unsupported)        ; a 32-bit program: A32 is another ISA's work
          (t (program-finish rtld)))))

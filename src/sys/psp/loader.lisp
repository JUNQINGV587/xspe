;;;; loader.lisp - a PSP program: an ELF or a PRX (in an EBOOT.PBP or alone) placed, relocated, its imports bound.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (psp-load path len) reads the file, finds its ELF (an EBOOT.PBP's DATA.PSP:
;;;; the PBP header's eight offsets, the seventh DATA.PSP's [PSPSDK]
;;;; tools/pack-pbp.c), and places it: an executable (ET_EXEC) at its own
;;;; addresses, a PRX (ET 0xFFA0) at +prx-base+ with its relocation
;;;; sections (type 0x7000_00A0: each entry the offset, the type and the two
;;;; segments its offset and its address are relative to) applied as the MIPS
;;;; ABI's R_MIPS_32, R_MIPS_26, R_MIPS_HI16 (with the LO16 that follows it)
;;;; and R_MIPS_LO16 [MIPSABI]. Its module info (in a PRX at the file offset the
;;;; first segment's p_paddr holds [PPSSPP] ElfReader, in an ELF the section
;;;; .rodata.sceModuleInfo) gives its gp and its
;;;; import stubs; each imported function's stub (two words) becomes "jr ra"
;;;; and "syscall N", N its import's index (cpu.lisp, the HLE). An encrypted
;;;; program (~PSP) is refused by name: its keys are the console's.

(in-package :sys.psp)

(defconstant +max-imports+ 4096)
(declaim (type (simple-array (unsigned-byte 32) (4096)) *imp-nid* *imp-lib*)
         (type u32 *imp-count* *imp-known* *imp-unknown* *img* *img-len* *elf* *mod-base* *mod-gp* *mod-entry*
               *mod-info* *mod-end*))
(defparameter *imp-nid* (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *imp-lib* (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *imp-count* 0)
(defparameter *imp-known* 0)
(defparameter *imp-unknown* 0)
(defparameter *img* 0)        ; the file in the staging area
(defparameter *img-len* 0)
(defparameter *elf* 0)        ; its ELF
(defparameter *mod-base* 0)
(defparameter *mod-gp* 0)
(defparameter *mod-entry* 0)
(defparameter *mod-info* 0)
(defparameter *mod-end* 0)    ; the end of what the program occupies

;; the HLE's answer for an import's NID: 1 when it has the function (hle/ defines it again)
(declaim (notinline hle-known))
(defun hle-known (nid) (declare (type u32 nid) (ignore nid)) 0)

(defmacro img8 (off) `(mem-read 8 (+ *elf* ,off)))
(defmacro img16 (off) `(mem-read 16 (+ *elf* ,off) :le))
(defmacro img32 (off) `(mem-read 32 (+ *elf* ,off) :le))
(defmacro g32 (a) `(mem-read 32 ,a :le))
(defmacro set-g32 (a v) `(mem-write 32 ,a ,v :le))

(defun file-read-stage (path len)
  "the host file named by the LEN bytes at PATH, read whole into the staging area -> its address (0 when
   it can't be read), *IMG-LEN* its size"
  (declare (type u32 path len))
  (let ((h (host-file-open path len)))
    (if (< h 0)
        0
        (let* ((size (host-file-size h)) (buf (if (> size 0) (stage-alloc (wrap 32 size)) 0)))
          (when (and (/= buf 0) (/= (host-file-read h 0 buf (wrap 32 size)) size)) (setq buf 0))
          (host-file-close h)
          (setq *img-len* (if (> size 0) (wrap 32 size) 0))
          buf))))

;; a C string in the staging area -> its address
(defmacro stage-string (text)
  (let ((p (gensym "P")))
    `(let ((,p (stage-alloc ,(+ 1 (length text)))))
       ,@(loop for c across text for i from 0 collect `(mem-write 8 (+ ,p ,i) ,(char-code c)))
       (mem-write 8 (+ ,p ,(length text)) 0)
       ,p)))

;; the section named by the C string NAME (its NAME-LEN bytes), or -1: its header's offset in the ELF
(defun elf-section (name name-len)
  (declare (type u32 name name-len))
  (let* ((shoff (img32 32)) (shent (img16 46)) (shnum (img16 48)) (shstr (img16 50))
         (strtab (img32 (+ shoff (* shstr shent) 16))) (found -1))
    (declare (type (signed-byte 64) found))
    (dotimes (i shnum)
      (let* ((sh (+ shoff (* i shent))) (n (+ strtab (img32 sh))) (same 1))
        (dotimes (k name-len) (when (/= (img8 (+ n k)) (mem-read 8 (+ name k))) (setq same 0)))
        (when (and (= same 1) (= (img8 (+ n name-len)) 0) (< found 0)) (setq found sh))))
    found))

;; the relocations of one section (OFF, SIZE in the file) of a PRX whose segments' addresses SEGS lists
(declaim (type (simple-array (unsigned-byte 32) (8)) *seg-addr*))
(defparameter *seg-addr* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))
(defun prx-relocate (off size)
  (declare (type u32 off size))
  (let ((n (floor size 8)) (bad 0))
    (dotimes (i n)
      (let* ((r (+ off (* i 8))) (roff (img32 r)) (info (img32 (+ r 4)))
             (type (ldb (byte 8 0) info))
             (at (wrap 32 (+ (aref *seg-addr* (ldb (byte 3 8) info)) roff)))
             (rel (aref *seg-addr* (ldb (byte 3 16) info)))
             (w (g32 at)))
        (case type
          (0 nil)
          (2 (set-g32 at (wrap 32 (+ w rel))))
          (4 (let ((target (wrap 28 (+ (ash (ldb (byte 26 0) w) 2) rel))))
               (set-g32 at (logior (logand w #xFC000000) (ash target -2)))))
          (5 (let ((lo 0) (found 0))
               ;; the LO16 that follows pairs with it (its low half makes the address)
               (loop for j from (+ i 1) below n
                     do (when (and (= found 0) (= (ldb (byte 8 0) (img32 (+ off (* j 8) 4))) 6))
                          (setq found 1
                                lo (sext 16 (ldb (byte 16 0)
                                                 (g32 (wrap 32 (+ (aref *seg-addr* (ldb (byte 3 8) (img32 (+ off (* j 8) 4))))
                                                                  (img32 (+ off (* j 8)))))))))))
               (if (= found 0)
                   (setq bad (+ bad 1))
                   (let ((v (wrap 32 (+ (ash (ldb (byte 16 0) w) 16) lo rel))))
                     (set-g32 at (logior (logand w #xFFFF0000) (ldb (byte 16 16) (+ v #x8000))))))))
          (6 (set-g32 at (logior (logand w #xFFFF0000) (ldb (byte 16 0) (+ (sext 16 (ldb (byte 16 0) w)) rel)))))
          (7 nil)                         ; GPREL16: gp moves with the module, the offset does not change
          (t (setq bad (+ bad 1))
             (say 0 "psp: relocation type " (udec type) " at " (hex at 8) " is not described")))))
    bad))

;; the imports: each stub entry's functions bound to an import index, their stubs written
(defun bind-imports (top end)
  (declare (type u32 top end))
  (let ((e top) (vars 0))
    (loop while (< e end)
          do (let* ((lib (g32 e)) (size (mem-read 8 (+ e 8))) (nvar (mem-read 8 (+ e 9)))
                    (nfunc (mem-read 16 (+ e 10) :le)) (nids (g32 (+ e 12))) (funcs (g32 (+ e 16))))
               (setq vars (+ vars nvar))
               (dotimes (k nfunc)
                 (if (>= *imp-count* +max-imports+)
                     (say 0 "psp: more than " (udec +max-imports+) " imports: the rest are left unbound")
                     (let ((nid (g32 (+ nids (* 4 k)))) (stub (+ funcs (* 8 k))))
                       (setf (aref *imp-nid* *imp-count*) nid (aref *imp-lib* *imp-count*) lib)
                       (set-g32 stub #x03E00008)                                   ; jr ra
                       (set-g32 (+ stub 4) (logior (ash *imp-count* 6) #xC))       ; syscall index
                       (if (= (hle-known nid) 1) (setq *imp-known* (+ *imp-known* 1))
                           (setq *imp-unknown* (+ *imp-unknown* 1)))
                       (setq *imp-count* (+ *imp-count* 1)))))
               (setq e (+ e (* 4 (max size 4))))))
    (when (> vars 0)
      (say 0 "psp: " (udec vars) " imported variables are not described: they keep the program's own values"))
    nil))

;; the special stubs: a thread's return and module_start's (cpu.lisp)
(defun write-special-stubs ()
  (set-g32 +stub-base+ (logior (ash +code-thread-return+ 6) #xC))
  (set-g32 (+ +stub-base+ 4) 0)
  (set-g32 (+ +stub-base+ 8) (logior (ash +code-start-return+ 6) #xC))
  (set-g32 (+ +stub-base+ 12) 0)
  nil)

(defun psp-load (path len)
  "the program at the host path (LEN bytes at PATH) placed and bound -> fmt-ok, or an error said"
  (declare (type u32 path len))
  (let ((buf (file-read-stage path len)))
    (cond
      ((= buf 0) (say 0 "psp: the program can't be read") fmt-e-io)
      (t
       (setq *img* buf *elf* buf)
       ;; an EBOOT.PBP: DATA.PSP, from the seventh offset to the eighth
       (when (= (g32 buf) #x50425000)
         (setq *elf* (+ buf (g32 (+ buf 32)))))
       (cond
         ((= (g32 *elf*) #x5053507E)
          (say 0 "psp: an encrypted program (~PSP): its keys are the console's, it is not loaded") fmt-e-io)
         ((or (/= (g32 *elf*) #x464C457F) (/= (img8 4) 1) (/= (img8 5) 1) (/= (img16 18) 8))
          (say 0 "psp: not a little-endian 32-bit MIPS ELF") fmt-e-io)
         (t
          (let* ((type (img16 16)) (prx (= type #xFFA0))
                 (base (if prx +prx-base+ 0)) (phoff (img32 28)) (phent (img16 42)) (phnum (img16 44))
                 (bad 0) (segs 0))
            (setq *mod-base* base *mod-end* 0)
            (dotimes (i phnum)
              (let ((ph (+ phoff (* i phent))))
                (when (= (img32 ph) 1)
                  (let ((va (wrap 32 (+ base (img32 (+ ph 8))))) (filesz (img32 (+ ph 16))) (memsz (img32 (+ ph 20))))
                    (when (< segs 8) (setf (aref *seg-addr* segs) va) (setq segs (+ segs 1)))
                    (guest-zero va memsz)
                    (guest-move va (+ *elf* (img32 (+ ph 4))) filesz)
                    (setq *mod-end* (max *mod-end* (+ va memsz)))))))
            (when prx
              (let ((shoff (img32 32)) (shent (img16 46)) (shnum (img16 48)))
                (dotimes (i shnum)
                  (let ((sh (+ shoff (* i shent))))
                    (case (img32 (+ sh 4))
                      (#x700000A0 (setq bad (+ bad (prx-relocate (img32 (+ sh 16)) (img32 (+ sh 20))))))
                      (#x700000A1 (setq bad (+ bad 1))
                       (say 0 "psp: a PRX with compressed relocations (type 7000_00A1h) is not described")))))))
            ;; the module info
            (setq *mod-info*
                  (if prx
                      ;; p_paddr holds the module info's offset in the file: from the segment's start
                      (wrap 32 (+ base (- (logand (img32 (+ phoff 12)) #x7FFFFFFF) (img32 (+ phoff 4)))))
                      (let* ((n (stage-string ".rodata.sceModuleInfo")) (sh (elf-section n 21)))
                        (if (< sh 0) 0 (img32 (+ sh 12))))))
            (setq *mod-entry* (wrap 32 (+ base (img32 24))))
            (cond
              ((> bad 0) (say 0 "psp: " (udec bad) " relocations not applied: the program is not run") fmt-e-io)
              ((= *mod-info* 0) (say 0 "psp: no module info (.rodata.sceModuleInfo): the program is not run") fmt-e-io)
              (t
               (setq *mod-gp* (g32 (+ *mod-info* 32)))
               (write-special-stubs)
               (bind-imports (g32 (+ *mod-info* 44)) (g32 (+ *mod-info* 48)))
               (say 1 "psp: the program at " (hex base 8) "-" (hex *mod-end* 8) ", entry " (hex *mod-entry* 8)
                    ", gp " (hex *mod-gp* 8) "; imports " (udec *imp-count*) ": " (udec *imp-known*)
                    " with an HLE, " (udec *imp-unknown*) " without")
               fmt-ok)))))))))

;;;; elf.lisp - the PPU ELF64 loader: segments, TLS, process parameters, import binding.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (ldr-load-elf elf size) loads the big-endian PPU executable of SIZE
;;;; bytes at guest ELF (a plain ELF, from disc or out of self-to-elf):
;;;;   PT_LOAD            copied to its address, the rest of memsz zeroed
;;;;   PT_TLS (7)         the TLS image, for sys_initialize_tls
;;;;   0x60000001         sys_process_param: SDK version, primary thread
;;;;                      priority and stack size, malloc page size
;;;;   0x60000002         sys_process_prx_param: the import (libstub) table
;;;; and binds every imported function to its HLE thunk: each libstub entry
;;;; names a library, its FNID table and its stub slot table; the slot of
;;;; FNID i receives the OPD address of the HLE function (or of an unbound
;;;; entry that logs the call). The results are the *ELF-* and *PROC-*
;;;; globals below; the entry is the address of the entry OPD.
;;;; Layouts follow RPCS3's Emu/Cell/PPUModule.cpp and lv2/sys_process.h
;;;; (facts only).

(in-package :sys.ps3.loader)

(defconstant pt-load 1)
(defconstant pt-tls 7)
(defconstant pt-proc-param #x60000001)
(defconstant pt-prx-param #x60000002)
(defconstant et-exec 2)
(defconstant et-prx #xFFA4)
(defconstant em-ppc64 21)
(defconstant proc-param-magic #x13BCC5F6)
(defconstant prx-param-magic #x1B434CEC)
(defconstant unknown-module #xFFFF)   ; the module index of an unknown library

(define-guest-struct proc-param
  (size u32) (magic u32) (version u32) (sdk-version u32) (primary-prio s32)
  (primary-stacksize u32) (malloc-pagesize u32) (ppc-seg u32))

(define-guest-struct prx-param
  (size u32) (magic u32) (version u32) (unk0 u32) (libent-start u32) (libent-end u32)
  (libstub-start u32) (libstub-end u32) (ver u16) (unk1 u16) (unk2 u32))

;; one imported library (ppu_prx_module_info)
(define-guest-struct libstub
  (size u8) (unk0 u8) (version u16) (attributes u16) (num-func u16) (num-var u16)
  (num-tlsvar u16) (info-hash u8) (info-tlshash u8) (unk1 u8 2) (name u32) (fnids u32)
  (fstubs u32) (vnids u32) (vstubs u32) (unk4 u32) (unk5 u32))

(declaim (type u32 *elf-entry* *elf-tls-addr* *elf-tls-filesz* *elf-tls-memsz*
               *elf-imports* *elf-unknown* *elf-libs* *elf-low* *elf-high*
               *proc-sdk-version* *proc-stack-size* *proc-malloc-pagesize*)
         (type (signed-byte 32) *proc-prio*))
(defparameter *elf-entry* 0)          ; the entry OPD
(defparameter *elf-tls-addr* 0)
(defparameter *elf-tls-filesz* 0)
(defparameter *elf-tls-memsz* 0)
(defparameter *elf-imports* 0)        ; functions bound
(defparameter *elf-unknown* 0)        ; ... of which the HLE does not know
(defparameter *elf-libs* 0)           ; libraries imported
(defparameter *elf-low* 0)            ; the lowest and highest loaded address
(defparameter *elf-high* 0)
(defparameter *proc-sdk-version* #xFFFFFFFF)
(defparameter *proc-prio* 1001)
(defparameter *proc-stack-size* #x100000)
(defparameter *proc-malloc-pagesize* #x100000)

(defun elf-reset ()
  (setq *elf-entry* 0 *elf-tls-addr* 0 *elf-tls-filesz* 0 *elf-tls-memsz* 0
        *elf-imports* 0 *elf-unknown* 0 *elf-libs* 0 *elf-low* #xFFFFFFFF *elf-high* 0
        *proc-sdk-version* #xFFFFFFFF *proc-prio* 1001
        *proc-stack-size* #x100000 *proc-malloc-pagesize* #x100000))

(defun cstr-len (ea max)
  "the length of the NUL-terminated string at EA, at most MAX"
  (declare (type u32 ea max))
  (let ((n 0))
    (declare (type u32 n))
    (loop while (and (< n max) (/= (mem-read 8 (+ ea n)) 0)) do (setq n (+ n 1)))
    n))

(defun primary-stack-size (code)
  "the primary thread's stack size for the process parameter CODE: one of
   the SYS_PROCESS_PRIMARY_STACK_SIZE_ codes, or a byte count clamped to
   64 KiB..1 MiB and rounded up to 4 KiB"
  (declare (type u32 code))
  (case code
    (#x10 #x8000) (#x20 #x10000) (#x30 #x18000) (#x40 #x20000)
    (#x50 #x40000) (#x60 #x80000) (#x70 #x100000)
    (t (* 4096 (ceiling (min #x100000 (max #x10000 code)) 4096)))))

;;; ---- imports ----------------------------------------------------------------------------

(defun elf-bind-library (lib)
  "bind the functions of the libstub entry at LIB -> 0 or an error"
  (declare (type u32 lib))
  (let* ((name (guest-ref libstub name lib))
         (len (cstr-len name 128))
         (module (hle-find-module name len))
         (nfunc (guest-ref libstub num-func lib))
         (fnids (guest-ref libstub fnids lib))
         (fstubs (guest-ref libstub fstubs lib)))
    (if (< module 0)
        (say 1 "elf: library " (text name len) " is not in the HLE")
        (say 2 "import " (text name len)))
    (when (/= (guest-ref libstub num-var lib) 0)
      (say 1 "elf: TODO " (dec (guest-ref libstub num-var lib)) " variables of " (text name len)))
    (dotimes (i nfunc 0)
      (let* ((nid (mem-read 32 (+ fnids (* 4 i))))
             (k (if (< module 0) -1 (hle-resolve module nid))))
        (when (< k 0)
          (setq k (hle-bind-unknown (if (< module 0) unknown-module module) nid)
                *elf-unknown* (+ *elf-unknown* 1))
          (when (< k 0) (return ldr-e-space)))
        (say 2 "  " (hex nid 8) " -> " (dec k))
        (mem-write 32 (+ fstubs (* 4 i)) (hle-opd-address k))
        (setq *elf-imports* (+ *elf-imports* 1))))))

(defun elf-bind-imports (start end)
  "bind every library of the libstub table [START, END) -> 0 or an error"
  (declare (type u32 start end))
  (let ((p start))
    (declare (type u32 p))
    (loop while (< p end) do
      (let ((size (guest-ref libstub size p)))
        (when (< size (guest-sizeof libstub)) (return-from elf-bind-imports ldr-e-format))
        (let ((r (elf-bind-library p)))
          (when (< r 0) (return-from elf-bind-imports r)))
        (setq *elf-libs* (+ *elf-libs* 1)
              p (+ p size))))
    0))

;;; ---- the executable -----------------------------------------------------------------------

(defun elf-check (elf size)
  "LDR-OK when the SIZE bytes at ELF are a 64-bit big-endian PPU ELF whose
   program headers lie inside it"
  (declare (type u32 elf size))
  (cond ((or (< size (guest-sizeof elf64-ehdr)) (/= (mem-read 32 elf) elf-magic)) ldr-e-format)
        ((or (/= (mem-read 8 (+ elf 4)) 2) (/= (mem-read 8 (+ elf 5)) 2)
             (/= (guest-ref elf64-ehdr machine elf) em-ppc64))
         ldr-e-unsupported)
        ((> (+ (guest-ref elf64-ehdr phoff elf)
               (* (guest-ref elf64-ehdr phnum elf) (guest-sizeof elf64-phdr)))
            size)
         ldr-e-format)
        (t ldr-ok)))

(defun elf-phdr (elf i)
  (declare (type u32 elf i))
  (+ elf (guest-ref elf64-ehdr phoff elf) (* i (guest-sizeof elf64-phdr))))

(defun elf-load-segments (elf size)
  (declare (type u32 elf size))
  (dotimes (i (guest-ref elf64-ehdr phnum elf) ldr-ok)
    (let* ((ph (elf-phdr elf i))
           (off (guest-ref elf64-phdr offset ph))
           (vaddr (guest-ref elf64-phdr vaddr ph))
           (filesz (guest-ref elf64-phdr filesz ph))
           (memsz (guest-ref elf64-phdr memsz ph)))
      (when (and (= (guest-ref elf64-phdr type ph) pt-load) (/= memsz 0))
        (when (or (> (+ off filesz) size) (> filesz memsz) (> (+ vaddr memsz) #x100000000))
          (return ldr-e-format))
        (guest-move vaddr (+ elf off) filesz)
        (guest-zero (+ vaddr filesz) (- memsz filesz))
        (setq *elf-low* (min *elf-low* vaddr)
              *elf-high* (max *elf-high* (wrap 32 (+ vaddr memsz -1))))
        (say 1 "elf: load " (hex vaddr 8) " size " (hex memsz 8) " flags " (hex (guest-ref elf64-phdr flags ph) 8))))))

(defun elf-read-params (elf size)
  "the TLS, process and PRX parameters -> the PRX parameter's address or 0"
  (declare (type u32 elf size))
  (let ((prx 0))
    (declare (type u32 prx))
    (dotimes (i (guest-ref elf64-ehdr phnum elf) prx)
      (let* ((ph (elf-phdr elf i))
             (type (guest-ref elf64-phdr type ph))
             (off (guest-ref elf64-phdr offset ph))
             (filesz (guest-ref elf64-phdr filesz ph)))
        (cond
          ((= type pt-tls)
           (setq *elf-tls-addr* (wrap 32 (guest-ref elf64-phdr vaddr ph))
                 *elf-tls-filesz* (wrap 32 filesz)
                 *elf-tls-memsz* (wrap 32 (guest-ref elf64-phdr memsz ph)))
           (say 1 "elf: tls " (hex *elf-tls-addr* 8) " file " (hex *elf-tls-filesz* 4)
                " mem " (hex *elf-tls-memsz* 4)))
          ((and (= type pt-proc-param) (>= filesz (guest-sizeof proc-param))
                (<= (+ off filesz) size))
           (let ((p (+ elf off)))
             (if (/= (guest-ref proc-param magic p) proc-param-magic)
                 (say 1 "elf: bad process parameter magic")
                 (let ((prio (guest-ref proc-param primary-prio p)))
                   (setq *proc-sdk-version* (guest-ref proc-param sdk-version p)
                         *process-sdk-version* *proc-sdk-version*
                         *proc-stack-size* (primary-stack-size (guest-ref proc-param primary-stacksize p))
                         *proc-malloc-pagesize* (guest-ref proc-param malloc-pagesize p))
                   (when (and (< prio 3072) (>= prio -512)) (setq *proc-prio* prio))
                   (say 1 "elf: sdk " (hex *proc-sdk-version* 8) " prio " (dec *proc-prio*)
                        " stack " (hex *proc-stack-size* 8) " malloc page " (hex *proc-malloc-pagesize* 8))))))
          ((and (= type pt-prx-param) (>= filesz (guest-sizeof prx-param))
                (<= (+ off filesz) size))
           (if (= (guest-ref prx-param magic (+ elf off)) prx-param-magic)
               (setq prx (+ elf off))
               (say 1 "elf: bad PRX parameter magic"))))))))

(defun ldr-load-elf (elf size)
  "load the executable of SIZE bytes at ELF and bind its imports -> 0 or an error"
  (declare (type u32 elf size))
  (elf-reset)
  (let ((r (elf-check elf size)))
    (when (< r 0) (return-from ldr-load-elf r)))
  (unless (= (guest-ref elf64-ehdr type elf) et-exec)
    (say 1 "elf: type " (hex (guest-ref elf64-ehdr type elf) 4) " is not an executable (TODO PRX)")
    (return-from ldr-load-elf ldr-e-unsupported))
  (let ((r (elf-load-segments elf size)))
    (when (< r 0) (return-from ldr-load-elf r)))
  (setq *elf-entry* (wrap 32 (guest-ref elf64-ehdr entry elf)))
  (let ((prx (elf-read-params elf size)))
    (when (/= prx 0)
      (let ((r (elf-bind-imports (guest-ref prx-param libstub-start prx)
                                 (guest-ref prx-param libstub-end prx))))
        (when (< r 0) (return-from ldr-load-elf r)))))
  (say 1 "elf: entry OPD " (hex *elf-entry* 8) " -> " (hex (mem-read 32 *elf-entry*) 8)
       " toc " (hex (mem-read 32 (+ *elf-entry* 4)) 8))
  (say 1 "elf: " (dec *elf-imports*) " imports from " (dec *elf-libs*) " libraries, "
       (dec *elf-unknown*) " not in the HLE")
  ldr-ok)

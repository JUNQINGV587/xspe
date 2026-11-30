;;;; elf.lisp - ELF64 executables: the header, program headers, loadable segments.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An ELF64 image in guest memory, in the guest's byte order. (elf-check
;;;; elf size machine) -> FMT-OK when the SIZE bytes at ELF are a 64-bit
;;;; ELF for MACHINE (its e_machine) whose program headers lie inside it;
;;;; (elf-phdr elf i) is program header I; (elf-load-segments elf size)
;;;; copies every PT_LOAD segment to its address and zeroes the rest of its
;;;; memory size, keeping the lowest and highest address loaded in
;;;; *ELF-LOW* and *ELF-HIGH*. What a machine's executables carry besides
;;;; (process parameters, imports) is its loader's (src/sys/<machine>/loader).

(in-package :lib)

(defconstant elf-magic #x7F454C46)            ; "\177ELF"
(defconstant pt-load 1)
(defconstant pt-tls 7)
(defconstant et-exec 2)
(defconstant em-ppc64 21)
(defconstant elf64-shdr-size #x40)

(define-guest-struct elf64-ehdr
  (ident u8 16) (type u16) (machine u16) (version u32) (entry u64) (phoff u64) (shoff u64)
  (flags u32) (ehsize u16) (phentsize u16) (phnum u16) (shentsize u16) (shnum u16) (shstrndx u16))

(define-guest-struct elf64-phdr
  (type u32) (flags u32) (offset u64) (vaddr u64) (paddr u64) (filesz u64) (memsz u64) (align u64))

(declaim (type u32 *elf-low* *elf-high*))
(defparameter *elf-low* 0)            ; the lowest and highest loaded address
(defparameter *elf-high* 0)

(defun elf-check (elf size machine)
  "FMT-OK when the SIZE bytes at ELF are a 64-bit big-endian ELF for
   MACHINE whose program headers lie inside it"
  (declare (type u32 elf size) (type u16 machine))
  (cond ((or (< size (guest-sizeof elf64-ehdr)) (/= (mem-read 32 elf) elf-magic)) fmt-e-format)
        ((or (/= (mem-read 8 (+ elf 4)) 2) (/= (mem-read 8 (+ elf 5)) 2)
             (/= (guest-ref elf64-ehdr machine elf) machine))
         fmt-e-unsupported)
        ((> (+ (guest-ref elf64-ehdr phoff elf)
               (* (guest-ref elf64-ehdr phnum elf) (guest-sizeof elf64-phdr)))
            size)
         fmt-e-format)
        (t fmt-ok)))

(defun elf-phdr (elf i)
  (declare (type u32 elf i))
  (+ elf (guest-ref elf64-ehdr phoff elf) (* i (guest-sizeof elf64-phdr))))

(defun elf-load-segments (elf size)
  (declare (type u32 elf size))
  (dotimes (i (guest-ref elf64-ehdr phnum elf) fmt-ok)
    (let* ((ph (elf-phdr elf i))
           (off (guest-ref elf64-phdr offset ph))
           (vaddr (guest-ref elf64-phdr vaddr ph))
           (filesz (guest-ref elf64-phdr filesz ph))
           (memsz (guest-ref elf64-phdr memsz ph)))
      (when (and (= (guest-ref elf64-phdr type ph) pt-load) (/= memsz 0))
        (when (or (> (+ off filesz) size) (> filesz memsz) (> (+ vaddr memsz) #x100000000))
          (return fmt-e-format))
        (guest-move vaddr (+ elf off) filesz)
        (guest-zero (+ vaddr filesz) (- memsz filesz))
        (setq *elf-low* (min *elf-low* vaddr)
              *elf-high* (max *elf-high* (wrap 32 (+ vaddr memsz -1))))
        (say 1 "elf: load " (hex vaddr 8) " size " (hex memsz 8) " flags " (hex (guest-ref elf64-phdr flags ph) 8))))))

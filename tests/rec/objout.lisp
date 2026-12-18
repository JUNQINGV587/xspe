;;;; objout.lisp - PE/COFF (coffout.lisp) and Mach-O 64 (machout.lisp) relocatable object writers over elfout's tables.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :elfout)

(defconstant +t-text+ #x100000)
(defconstant +t-data+ #x200000)
(defconstant +t-str+  #x300000)
(defconstant +t-name+ #x380000)
(defconstant +t-out+  #x400000)

(defun t-sym (name sec val size kind global)
  (loop for c across name for i from 0 do (mem-write 8 (+ +t-name+ i) (char-code c)))
  (elf-symbol +t-name+ (length name) sec val size kind global))

(defun t-u16 (ea) (logior (mem-read 8 ea) (ash (mem-read 8 (+ ea 1)) 8)))
(defun t-u32 (ea)
  (logior (mem-read 8 ea) (ash (mem-read 8 (+ ea 1)) 8)
          (ash (mem-read 8 (+ ea 2)) 16) (ash (mem-read 8 (+ ea 3)) 24)))
(defun t-u64 (ea) (logior (t-u32 ea) (ash (t-u32 (+ ea 4)) 32)))

(defun t-cstr (ea)
  (coerce (loop for i from 0 below 64
                for b = (mem-read 8 (+ ea i))
                until (= b 0)
                collect (code-char b))
          'string))

(defun build-sample (machine)
  (elf-reset +t-text+ +t-data+ +t-str+ #x10000 #x10000 #x10000 machine)
  ;; 16 bytes of .text, 16 bytes of .data, 64 bytes of .bss (16-aligned)
  (dotimes (i 16) (elf-text-byte (if (= machine +em-x86-64+) #x90 0)))
  (dotimes (i 16) (elf-data-byte i))
  (let ((bss-off (elf-bss 64 16))
        (s-ext (t-sym "host_add" +elf-undef+ 0 0 +elf-func+ 1))
        (s-fn  (t-sym "shortfn" +elf-text+ 0 16 +elf-func+ 1))
        (s-dat (t-sym "very_long_data_symbol" +elf-data+ 0 16 +elf-object+ 0)))
    (t-sym "bss_obj" +elf-bss+ bss-off 64 +elf-object+ 1)
    (if (= machine +em-x86-64+)
        (progn
          (elf-reloc +elf-text+ 4 s-ext +r-x86-64-plt32+ (ldb (byte 64 0) -4))
          (elf-reloc +elf-text+ 8 s-dat +r-x86-64-pc32+ (ldb (byte 64 0) 12))
          (elf-reloc +elf-data+ 0 s-fn  +r-x86-64-64+ 8))
        (progn
          (elf-reloc +elf-text+ 0 s-dat +r-aarch64-adr-prel-pg-hi21+ #x128)
          (elf-reloc +elf-text+ 4 s-dat +r-aarch64-add-abs-lo12-nc+ #x128)
          (elf-reloc +elf-text+ 8 s-ext +r-aarch64-call26+ 0)
          (elf-reloc +elf-data+ 0 s-fn  +r-aarch64-abs64+ 8)))))

(defun check-coff (label machine)
  (build-sample machine)
  (let* ((sz (coff-write +t-out+ #x40000))
         (m (t-u16 +t-out+))
         (nsec (t-u16 (+ +t-out+ 2)))
         (symoff (t-u32 (+ +t-out+ 8)))
         (nsyms (t-u32 (+ +t-out+ 12)))
         (toff (t-u32 (+ +t-out+ 20 20)))
         (trel-off (t-u32 (+ +t-out+ 20 24)))
         (tnrel (t-u16 (+ +t-out+ 20 32)))
         (doff (t-u32 (+ +t-out+ 60 20)))
         (drel-off (t-u32 (+ +t-out+ 60 24)))
         (dnrel (t-u16 (+ +t-out+ 60 32)))
         (stroff (+ symoff (* 18 nsyms)))
         (long-strx (t-u32 (+ +t-out+ symoff (* 18 2) 4))))
    (format t "coff ~A: ok=~A machine=0x~X nsec=~D nsyms=~D text-rel=~D data-rel=~D long-sym=~A~%"
            label (> sz 0) m nsec nsyms tnrel dnrel (t-cstr (+ +t-out+ stroff long-strx)))
    (dotimes (i tnrel)
      (let ((r (+ +t-out+ trel-off (* 10 i))))
        (format t "  text-rel[~D]: off=~D sym=~D type=~D~%"
                i (t-u32 r) (t-u32 (+ r 4)) (t-u16 (+ r 8)))))
    (dotimes (i dnrel)
      (let ((r (+ +t-out+ drel-off (* 10 i))))
        (format t "  data-rel[~D]: off=~D sym=~D type=~D inplace64=0x~X~%"
                i (t-u32 r) (t-u32 (+ r 4)) (t-u16 (+ r 8)) (t-u64 (+ +t-out+ doff (t-u32 r))))))
    (when (= machine +em-x86-64+)
      (format t "  x64-pc32-inplace=0x~X~%" (t-u32 (+ +t-out+ toff 8))))
    (when (= machine +em-aarch64+)
      (format t "  a64-adrp-word=0x~8,'0X a64-add-word=0x~8,'0X~%"
              (t-u32 (+ +t-out+ toff 0)) (t-u32 (+ +t-out+ toff 4))))))

(defun check-macho (label machine)
  (build-sample machine)
  (let* ((sz (macho-write +t-out+ #x40000))
         (magic (t-u32 +t-out+))
         (cpu (t-u32 (+ +t-out+ 4)))
         (ncmds (t-u32 (+ +t-out+ 16)))
         (trel-off (t-u32 (+ +t-out+ 104 56)))
         (tnrel (t-u32 (+ +t-out+ 104 60)))
         (drel-off (t-u32 (+ +t-out+ 184 56)))
         (dnrel (t-u32 (+ +t-out+ 184 60)))
         (symoff (t-u32 (+ +t-out+ 344 8)))
         (nsyms (t-u32 (+ +t-out+ 344 12)))
         (stroff (t-u32 (+ +t-out+ 344 16)))
         (s0-strx (t-u32 (+ +t-out+ symoff 0)))
         (s2-strx (t-u32 (+ +t-out+ symoff (* 16 2)))))
    (format t "macho ~A: ok=~A magic=0x~X cpu=0x~X ncmds=~D nsyms=~D text-rel=~D data-rel=~D syms=(~A,~A)~%"
            label (> sz 0) magic cpu ncmds nsyms tnrel dnrel
            (t-cstr (+ +t-out+ stroff s0-strx)) (t-cstr (+ +t-out+ stroff s2-strx)))
    (dotimes (i tnrel)
      (let* ((r (+ +t-out+ trel-off (* 8 i))) (w (t-u32 (+ r 4))))
        (format t "  text-rel[~D]: off=~D sym/add=0x~X pcrel=~D len=~D ext=~D type=~D~%"
                i (t-u32 r) (ldb (byte 24 0) w) (ldb (byte 1 24) w)
                (ldb (byte 2 25) w) (ldb (byte 1 27) w) (ldb (byte 4 28) w))))
    (dotimes (i dnrel)
      (let* ((r (+ +t-out+ drel-off (* 8 i))) (w (t-u32 (+ r 4))))
        (format t "  data-rel[~D]: off=~D sym/add=0x~X pcrel=~D len=~D ext=~D type=~D~%"
                i (t-u32 r) (ldb (byte 24 0) w) (ldb (byte 1 24) w)
                (ldb (byte 2 25) w) (ldb (byte 1 27) w) (ldb (byte 4 28) w))))))

(check-coff "x86-64" +em-x86-64+)
(check-coff "a64" +em-aarch64+)
(check-macho "x86-64" +em-x86-64+)
(check-macho "a64" +em-aarch64+)

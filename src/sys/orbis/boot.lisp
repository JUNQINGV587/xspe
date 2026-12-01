;;;; boot.lisp - a game's modules: its executable, the modules it ships, linked.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (orbis-load-game path len): PATH (LEN bytes) is a game's directory, or
;;;; its executable (a name ending in ".bin" or ".elf"). The executable
;;;; (eboot.bin) is module 0; the modules a game ships that the kernel
;;;; loads before the executable runs (its libc and Fios2: sce_module/
;;;; libc.prx and libSceFios2.prx, as libSceSysmodule's preload for
;;;; libkernel does, shadPS4's src/core/libraries/sysmodule [SHADPS4]) come
;;;; next, when the directory has them; then everything is linked
;;;; (link.lisp). Other modules the game ships are loaded when it asks
;;;; (sceSysmoduleLoadModule, sceKernelLoadStartModule). -> FMT-OK or an
;;;; error. *GAME-DIR* / *GAME-DIR-LEN* keep the directory (/app0).

(in-package :sys.orbis)

(declaim (type u64 *game-dir*) (type u32 *game-dir-len*))
(defparameter *game-dir* 0)
(defparameter *game-dir-len* 0)

(defun ends-with-p (ea len c1 c2 c3 c4)
  (declare (type u64 ea) (type u32 len) (type u8 c1 c2 c3 c4))
  (and (>= len 4) (= (mem-read 8 (+ ea (- len 4))) c1) (= (mem-read 8 (+ ea (- len 3))) c2)
       (= (mem-read 8 (+ ea (- len 2))) c3) (= (mem-read 8 (+ ea (- len 1))) c4)))

(defun module-say (m)
  (declare (type u32 m))
  (say 1 "orbis: module " (udec m) " " (text (wrap 32 (aref *mod-name* m)) (aref *mod-namelen* m))
       " at " (hex (aref *mod-base* m) 8) "-" (hex (aref *mod-end* m) 8)
       " entry " (hex (aref *mod-entry* m) 8) " type " (hex (aref *mod-type* m) 4)
       " tls " (hex (aref *mod-tls-memsz* m) 1)))

(defun load-shipped (dir len name-buf name-len)
  "load DIR/sce_module/<the NAME-LEN bytes at NAME-BUF> when it is there"
  (declare (type u64 dir name-buf) (type u32 len name-len))
  (let ((p (stage-alloc 1024)))
    (guest-move p (wrap 32 dir) len)
    (let ((n (+ len (put-literal (+ p len) "/sce_module/"))))
      (guest-move (+ p n) (wrap 32 name-buf) name-len)
      (let ((m (module-load p (+ n name-len))))
        (when (>= m 0) (module-say (wrap 32 m)))
        m))))

(defun orbis-load-game (path len)
  (declare (type u32 path len))
  (module-reset)
  (let* ((exe (or (ends-with-p path len 46 98 105 110) (ends-with-p path len 46 101 108 102)))
         (dir-len len) (buf (stage-alloc 2048)) (r 0))
    (declare (type u32 dir-len) (type (signed-byte 32) r))
    (when exe
      (setq dir-len 0)
      (dotimes (i len) (when (= (mem-read 8 (+ path i)) 47) (setq dir-len i))))
    ;; the game's directory, kept in the kernel's data
    (setq *game-dir* (+ +kdata-base+ (* +max-modules+ 256)) *game-dir-len* dir-len)
    (guest-move (wrap 32 *game-dir*) path dir-len)
    (guest-move buf path len)
    (let ((n (if exe len (+ len (put-literal (+ buf len) "/eboot.bin")))))
      (setq r (module-load buf n)))
    (if (< r 0)
        r
        (let ((name (stage-alloc 64)))
          (module-say 0)
          (load-shipped *game-dir* dir-len name (put-literal name "libc.prx"))
          (load-shipped *game-dir* dir-len name (put-literal name "libSceFios2.prx"))
          (link-all)
          (say 1 "orbis: " (udec *mod-count*) " modules, " (udec *exp-count*) " exports; imports: "
               (udec *link-lle*) " from modules, " (udec *link-hle*) " HLE, " (udec *link-unknown*)
               " unknown (" (udec *unk-count*) " functions)")
          fmt-ok))))

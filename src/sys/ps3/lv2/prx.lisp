;;;; prx.lisp - PRX modules: loading and starting them, the kernel's linker.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A game may load PRX modules of its own (a SELF wrapping an ELF of type
;;;; 0xFFA4) from its disc or its data, start them, and call the functions
;;;; they export through import stubs, as it calls the firmware's. LV2's part:
;;;;   _sys_prx_load_module (480)   the file, read whole through sys_fs into
;;;;                                staging, goes to PRX-LOAD-IMAGE, which the
;;;;                                loader defines (src/sys/ps3/loader/prx.lisp):
;;;;                                its segments in the PRX arena (alloc.lisp),
;;;;                                relocated, its module information read, its
;;;;                                own imports bound; -> the module's id
;;;;   _sys_prx_start_module (481)  command 1: the module's exports are linked
;;;;                                (below) and the option gets its module_start
;;;;                                OPD, or -1; command 2: module_start's result,
;;;;                                SYS_PRX_RESIDENT (0) keeps the module started,
;;;;                                another value stops it and is returned
;;;; and sysPrxForUser's sys_prx_load_module and sys_prx_start_module over
;;;; them; the latter calls module_start (args, argp) in the caller's thread,
;;;; through a tail call that returns into its own thunk, and stores what it
;;;; returns at RESULT. In an mle build the process runs the firmware's own
;;;; libraries, loaded through these syscalls ("The firmware's libraries",
;;;; below).
;;;;
;;;; Linking. A module's exported libraries (libent entries whose attributes
;;;; have bit 0) are linked when it starts into the import tables (libstub
;;;; entries) of the executable and of every module loaded: each stub slot
;;;; whose library name and FNID match takes the export's OPD address, in
;;;; place of the unbound entry the loader gave it. A module loaded later is
;;;; linked against the modules started before it. The management entry
;;;; (attribute 0x8000 without bit 0) holds module_start (NID 0xBC9A0086) and
;;;; module_stop (0xAB779874). Layouts, NIDs and codes: RPCS3's
;;;; Emu/Cell/PPUModule.cpp, lv2/sys_prx.cpp and Modules/sys_prx_.cpp (facts
;;;; only). Not modelled: unloading, stopping, fixed addresses (flags),
;;;; exported variables.

(in-package :sys.ps3.lv2)

(defconstant prx-max 64)                   ; modules loaded at once (a game in mle loads some 25 of the flash's)
(defconstant prx-seg-max 4)                ; PT_LOAD segments of a module
(defconstant prx-id-base #x23000000)       ; sys_prx_object's tag
(defconstant prx-nid-module-start #xBC9A0086)
(defconstant prx-nid-module-stop #xAB779874)
(defconstant prx-attr-library 1)
(defconstant prx-attr-management #x8000)

(defconstant cell_prx_error_error #x80011001)
(defconstant cell_prx_error_unknown_module #x8001112E)
(defconstant cell_prx_error_already_started #x80011133)
(defconstant cell_prx_error_unsupported_prx_type #x80011148)
(defconstant cell_prx_error_unsupported_elf_type #x80011901)
(defconstant cell_prx_error_unsupported_relocation_type #x80011905)
(defconstant sys_prx_resident 0)

;; a module's state
(defconstant prx-free 0)
(defconstant prx-loaded 1)
(defconstant prx-starting 2)
(defconstant prx-started 3)
(defconstant prx-stopped 4)

;; a libent (export) or libstub (import) entry: the two share the first words
(define-guest-struct prx-lib
  (size u8) (unk0 u8) (version u16) (attributes u16) (num-func u16) (num-var u16)
  (num-tlsvar u16) (info-hash u8) (info-tlshash u8) (unk1 u8 2) (name u32) (nids u32)
  (addrs u32))

(defconstant prx-lib-default-size #x2C)

(declaim (type (simple-array (unsigned-byte 8) (64)) *prx-state*)
         (type (simple-array (unsigned-byte 32) (64)) *prx-toc* *prx-exports* *prx-exports-end*
               *prx-imports* *prx-imports-end* *prx-start* *prx-stop* *prx-info*)
         (type (simple-array (unsigned-byte 32) (256)) *prx-seg*)
         (type (simple-array (unsigned-byte 32) (64)) *prx-call-lr* *prx-call-result*)
         (type (simple-array (unsigned-byte 8) (64)) *prx-call-slot*)
         (type (unsigned-byte 32) *prx-main-imports* *prx-main-imports-end*))
(defparameter *prx-state* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *prx-toc* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *prx-exports* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *prx-exports-end* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *prx-imports* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *prx-imports-end* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *prx-start* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *prx-stop* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
;; where each module's module information is (its name at 4, 28 bytes), 0 for a module with none
(defparameter *prx-info* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
;; module I's segment J at PRX-MAX... (* I PRX-SEG-MAX) + J: its address in the PRX arena, 0 for none
(defparameter *prx-seg* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
;; the executable's import table, which the loader gives (src/sys/ps3/loader/elf.lisp)
(defparameter *prx-main-imports* 0)
(defparameter *prx-main-imports-end* 0)
;; sys_prx_start_module waiting for module_start, by thread slot: the module + 1 (0: none),
;; where its caller returns, where the result goes
(defparameter *prx-call-slot* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *prx-call-lr* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *prx-call-result* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))

(defun prx-reset ()
  (arena-reset *prx-arena*)
  (setq *prx-main-imports* 0 *prx-main-imports-end* 0)
  (dotimes (i prx-max)
    (setf (aref *prx-state* i) prx-free (aref *prx-toc* i) 0 (aref *prx-exports* i) 0
          (aref *prx-exports-end* i) 0 (aref *prx-imports* i) 0 (aref *prx-imports-end* i) 0
          (aref *prx-start* i) 0 (aref *prx-stop* i) 0 (aref *prx-info* i) 0))
  (dotimes (i (* prx-max prx-seg-max)) (setf (aref *prx-seg* i) 0))
  (dotimes (i 64)
    (setf (aref *prx-call-slot* i) 0 (aref *prx-call-lr* i) 0 (aref *prx-call-result* i) 0)))

(defun prx-id (slot)
  (declare (type (unsigned-byte 32) slot))
  (logior prx-id-base (+ slot 1)))

(defun prx-slot (id)
  "the slot of a loaded module's ID, or PRX-MAX"
  (declare (type (unsigned-byte 32) id))
  (let ((s (- (logand id #xFFFFFF) 1)))
    (if (and (= (logand id #xFF000000) prx-id-base) (>= (logand id #xFFFFFF) 1) (< s prx-max)
             (/= (aref *prx-state* s) prx-free))
        s
        prx-max)))

(defconstant prx-arena-end #x10000000)    ; where the mmapper's areas may start (mmapper.lisp)

(defun prx-arena-place (high)
  "put the PRX arena above the executable, whose last byte is at HIGH, up to PRX-ARENA-END"
  (declare (type (unsigned-byte 32) high))
  (let ((base (* #x10000 (ceiling (+ high 1) #x10000))))
    (declare (type (unsigned-byte 32) base))
    (setf (arena-base *prx-arena*) base
          (arena-count *prx-arena*) (if (>= base prx-arena-end)
                                        0
                                        (min arena-max-granules (ash (- prx-arena-end base) -16))))
    (arena-reset *prx-arena*)))

(defun prx-count ()
  "the modules loaded (sys_process_get_number_of_object)"
  (let ((n 0))
    (dotimes (i prx-max n)
      (when (/= (aref *prx-state* i) prx-free) (setq n (+ n 1))))))

(defun prx-free-slot (slot)
  "give back module SLOT's segments and the slot"
  (declare (type (unsigned-byte 32) slot))
  (dotimes (j prx-seg-max)
    (let ((k (+ (* slot prx-seg-max) j)))
      (arena-free *prx-arena* (aref *prx-seg* k))
      (setf (aref *prx-seg* k) 0)))
  (setf (aref *prx-state* slot) prx-free (aref *prx-info* slot) 0))

;; Defined by the loader (src/sys/ps3/loader/prx.lisp), over the SELF and ELF
;; readers: the module image of SIZE bytes at IMAGE (staging) into SLOT -> CELL_OK
;; with the slot's segments, TOC, export and import tables and entries set and its
;; imports bound, or an error code. Calls from this file go through the symbol.
(declaim (notinline prx-load-image))
(defun prx-load-image (image size slot)
  (declare (type (unsigned-byte 32) image size slot) (ignore image size slot))
  cell_prx_error_unsupported_prx_type)

;;; ---- the linker ----------------------------------------------------------------------------

(defun prx-names-equal (a b)
  "T when the NUL-terminated guest strings at A and B are equal (up to 128 bytes)"
  (declare (type (unsigned-byte 32) a b))
  (dotimes (i 128 t)
    (let ((x (mem-read 8 (+ a i))))
      (when (/= x (mem-read 8 (+ b i))) (return nil))
      (when (= x 0) (return t)))))

(defun prx-lib-next (p)
  (declare (type (unsigned-byte 32) p))
  (let ((size (guest-ref prx-lib size p)))
    (+ p (if (= size 0) prx-lib-default-size size))))

(defun prx-link-library (lib table end)
  "write the OPD addresses of the exported library at libent LIB into the
   stub slots of the same library and FNIDs in the libstub table [TABLE, END)
   -> the slots written"
  (declare (type (unsigned-byte 32) lib table end))
  (let ((p table) (n 0)
        (name (guest-ref prx-lib name lib)) (nids (guest-ref prx-lib nids lib))
        (addrs (guest-ref prx-lib addrs lib)) (nfunc (guest-ref prx-lib num-func lib)))
    (declare (type (unsigned-byte 32) p n))
    (loop while (< p end) do
      (when (prx-names-equal (guest-ref prx-lib name p) name)
        (let ((fnids (guest-ref prx-lib nids p)) (fstubs (guest-ref prx-lib addrs p)))
          (when (/= (guest-ref prx-lib num-var p) 0)
            (lib:say 1 "prx: TODO " (udec (guest-ref prx-lib num-var p)) " variables imported from "
                     (text name (lib:cstr-len name 128)) " are not linked"))
          (dotimes (j (guest-ref prx-lib num-func p))
            (let ((fnid (mem-read 32 (+ fnids (* 4 j)))))
              (dotimes (k nfunc)
                (when (= (mem-read 32 (+ nids (* 4 k))) fnid)
                  (mem-write 32 (+ fstubs (* 4 j)) (mem-read 32 (+ addrs (* 4 k))))
                  (setq n (+ n 1))
                  (return nil)))))))
      (setq p (prx-lib-next p)))
    n))

(defun prx-link-exports (slot table end)
  "link every library module SLOT exports into the libstub table [TABLE, END) -> the slots written"
  (declare (type (unsigned-byte 32) slot table end))
  (let ((p (aref *prx-exports* slot)) (n 0))
    (declare (type (unsigned-byte 32) p n))
    (loop while (< p (aref *prx-exports-end* slot)) do
      (when (logbitp 0 (guest-ref prx-lib attributes p))
        (setq n (+ n (prx-link-library p table end))))
      (setq p (prx-lib-next p)))
    n))

(defun prx-link-started-into (slot)
  "link the modules started before module SLOT into its import table (the loader calls this)"
  (declare (type (unsigned-byte 32) slot))
  (dotimes (i prx-max)
    (when (= (aref *prx-state* i) prx-started)
      (prx-link-exports i (aref *prx-imports* slot) (aref *prx-imports-end* slot)))))

;;; ---- unlinking: a module that does not stay resident ------------------------------------------
;;; Its exports leave the stub slots they took: a slot goes to the same function of another started
;;; module, else back to the HLE's binding, the function or its unknown NID's entry, as the loader
;;; binds an import (src/sys/ps3/loader/elf.lisp).

(defconstant prx-unknown-library #xFFFF)   ; the module index an unknown library's NIDs are bound under

(defun prx-find-export (name fnid except)
  "the OPD address of function FNID of the library named at NAME that a started module other than
   EXCEPT exports, or 0"
  (declare (type (unsigned-byte 32) name fnid except))
  (dotimes (i prx-max 0)
    (when (and (/= i except) (= (aref *prx-state* i) prx-started))
      (let ((p (aref *prx-exports* i)))
        (declare (type (unsigned-byte 32) p))
        (loop while (< p (aref *prx-exports-end* i)) do
          (when (and (logbitp 0 (guest-ref prx-lib attributes p)) (prx-names-equal (guest-ref prx-lib name p) name))
            (let ((nids (guest-ref prx-lib nids p)) (addrs (guest-ref prx-lib addrs p)))
              (dotimes (k (guest-ref prx-lib num-func p))
                (when (= (mem-read 32 (+ nids (* 4 k))) fnid)
                  (return-from prx-find-export (mem-read 32 (+ addrs (* 4 k))))))))
          (setq p (prx-lib-next p)))))))

(defun prx-unlink-library (slot lib table end)
  "give back the stub slots of the libstub table [TABLE, END) that hold an export of the library at
   module SLOT's libent LIB -> the slots given back"
  (declare (type (unsigned-byte 32) slot lib table end))
  (let ((p table) (n 0)
        (name (guest-ref prx-lib name lib)) (nids (guest-ref prx-lib nids lib))
        (addrs (guest-ref prx-lib addrs lib)) (nfunc (guest-ref prx-lib num-func lib)))
    (declare (type (unsigned-byte 32) p n))
    (loop while (< p end) do
      (when (prx-names-equal (guest-ref prx-lib name p) name)
        (let ((fnids (guest-ref prx-lib nids p)) (fstubs (guest-ref prx-lib addrs p))
              (module (hle-find-module name (lib:cstr-len name 128))))
          (dotimes (j (guest-ref prx-lib num-func p))
            (let ((fnid (mem-read 32 (+ fnids (* 4 j)))) (at (+ fstubs (* 4 j))))
              (dotimes (k nfunc)
                (when (and (= (mem-read 32 (+ nids (* 4 k))) fnid) (= (mem-read 32 at) (mem-read 32 (+ addrs (* 4 k)))))
                  (let ((other (prx-find-export name fnid slot))
                        (h (if (< module 0) -1 (hle-resolve module fnid))))
                    (when (and (= other 0) (< h 0))
                      (setq h (hle-bind-unknown (if (< module 0) prx-unknown-library module) fnid)))
                    (cond ((/= other 0) (mem-write 32 at other))
                          ((>= h 0) (mem-write 32 at (hle-opd-address h)))
                          (t (lib:say 1 "prx: no room for one more unknown NID: the slot at " (hex at 8)
                                      " keeps the export of module " (hex (prx-id slot) 8) ", which is unloaded"))))
                  (setq n (+ n 1))
                  (return nil)))))))
      (setq p (prx-lib-next p)))
    n))

(defun prx-unlink-exports (slot)
  "give back every stub slot module SLOT's exports took, in the executable's import table and every
   other module's -> the slots given back"
  (declare (type (unsigned-byte 32) slot))
  (let ((p (aref *prx-exports* slot)) (n 0))
    (declare (type (unsigned-byte 32) p n))
    (loop while (< p (aref *prx-exports-end* slot)) do
      (when (logbitp 0 (guest-ref prx-lib attributes p))
        (setq n (+ n (prx-unlink-library slot p *prx-main-imports* *prx-main-imports-end*)))
        (dotimes (i prx-max)
          (when (and (/= i slot) (/= (aref *prx-state* i) prx-free))
            (setq n (+ n (prx-unlink-library slot p (aref *prx-imports* i) (aref *prx-imports-end* i)))))))
      (setq p (prx-lib-next p)))
    n))

;;; ---- starting -------------------------------------------------------------------------------

(defun prx-start-begin (slot)
  "command 1 of _sys_prx_start_module: SLOT starts and its exports are linked -> CELL_OK or an error"
  (declare (type (unsigned-byte 32) slot))
  (cond ((= slot prx-max) cell_esrch)
        ((/= (aref *prx-state* slot) prx-loaded)
         (if (= (aref *prx-state* slot) prx-started) cell_prx_error_already_started cell_prx_error_error))
        (t
         (setf (aref *prx-state* slot) prx-starting)
         (let ((n (prx-link-exports slot *prx-main-imports* *prx-main-imports-end*)))
           (declare (type (unsigned-byte 32) n))
           (dotimes (i prx-max)
             (when (and (/= i slot) (/= (aref *prx-state* i) prx-free))
               (setq n (+ n (prx-link-exports slot (aref *prx-imports* i) (aref *prx-imports-end* i))))))
           (lib:say 1 "prx: module " (hex (prx-id slot) 8) " starts, " (udec n) " import slots linked to it"))
         cell_ok)))

(defun prx-start-end (slot res)
  "command 2: module_start of SLOT returned RES -> CELL_OK, or RES when it does not stay resident: then
   its exports leave the slots they took and it is unloaded, as LV2 does ([RPCS3] sys_prx.cpp)"
  (declare (type (unsigned-byte 32) slot res))
  (if (= res sys_prx_resident)
      (progn (setf (aref *prx-state* slot) prx-started) cell_ok)
      (let ((n (progn (setf (aref *prx-state* slot) prx-stopped) (prx-unlink-exports slot))))
        (declare (type (unsigned-byte 32) n))
        (lib:say 1 "prx: module " (hex (prx-id slot) 8) "'s module_start returned " (hex res 8)
                 ": it does not stay resident, unloaded, " (udec n) " import slots given back")
        (prx-free-slot slot)
        res)))

;;; ---- the firmware's libraries (mle) ---------------------------------------------------------------
;;;; An mle build runs the firmware's own libraries (src/sys/ps3/machine.cmake): the boot loads
;;;; liblv2.sprx from the flash's sys/external and enters the process through its start
;;;; (PRX-BOOT-LIBLV2, src/sys/ps3/loader/boot.lisp), and liblv2 loads the others through
;;;; _sys_prx_load_module, as on the console; a started module's exports take the import slots that
;;;; name them, the HLE's binding included (the firmware's export wins). A module of the flash that the
;;;; console's system software or hardware answers, which xspe does not run or model under it, stays
;;;; xspe's: _sys_prx_load_module of its file gives a module with nothing in it and no module_start,
;;;; so the HLE's binding of the imports that name its libraries holds. Those files:
;;;;   libsysutil*.sprx              the system software's services (the video out and its
;;;;                                 configuration, callbacks, dialogs, save and game data, trophies,
;;;;                                 NP): the system software that answers them is not run
;;;;   libgcm_sys.sprx               the RSX's driver: the RSX is answered at cellGcmSys (gcmsys.lisp)
;;;;   libaudio.sprx                 the audio out (audio.lisp)
;;;;   libio.sprx                    the pads, keyboard and mouse (pad.lisp, kbmouse.lisp)
;;;;   libfs.sprx                    the files (fs.lisp, fsdir.lisp)
;;;;   libnet.sprx, libnetctl.sprx   the network (net.lisp)
;;;;   libcamera.sprx, libgem.sprx, libmic.sprx   the camera, the motion controller, the microphone
;;;; (xspe #535's answer (b), provisional: the firmware's export wins, xspe's library is kept for what
;;;; needs the host). The list is *PRX-HOST-MODULES* and *PRX-HOST-PREFIXES*. An hle build changes
;;;; nothing here: it loads what the game asks, and its cellSysmodule loads nothing.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *prx-flash-dir* "/dev_flash/sys/external/")
  (defparameter *prx-host-modules*
    '("libgcm_sys.sprx" "libaudio.sprx" "libio.sprx" "libfs.sprx" "libnet.sprx" "libnetctl.sprx"
      "libcamera.sprx" "libgem.sprx" "libmic.sprx"))
  (defparameter *prx-host-prefixes* '("libsysutil"))
  (defparameter *prx-liblv2* "/dev_flash/sys/external/liblv2.sprx"))

;; T in an mle build: the firmware's libraries run (a constant; a program with no build model, as the
;; tests are, is the PS3's default, hle)
(defmacro prx-mle-p () (if (eq (build-value :mode :hle) :mle) t nil))

;; T when the LEN-byte file name at EA is one of *PRX-HOST-MODULES* or starts with a prefix of
;; *PRX-HOST-PREFIXES*
(defmacro prx-host-named (ea len)
  (let ((e (gensym "EA")) (n (gensym "LEN")))
    `(let ((,e ,ea) (,n ,len))
       (declare (ignorable ,e ,n))
       (or ,@(loop for name in *prx-host-modules*
                   collect `(and (= ,n ,(length name)) (guest-bytes= ,e ,name)))
           ,@(loop for pre in *prx-host-prefixes*
                   collect `(and (> ,n ,(length pre)) (guest-bytes= ,e ,pre)))))))

(defmacro prx-flash-dir-len () (length *prx-flash-dir*))
(defmacro prx-flash-dir-p (ea) `(guest-bytes= ,ea ,*prx-flash-dir*))
(defmacro prx-write-liblv2-path (ea) `(guest-write-literal ,ea ,*prx-liblv2*))

(defun prx-host-module-p (path len)
  "T when the LEN-byte guest PATH names a module of the flash's sys/external that stays xspe's in
   an mle build"
  (declare (type (unsigned-byte 32) path len))
  (and (> len (prx-flash-dir-len))
       (prx-flash-dir-p path)
       (prx-host-named (+ path (prx-flash-dir-len)) (- len (prx-flash-dir-len)))))

(defun prx-take-host-module (path len slot)
  "module SLOT for the host's module at the LEN-byte guest PATH: loaded, nothing in it -> its id"
  (declare (type (unsigned-byte 32) path len slot))
  (setf (aref *prx-state* slot) prx-loaded (aref *prx-toc* slot) 0
        (aref *prx-exports* slot) 0 (aref *prx-exports-end* slot) 0
        (aref *prx-imports* slot) 0 (aref *prx-imports-end* slot) 0
        (aref *prx-start* slot) 0 (aref *prx-stop* slot) 0 (aref *prx-info* slot) 0)
  (lib:say 1 "prx: " (text path len) " stays xspe's (mle: the host answers its libraries): module "
           (hex (prx-id slot) 8) " with nothing in it")
  (prx-id slot))

;;; ---- the syscalls -----------------------------------------------------------------------------

(defun prx-read-file (cpu path)
  "the file at the guest PATH, read whole into staging -> its address, with its size in
   the scratch's word 2, or 0 with the sys_fs error in the scratch's word 0"
  (declare (type ppu cpu) (type (unsigned-byte 32) path))
  (let* ((w (prx-scratch))
         (e (call-lv2 "sys_fs_open" cpu path cell_fs_o_rdonly w 0 0 0)))
    (when (/= e cell_ok)
      (mem-write 32 w e)
      (return-from prx-read-file 0))
    (let* ((fd (mem-read 32 w))
           (e2 (call-lv2 "sys_fs_lseek" cpu fd 0 cell_fs_seek_end (+ w 8)))
           (size (if (= e2 cell_ok) (mem-read 64 (+ w 8)) 0))
           (buf (if (and (= e2 cell_ok) (> size 0) (< size #x10000000)) (lib:stage-alloc (wrap 32 size)) 0))
           (got 0))
      (declare (type (unsigned-byte 64) got))
      (when (/= buf 0)
        (call-lv2 "sys_fs_lseek" cpu fd 0 0 (+ w 8))
        (loop while (< got size) do
          (let ((r (call-lv2 "sys_fs_read" cpu fd (wrap 32 (+ buf got)) (- size got) (+ w 8))))
            (when (or (/= r cell_ok) (= (mem-read 64 (+ w 8)) 0)) (return nil))
            (setq got (+ got (mem-read 64 (+ w 8)))))))
      (call-lv2 "sys_fs_close" cpu fd)
      (cond ((/= e2 cell_ok) (mem-write 32 w e2) 0)
            ((or (= buf 0) (< got size)) (mem-write 32 w cell_enomem) 0)
            (t (mem-write 32 (+ w 8) (wrap 32 size)) buf)))))

(defun prx-load-module (cpu path flags)
  "_sys_prx_load_module of the module file at the guest PATH -> the module's id, or an error"
  (declare (type ppu cpu) (type (unsigned-byte 32) path) (type (unsigned-byte 64) flags))
  (when (= path 0) (return-from prx-load-module cell_efault))
  (unless (= flags 0)
    (lib:say 1 "prx: _sys_prx_load_module of " (text path (guest-strnlen path 1024)) " with flags "
             (hex flags 16) ": only flags 0 are modelled, refused")
    (return-from prx-load-module cell_einval))
  (let ((slot prx-max) (len (guest-strnlen path 1024)))
    (declare (type (unsigned-byte 32) slot len))
    (dotimes (i prx-max)
      (when (and (= slot prx-max) (= (aref *prx-state* i) prx-free)) (setq slot i)))
    (when (= slot prx-max)
      (lib:say 1 "prx: " (udec prx-max) " modules are loaded already: " (text path len) " refused")
      (return-from prx-load-module cell_enomem))
    (when (and (prx-mle-p) (prx-host-module-p path len))
      (return-from prx-load-module (prx-take-host-module path len slot)))
    (let* ((mark lib::*stage-top*)
           (image (prx-read-file cpu path))
           (r (if (= image 0)
                  (mem-read 32 (prx-scratch))
                  (prx-load-image image (mem-read 32 (+ (prx-scratch) 8)) slot))))
      (setq lib::*stage-top* mark)
      (cond ((/= r cell_ok)
             (prx-free-slot slot)
             (lib:say 1 "prx: " (text path len) " is not loaded: " (hex r 8))
             r)
            (t
             (setf (aref *prx-state* slot) prx-loaded)
             (lib:say 1 "prx: " (text path len) " is module " (hex (prx-id slot) 8)
                      " at " (hex (aref *prx-seg* (* slot prx-seg-max)) 8))
             (prx-id slot))))))

(deflv2 480 "_sys_prx_load_module" ((path u32) (flags u64) (opt u32))
  (prx-load-module cpu path flags))

(defun prx-boot-liblv2 (cpu)
  "mle: the firmware's liblv2.sprx, loaded for the process's start and started without its
   module_start (the process enters through it), its exports linked into the executable's imports
   (the executable is loaded and *PRX-MAIN-IMPORTS* set) -> its start OPD (the process's entry), or 0
   with the reason said"
  (declare (type ppu cpu))
  (let* ((p (lib:stage-alloc 64))
         (id (progn (prx-write-liblv2-path p) (prx-load-module cpu p 0)))
         (slot (prx-slot id)))
    (declare (type (unsigned-byte 32) p id slot))
    (cond ((and (= slot prx-max) (or (= id cell_enoent) (= id cell_enotmounted)))
           (lib:say 1 "boot: an mle build starts the process in the firmware's liblv2.sprx, and "
                    (text p (guest-strnlen p 64)) " is not there (" (hex id 8)
                    "): give a firmware dump's dev_flash with --flash DIR")
           0)
          ((= slot prx-max)
           (lib:say 1 "boot: an mle build starts the process in the firmware's liblv2.sprx, and "
                    (text p (guest-strnlen p 64)) " did not load (" (hex id 8) ")")
           0)
          ((= (aref *prx-start* slot) 0)
           (lib:say 1 "boot: " (text p (guest-strnlen p 64)) " has no start (module_start) to enter the process through")
           0)
          (t
           (prx-start-begin slot)
           (prx-start-end slot sys_prx_resident)
           (lib:say 1 "boot: the process enters through liblv2.sprx's start " (hex (aref *prx-start* slot) 8))
           (aref *prx-start* slot)))))

;; The process registers its executable with the kernel (liblv2 does it at its start): its import
;; stubs, which later modules' exports are linked into, and an error handler for a call through one
;; that nothing exports. The option, by its size (u64 at 0): 0x1C or 0x20, the TOC (u32 at 8) and its
;; size (12), the stubs (16) and their size (20), the handler (24); 0x30, a type (u64 at 8; bit 0
;; registers a fixed ELF's entries and stubs, the system software's alone: CELL_PRX_ERROR_ELF_IS_REGISTERED
;; for a game), the entries (24) and their size (28), the stubs (32) and their size (36), the handler
;; (40). xspe links into the executable's stubs from its boot (*PRX-MAIN-IMPORTS*, the loader's); other
;; stubs are said, not linked into. The handler is kept by no one: a call through an unlinked stub is
;; the HLE's unknown NID. Layouts and codes: RPCS3's lv2/sys_prx.h (facts only).
(defconstant cell_prx_error_elf_is_registered #x80011910)

(deflv2 484 "_sys_prx_register_module" ((name u32) (opt u32))
  (when (= opt 0) (return-from hle cell_einval))
  (let* ((size (mem-read 64 opt))
         (old (or (= size #x1C) (= size #x20)))
         (stubs (cond (old (mem-read 32 (+ opt 16))) ((= size #x30) (mem-read 32 (+ opt 32))) (t 0)))
         (stubs-size (cond (old (mem-read 32 (+ opt 20))) ((= size #x30) (mem-read 32 (+ opt 36))) (t 0)))
         (handler (cond (old (mem-read 32 (+ opt 24))) ((= size #x30) (mem-read 32 (+ opt 40))) (t 0))))
    (declare (type (unsigned-byte 64) size) (type (unsigned-byte 32) stubs stubs-size handler))
    (cond ((not (or old (= size #x30)))
           (lib:say 1 "prx: _sys_prx_register_module's option is " (hex size 16)
                    " bytes, none of 0x1C, 0x20 and 0x30: CELL_EINVAL")
           cell_einval)
          ((and (= size #x30) (logbitp 0 (mem-read 64 (+ opt 8))))
           cell_prx_error_elf_is_registered)
          (t
           (unless (or (= stubs-size 0)
                       (and (= stubs *prx-main-imports*) (= (+ stubs stubs-size) *prx-main-imports-end*)))
             (lib:say 1 "prx: _sys_prx_register_module of the stubs " (hex stubs 8) "+" (hex stubs-size 8)
                      ", not the executable's " (hex *prx-main-imports* 8) ".." (hex *prx-main-imports-end* 8)
                      ": modules started later are not linked into them"))
           (when (/= handler 0)
             (lib:say 2 "prx: _sys_prx_register_module's error handler " (hex handler 8)
                      " is kept by no one: a call through an unlinked stub is the HLE's unknown NID"))
           cell_ok))))

;; The id of the loaded module whose module information names it NAME (28 bytes at most, as the
;; module information holds it), or CELL_PRX_ERROR_UNKNOWN_MODULE; a module the host answers in mle has
;; no module information and no name ([RPCS3] sys_prx.cpp, facts only).
(deflv2 496 "_sys_prx_get_module_id_by_name" ((name u32) (flags u64) (opt u32))
  (when (= name 0) (return-from hle cell_einval))
  (dotimes (i prx-max)
    (let ((info (aref *prx-info* i)))
      (when (and (/= (aref *prx-state* i) prx-free) (/= info 0)
                 (dotimes (k 28 t)
                   (let ((c (mem-read 8 (+ name k))))
                     (when (/= c (mem-read 8 (+ info 4 k))) (return nil))
                     (when (= c 0) (return t)))))
        (return-from hle (prx-id i)))))
  (lib:say 2 "prx: _sys_prx_get_module_id_by_name: no module " (text name (guest-strnlen name 28)) " is loaded")
  cell_prx_error_unknown_module)

;; the option of _sys_prx_start_module: size, cmd, entry, res, entry2 (u64 each)
(deflv2 481 "_sys_prx_start_module" ((id u32) (flags u64) (opt u32))
  (let ((slot (prx-slot id)))
    (cond ((or (= id 0) (= opt 0)) cell_einval)
          ((= slot prx-max) cell_esrch)
          (t (case (logand (mem-read 64 (+ opt 8)) #xF)
               (1 (let ((r (prx-start-begin slot)))
                    (when (= r cell_ok)
                      (mem-write 64 (+ opt 16) (if (= (aref *prx-start* slot) 0)
                                                   #xFFFFFFFFFFFFFFFF
                                                   (aref *prx-start* slot))))
                    r))
               (2 (prx-start-end slot (wrap 32 (mem-read 64 (+ opt 24)))))
               (t cell_prx_error_error))))))

(defhle "sysPrxForUser" "sys_prx_load_module" ((path u32) (flags u64) (opt u32))
  (call-lv2 "_sys_prx_load_module" cpu path flags opt))

;; Called again through its thunk when module_start returns, its result in r3.
(defhle "sysPrxForUser" "sys_prx_start_module"
    ((id u32) (args u32) (argp u32) (result u32) (flags u64) (opt u32))
  (:returns void)
  (let ((th *thr-current*))
    (if (/= (aref *prx-call-slot* th) 0)
        (let ((slot (- (aref *prx-call-slot* th) 1)) (res (wrap 32 (hle-gpr cpu 3))))
          (setf (aref *prx-call-slot* th) 0)
          (mem-write 32 (aref *prx-call-result* th) res)
          (prx-start-end slot res)
          (setf (ppu-npc cpu) (aref *prx-call-lr* th) (hle-gpr cpu 3) cell_ok))
        (let* ((slot (prx-slot id))
               (r (if (= result 0) cell_einval (prx-start-begin slot))))
          (cond ((/= r cell_ok) (setf (hle-gpr cpu 3) (wrap 64 (sext 32 r))))
                ((= (aref *prx-start* slot) 0)
                 (mem-write 32 result 0)
                 (prx-start-end slot 0)
                 (setf (hle-gpr cpu 3) cell_ok))
                (t
                 (setf (aref *prx-call-slot* th) (+ slot 1)
                       (aref *prx-call-lr* th) (wrap 32 (ppu-lr cpu))
                       (aref *prx-call-result* th) result)
                 (hle-tail-call cpu (aref *prx-start* slot)
                                (hle-thunk-address (hle-index "sysPrxForUser" "sys_prx_start_module"))
                                args argp)))))))

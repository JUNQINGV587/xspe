;;;; link.lisp - SWF loading, ABC linking, AVM1/AVM2 initialization, and HLE hooks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :sys.flash)

;;; guest memory regions
(defconstant +rt-swf+ #x00400000)
(defconstant +rt-swf-room+ #x02000000)      ; 32 MiB raw SWF
(defconstant +rt-body+ #x02400000)
(defconstant +rt-body-room+ #x04000000)     ; 64 MiB decompressed body
(defconstant +rt-swfix+ #x06400000)
(defconstant +rt-swfix-room+ #x00400000)    ; 4 MiB SWF tag index
(defconstant +rt-abcix+ #x06800000)
(defconstant +rt-abcix-room+ #x01000000)    ; 16 MiB ABC index
(defconstant +rt-heap+ #x08000000)
(defconstant +rt-heap-end+ #x10000000)      ; 128 MiB guest VM heap

;;; active VM kind
(defconstant +vm-none+ 0)
(defconstant +vm-avm1+ 1)
(defconstant +vm-avm2+ 2)

;;; runtime stop reasons
(defconstant +rt-ok+ 0)
(defconstant +rt-format+ 1)
(defconstant +rt-unsupported+ 2)
(defconstant +rt-no-code+ 3)
(defconstant +rt-no-global+ 4)
(defconstant +rt-no-method+ 5)
(defconstant +rt-no-prop+ 6)
(defconstant +rt-no-class+ 7)
(defconstant +rt-no-api+ 8)
(defconstant +rt-refused+ 9)
(defconstant +rt-illegal+ 10)
(defconstant +rt-pending+ 11)
(defconstant +rt-no-heap+ 12)
(defconstant +rt-budget+ 13)
(defconstant +rt-lzma+ 14)

(defvar *rt-avm1* (isa.avm1:make-avm1))
(defvar *rt-avm2* (isa.avm2:make-avm2))
(declaim (type isa.avm1:avm1 *rt-avm1*) (type isa.avm2:avm2 *rt-avm2*))
(declaim (type u32 *rt-vm* *rt-stop* *rt-arg* *rt-swf-bytes* *rt-name-ea* *rt-name-len* *rt-init-len*))
(defparameter *rt-vm* 0)
(defparameter *rt-stop* 0)
(defparameter *rt-arg* 0)
(defparameter *rt-swf-bytes* 0)
(defparameter *rt-name-ea* 0)
(defparameter *rt-name-len* 0)
(defparameter *rt-init-len* 0)

(defmacro stop (why arg) `(progn (setq *rt-stop* ,why *rt-arg* ,arg) 0))

;;; ---- HLE hooks (hle/flash.lisp defines them again in hle mode) ----------------

(declaim (notinline hle-avm1-start hle-avm1-resolve hle-avm1-native
                    hle-avm2-start hle-avm2-find hle-avm2-call hle-avm2-get hle-avm2-set
                    hle-avm2-coerce-s))

(defun hle-avm1-start (cpu) (declare (type isa.avm1:avm1 cpu) (ignorable cpu)) 1)
(defun hle-avm1-resolve (cpu name-ea)
  (declare (type isa.avm1:avm1 cpu) (type u32 name-ea) (ignorable cpu name-ea))
  0)
(defun hle-avm1-native (cpu kind)
  (declare (type isa.avm1:avm1 cpu) (type u32 kind) (ignorable cpu kind))
  0)

(defun hle-avm2-start (cpu) (declare (type isa.avm2:avm2 cpu) (ignorable cpu)) 1)
(defun hle-avm2-find (cpu name-ea name-len)
  (declare (type isa.avm2:avm2 cpu) (type u32 name-ea name-len) (ignorable cpu name-ea name-len))
  0)
(defun hle-avm2-call (cpu rtag rval name-ea name-len nargs retp)
  (declare (type isa.avm2:avm2 cpu) (type u8 rtag) (type u64 rval)
           (type u32 name-ea name-len nargs retp)
           (ignorable cpu rtag rval name-ea name-len nargs retp))
  0)
(defun hle-avm2-get (cpu rtag rval name-ea name-len)
  (declare (type isa.avm2:avm2 cpu) (type u8 rtag) (type u64 rval)
           (type u32 name-ea name-len) (ignorable cpu rtag rval name-ea name-len))
  0)
(defun hle-avm2-set (cpu rtag rval name-ea name-len vtag vval)
  (declare (type isa.avm2:avm2 cpu) (type u8 rtag vtag) (type u64 rval vval)
           (type u32 name-ea name-len) (ignorable cpu rtag rval name-ea name-len vtag vval))
  0)
(defun hle-avm2-coerce-s (cpu tag val)
  (declare (type isa.avm2:avm2 cpu) (type u8 tag) (type u64 val) (ignorable cpu tag val))
  0)

(defun set-stop-name (ea len)
  (declare (type u32 ea len))
  (setq *rt-name-ea* ea *rt-name-len* len))

(defun rt-find-init-action ()
  "find first DoInitAction (tag 59) payload after its 2-byte sprite ID -> ea (sets *RT-INIT-LEN*)"
  (setq *rt-init-len* 0)
  (let ((ntags (mem-read 32 (+ +rt-swfix+ swf-ix-ntags))))
    (declare (type u32 ntags))
    (dotimes (k ntags 0)
      (let* ((rec (swf-tag-at +rt-swfix+ k))
             (tt (mem-read 32 (+ rec swf-t-type)))
             (ea (mem-read 32 (+ rec swf-t-ea)))
             (len (mem-read 32 (+ rec swf-t-len))))
        (declare (type u32 rec tt ea len))
        (when (and (= tt swf-tag-do-init-action) (> len 2))
          (setq *rt-init-len* (- len 2))
          (return-from rt-find-init-action (+ ea 2)))))))

(defun rt-load (size)
  "parse SWF of SIZE bytes at +RT-SWF+ and select AVM1 or AVM2 -> 1 or 0"
  (declare (type u32 size))
  (setq *rt-vm* +vm-none+ *rt-stop* +rt-ok+ *rt-arg* 0 *rt-swf-bytes* size
        *rt-name-ea* 0 *rt-name-len* 0)
  (let ((rc (swf-parse +rt-swf+ size +rt-body+ +rt-body-room+ +rt-swfix+ +rt-swfix-room+)))
    (declare (type s32 rc))
    ;; the one container swf-parse cannot read is ZWS: said as such, with the SWF's version
    (cond ((= rc fmt-e-unsupported) (return-from rt-load (stop +rt-lzma+ (mem-read 8 (+ +rt-swf+ 3)))))
          ((/= rc fmt-ok) (return-from rt-load (stop +rt-format+ (wrap 32 rc))))))
  (let ((ver (mem-read 32 (+ +rt-swfix+ swf-ix-ver)))
        (comp (mem-read 32 (+ +rt-swfix+ swf-ix-comp)))
        (frames (mem-read 32 (+ +rt-swfix+ swf-ix-frames)))
        (fps (ash (mem-read 32 (+ +rt-swfix+ swf-ix-fps)) -8))
        (ntags (mem-read 32 (+ +rt-swfix+ swf-ix-ntags)))
        (abc-cnt (mem-read 32 (+ +rt-swfix+ swf-ix-abc-cnt)))
        (avm1-cnt (mem-read 32 (+ +rt-swfix+ swf-ix-avm1-cnt))))
    (declare (type u32 ver comp frames fps ntags abc-cnt avm1-cnt))
    (when (>= *fmt-verbose* 1)
      (host-write-string "swf: v") (host-write-udec ver)
      (host-write-string (if (= comp 1) " CWS" " FWS"))
      (host-write-string " frames ") (host-write-udec frames)
      (host-write-string " fps ") (host-write-udec fps)
      (host-write-string " tags ") (host-write-udec ntags)
      (host-write-string (if (> abc-cnt 0) " AVM2" (if (> avm1-cnt 0) " AVM1" " no-code")))
      (host-newline))
    (cond ((> abc-cnt 0)
           (let* ((aea (mem-read 32 (+ +rt-swfix+ swf-ix-abc-ea)))
                  (alen (mem-read 32 (+ +rt-swfix+ swf-ix-abc-len)))
                  (arc (abc-parse aea alen +rt-abcix+ +rt-abcix-room+)))
             (declare (type u32 aea alen) (type s32 arc))
             (cond ((= arc fmt-e-unsupported) (return-from rt-load (stop +rt-unsupported+ 46)))
                   ((/= arc fmt-ok) (return-from rt-load (stop +rt-format+ (wrap 32 arc)))))
             (setq *rt-vm* +vm-avm2+)
             1))
          ((> avm1-cnt 0)
           (setq *rt-vm* +vm-avm1+)
           1)
          (t (stop +rt-no-code+ 0)))))

(defun rt-start ()
  "initialize selected VM for entry execution -> 1 or 0"
  (cond ((= *rt-vm* +vm-avm1+)
         (let ((cpu *rt-avm1*)
               (ea (mem-read 32 (+ +rt-swfix+ swf-ix-avm1-ea)))
               (len (mem-read 32 (+ +rt-swfix+ swf-ix-avm1-len))))
           (when (= ea 0)
             (setq ea (rt-find-init-action) len *rt-init-len*))
           (when (or (= ea 0) (= len 0))
             (return-from rt-start (stop +rt-no-code+ 0)))
           (setf (isa.avm1:avm1-sp cpu) 0
                 (isa.avm1:avm1-depth cpu) 0
                 (isa.avm1:avm1-pc cpu) ea
                 (isa.avm1:avm1-npc cpu) ea
                 (isa.avm1:avm1-cb cpu) ea
                 (isa.avm1:avm1-cend cpu) (+ ea len)
                 (isa.avm1:avm1-cp cpu) 0
                 (isa.avm1:avm1-cplen cpu) 0
                 (isa.avm1:avm1-swfver cpu) (wrap 8 (mem-read 32 (+ +rt-swfix+ swf-ix-ver)))
                 (isa.avm1:avm1-heap cpu) +rt-heap+
                 (isa.avm1:avm1-hend cpu) +rt-heap-end+
                 (isa.avm1:avm1-exc cpu) 0
                 (isa.avm1:avm1-xarg cpu) 0
                 (isa.avm1:avm1-halt cpu) isa.avm1:+halt-run+)
           (let ((g (isa.avm1:avm1-make-obj cpu 32)))
             (when (= g 0) (return-from rt-start (stop +rt-no-heap+ 0)))
             (setf (isa.avm1:avm1-globals cpu) g))
           (hle-avm1-start cpu)))
        ((= *rt-vm* +vm-avm2+)
         (let* ((cpu *rt-avm2*)
                (ns (mem-read 32 (+ +rt-abcix+ abc-ix-nscript)))
                (nbody (mem-read 32 (+ +rt-abcix+ abc-ix-nbody))))
           (when (or (= ns 0) (= nbody 0))
             (return-from rt-start (stop +rt-no-code+ 0)))
           ;; last script in ABC holds the main entry script [AVM2]
           (let* ((scr (+ (mem-read 32 (+ +rt-abcix+ abc-ix-scripts)) (* (- ns 1) abc-scr-size)))
                  (midx (mem-read 32 (+ scr abc-sc-init)))
                  (mt (mem-read 32 (+ +rt-abcix+ abc-ix-methods)))
                  (bidx (mem-read 32 (+ mt (* midx abc-m-size) abc-m-body))))
             (when (= bidx #xFFFFFFFF)
               (return-from rt-start (stop +rt-no-code+ midx)))
             (let* ((b (+ (mem-read 32 (+ +rt-abcix+ abc-ix-bodies)) (* bidx abc-body-size)))
                    (cea (mem-read 32 (+ b abc-b-code)))
                    (clen (mem-read 32 (+ b abc-b-codelen)))
                    (locs (mem-read 32 (+ b abc-b-locals)))
                    (fl (if (< locs 16) 16 locs)))
               (setf (isa.avm2:avm2-lp cpu) 0
                     (isa.avm2:avm2-fl cpu) fl
                     (isa.avm2:avm2-sp cpu) (+ fl isa.avm2:+link-slots+)
                     (isa.avm2:avm2-sc cpu) 0
                     (isa.avm2:avm2-depth cpu) 0
                     (isa.avm2:avm2-pc cpu) cea
                     (isa.avm2:avm2-npc cpu) cea
                     (isa.avm2:avm2-cb cpu) cea
                     (isa.avm2:avm2-cend cpu) (+ cea clen)
                     (isa.avm2:avm2-abc cpu) +rt-abcix+
                     (isa.avm2:avm2-mth cpu) b
                     (isa.avm2:avm2-heap cpu) +rt-heap+
                     (isa.avm2:avm2-hend cpu) +rt-heap-end+
                     (isa.avm2:avm2-exc cpu) 0
                     (isa.avm2:avm2-xarg cpu) 0
                     (isa.avm2:avm2-halt cpu) isa.avm2:+halt-run+)
               (let ((g (isa.avm2:avm2-make-obj cpu 0 32)))
                 (when (= g 0) (return-from rt-start (stop +rt-no-heap+ 0)))
                 (setf (isa.avm2:avm2-globals cpu) g)
                 ;; local 0 = global scope object
                 (setf (aref (isa.avm2:avm2-tags cpu) 0) isa.avm2:+t-obj+
                       (aref (isa.avm2:avm2-vals cpu) 0) g))
               (hle-avm2-start cpu)))))
        (t (stop +rt-no-code+ 0))))

;; Page tables (src/core/pt.lisp) on a guest's table: the i486's 32-bit paging (Intel SDM, "32-bit paging"
;; *(unverified)*: from memory; the pinned SDM is volume 2), a page directory and a page table built by hand in the
;; flat memory, with CR3 and CR0.WP as variables of the test: the i386 ISA has no system level yet. The fine form
;; walks them, checks R/W and U/S over both levels with CR0.WP's rule, sets A and D, and gives #PF its error code
;; and CR2. The sparse form is a cache of the same table: no permission, no A or D, the not-present fault kept (the
;; format's faults are recoverable, the maintainer's answer to Q4), a changed PTE seen after PT-INVALIDATE.
(in-package :core)

(defptentry i486-pde
  (p 0 0 :present) (rw 1 1 :perm :denies (:write) :when 0) (us 2 2 :perm :denies (:user) :when 0)
  (pwt 3 3 :attr) (pcd 4 4 :attr) (a 5 5 :hw :on :walk) (avl 11 9 :attr) (frame 31 12 :next :shift 12))
(defptentry i486-pte
  (p 0 0 :present) (rw 1 1 :perm :denies (:write) :when 0) (us 2 2 :perm :denies (:user) :when 0)
  (pwt 3 3 :attr) (pcd 4 4 :attr) (a 5 5 :hw :on :walk) (d 6 6 :hw :on :write) (avl 11 9 :attr)
  (frame 31 12 :target :shift 12))

(declaim (type u32 *cr3* *cr2*) (type u8 *wp* *pf-code*))
(defparameter *cr3* #x10000)
(defparameter *wp* 0)
(defparameter *cr2* 0)
(defparameter *pf-code* 0)

;; CR0.WP: with WP 0 a supervisor write ignores R/W
(defun i486-wp (access deny)
  (declare (type u8 access deny))
  (let ((d (if (and (= (logand access +pt-user+) 0) (= *wp* 0)) (logand deny #xFD) deny)))
    (declare (type u8 d))
    (/= (logand access d) 0)))

(defptfmt i486-paging
  :va-bits 32 :entry-bytes 4 :page-sizes ((:small 12)) :faults :recoverable :perm-rule i486-wp
  :levels ((:pd :entry i486-pde :index (31 22)) (:pt :entry i486-pte :index (21 12))))

(defun i486p-read32 (a) (declare (type u32 a)) (mem-read 32 a :le))
(defun i486p-write32 (a v) (declare (type u32 a v)) (mem-write 32 a v :le))

;; #PF: the error code (P: not a not-present fault, W/R, U/S) and CR2
(defun i486-page-fault (va access level reason)
  (declare (type u64 va) (type u8 access level reason))
  (setq *cr2* (ldb (byte 32 0) va)
        *pf-code* (logior (if (= reason +pt-not-present+) 0 1) (if (/= (logand access +pt-write+) 0) 2 0)
                          (if (/= (logand access +pt-user+) 0) 4 0)))
  (host-write-string "  #PF CR2 ") (host-write-hex *cr2* 8) (host-write-string " code ") (host-write-udec *pf-code*)
  (host-write-string " level ") (host-write-udec level) (host-newline)
  0)

(defpt i486f :format i486-paging :storage (:bus i486p 32) :root (logand *cr3* #xFFFFF000) :form :fine
  :fault i486-page-fault :target (:flat))
(defpt i486s :format i486-paging :storage (:bus i486p 32) :root (logand *cr3* #xFFFFF000) :form :sparse
  :bounds (:cover #x1000000 :leaf-bits 8) :fault i486-page-fault :target (:flat))

(defun chk (what got want)
  (declare (type u64 got want))
  (host-write-string (if (= got want) "ok " "FAIL ")) (host-write-string what) (host-write-string ": ")
  (host-write-hex got 8)
  (unless (= got want) (host-write-string " want ") (host-write-hex want 8))
  (host-newline))

(defconstant +ur+ (logior +pt-read+ +pt-user+))
(defconstant +uw+ (logior +pt-write+ +pt-user+))

(defun build-tables ()
  "the PD at 0x10000 (PDE 0 a table at 0x11000, user and writable; PDE 1 not present) and four PTEs"
  (dotimes (i 2048) (mem-write 32 (+ #x10000 (* i 4)) 0 :le))
  (mem-write 32 #x10000 #x11007 :le)              ; P RW US
  (mem-write 32 (+ #x11000 (* 4 #x20)) #x80007 :le)    ; 0x20000 -> 0x80000, user, writable
  (mem-write 32 (+ #x11000 (* 4 #x21)) #x81005 :le)    ; 0x21000 -> 0x81000, user, read only
  (mem-write 32 (+ #x11000 (* 4 #x22)) #x82003 :le)    ; 0x22000 -> 0x82000, supervisor, writable
  (mem-write 32 (+ #x11000 (* 4 #x23)) #x83006 :le)    ; 0x23000 not present
  nil)

(define-entry main "main" ()
  (build-tables)
  (host-write-string "fine") (host-newline)
  (chk "a user read" (pt-translate i486f #x20010 +ur+) #x80010)
  (chk "A set in the PDE" (logand (mem-read 32 #x10000 :le) #x20) #x20)
  (chk "A set in the PTE, not D" (logand (mem-read 32 (+ #x11000 (* 4 #x20)) :le) #x60) #x20)
  (pt-write i486f 32 #x20010 #xCAFEF00D :le +uw+)
  (chk "a user write" (mem-read 32 #x80010 :le) #xCAFEF00D)
  (chk "D set by the write" (logand (mem-read 32 (+ #x11000 (* 4 #x20)) :le) #x40) #x40)
  (chk "a user write to a read-only page" (pt-translate i486f #x21000 +uw+) 0)
  (chk "its error code: P W U" *pf-code* 7)
  (chk "CR2" *cr2* #x21000)
  (chk "a supervisor write to it, WP 0" (pt-translate i486f #x21004 +pt-write+) #x81004)
  (setq *wp* 1)
  (chk "the same with WP 1" (pt-translate i486f #x21004 +pt-write+) 0)
  (chk "its error code: P W" *pf-code* 3)
  (setq *wp* 0)
  (chk "a user read of a supervisor page" (pt-translate i486f #x22000 +ur+) 0)
  (chk "its error code: P U" *pf-code* 5)
  (chk "a read of a page not present" (pt-translate i486f #x23008 +pt-read+) 0)
  (chk "its error code: none" *pf-code* 0)
  (chk "a read where the PDE is not present" (pt-translate i486f #x400000 +pt-read+) 0)
  ;; R/W 0 in the PDE denies a user write to each page under it
  (mem-write 32 #x10000 #x11025 :le)
  (chk "a user write under a read-only PDE" (pt-translate i486f #x20000 +uw+) 0)
  (chk "its error code: P W U" *pf-code* 7)
  (mem-write 32 #x10000 #x11027 :le)
  (host-write-string "sparse") (host-newline)
  (build-tables)
  (chk "a user write to a read-only page (no check)" (pt-translate i486s #x21000 +uw+) #x81000)
  (chk "no A set" (logand (mem-read 32 #x10000 :le) #x20) 0)
  (chk "a read of a page not present: #PF kept" (pt-translate i486s #x23008 +pt-read+) 0)
  (chk "its error code and CR2" (logior (ash *cr2* 8) *pf-code*) #x2300800)
  (chk "the PDE not present" (pt-translate i486s #x400000 +pt-read+) 0)
  (chk "a page before a change" (pt-translate i486s #x20004 +pt-read+) #x80004)
  (mem-write 32 (+ #x11000 (* 4 #x20)) #x90007 :le)
  (chk "the PTE changed, not invalidated" (pt-translate i486s #x20004 +pt-read+) #x80004)
  (pt-invalidate i486s #x20000)
  (chk "after INVLPG" (pt-translate i486s #x20004 +pt-read+) #x90004)
  (mem-write 32 (+ #x11000 (* 4 #x21)) #x91005 :le)
  (chk "another PTE changed" (pt-translate i486s #x21000 +pt-read+) #x81000)
  (pt-invalidate i486s)
  (chk "after a move to CR3" (pt-translate i486s #x21000 +pt-read+) #x91000)
  (mem-write 32 #x91008 #x12345678 :le)
  (chk "a read through the cache" (pt-read i486s 32 #x21008 :le) #x12345678))

#-ctil (main)

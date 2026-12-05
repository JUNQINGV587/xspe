;; Page tables (src/core/pt.lisp) on a toy format of two levels with two page sizes: the same changes and accesses on
;; a table in the fine form (TOYF) and one in the sparse form (TOYS). Evaluated (core_pt) and lowered to C on the
;; unix resolute (lower_pt): both print the same. Each line says ok when the value is the one the format gives.
;;
;; The format: 24-bit addresses; the root (bits 23 to 20) of 16 entries, each with a table of 256 small pages
;; (4 KiB, bits 19 to 12) and one of 16 big pages (64 KiB, bits 19 to 16). The bounds hold 2 MiB of the space at one
;; time: two tables of each size, or 32 chunks of 16 pages.
(in-package :core)

(defptentry toy-pde
  (ps 0 0 :present :page :small) (pb 1 1 :present :page :big) (ro 2 2 :perm :denies (:write))
  (nb 31 8 :next :page :big :shift 4) (ns 63 40 :next :page :small :shift 4))
(defptentry toy-pte
  (v 0 0 :present) (ro 1 1 :perm :denies (:write)) (us 2 2 :perm :denies (:user) :when 0)
  (kind 15 8 :attr) (addr 47 16 :target :shift 12))
(defptfmt toy
  :va-bits 24 :entry-bytes 8 :page-sizes ((:small 12) (:big 16))
  :levels ((:pd :entry toy-pde :index (23 20)) (:pt :entry toy-pte :index ((:small 19 12) (:big 19 16))))
  :sparse-attrs (kind))

(declaim (type u32 *toy-faults*))
(defparameter *toy-faults* 0)
(defun toy-fault (va access level reason)
  (declare (type u64 va) (type u8 access level reason))
  (setq *toy-faults* (+ *toy-faults* 1))
  (host-write-string "  fault at ") (host-write-hex va 6) (host-write-string " access ") (host-write-udec access)
  (host-write-string " level ") (host-write-udec level) (host-write-string " reason ") (host-write-udec reason)
  (host-newline)
  #xDEAD)
(defun toy-miss (va access)
  (declare (type u64 va) (type u8 access))
  (setq *toy-faults* (+ *toy-faults* 1))
  (host-write-string "  miss at ") (host-write-hex va 6) (host-write-string " access ") (host-write-udec access)
  (host-newline)
  #xBEEF)
(defun toy-full () (host-write-string "  full (said once)") (host-newline) nil)

(defpt toyf :format toy :storage (:arena) :bounds (:cover #x200000) :form :fine
  :fault toy-fault :miss toy-miss :full toy-full :target (:wide 39))
(defpt toys :format toy :storage (:arena) :bounds (:cover #x200000 :leaf-bits 4) :form :sparse
  :fault toy-fault :miss toy-miss :full toy-full :target (:wide 39))

(defun chk (what got want)
  (declare (type u64 got want))
  (host-write-string (if (= got want) "ok " "FAIL ")) (host-write-string what) (host-write-string ": ")
  (host-write-hex got 8)
  (unless (= got want) (host-write-string " want ") (host-write-hex want 8))
  (host-newline))

(defmacro toy-run (tb fine)
  "the same steps on table TB; FINE: whether its permissions are checked"
  `(progn
     (pt-reset ,tb)
     (setq *toy-faults* 0)
     ;; three small pages, kind 7
     (chk "map 3 small pages" (pt-map ,tb #x100000 #x2000000 #x3000 :attrs ((kind 7))) 1)
     (chk "translate in the second" (pt-translate ,tb #x101234 +pt-read+) #x2001234)
     (chk "the kind of the third" (pt-field ,tb (pt-entry ,tb #x102FFF) 'kind) 7)
     ;; a big page, kind 9
     (chk "map a big page" (pt-map ,tb #x200000 #x3000000 #x10000 :attrs ((kind 9)) :page :big) 1)
     (chk "translate in the big page" (pt-translate ,tb #x20ABCD +pt-read+) #x300ABCD)
     ;; a small page over the big one: the rest of the big page stays
     (chk "map a small page over it" (pt-map ,tb #x204000 #x5000000 #x1000) 1)
     (chk "the small page" (pt-translate ,tb #x204010 +pt-read+) #x5000010)
     (chk "the big page's next page" (pt-translate ,tb #x205000 +pt-read+) #x3005000)
     (chk "its kind" (pt-field ,tb (pt-entry ,tb #x205000) 'kind) 9)
     (chk "the small page's kind" (pt-field ,tb (pt-entry ,tb #x204000) 'kind) 0)
     ;; the big mapping's own pages go: the small page mapped over it stays
     (pt-unmap ,tb #x200000 #x10000 :only-target #x3000000)
     (chk "after an own unmap, the page over it" (pt-translate ,tb #x204000 +pt-read+) #x5000000)
     (chk "and an own page (a fault)" (pt-translate ,tb #x203000 +pt-read+) ,(if fine #xDEAD #xBEEF))
     ;; read only and a new kind: only the fine form refuses the write
     (pt-protect ,tb #x100000 #x1000 :perms ((ro 1)) :attrs ((kind 3)))
     (chk "the new kind" (pt-field ,tb (pt-entry ,tb #x100000) 'kind) 3)
     (pt-write ,tb 32 #x100010 #x11223344)
     (chk "a write to the read-only page" (wmem-read 32 #x2000010) ,(if fine 0 #x11223344))
     (pt-write ,tb 32 #x101010 #x55667788)
     (chk "a write to the next page" (pt-read ,tb 32 #x101010) #x55667788)
     (chk "a user read (U/S 0 denies)" (pt-translate ,tb #x101000 (logior +pt-read+ +pt-user+)) ,(if fine #xDEAD #x2001000))
     ;; spans: three contiguous pages, a fourth, a break, and across a chunk's edge
     (chk "span of 3 pages from +0x800" (ldb (byte 64 64) (pt-span ,tb #x100800 #x10000 +pt-read+)) #x2800)
     (chk "its target" (ldb (byte 64 0) (pt-span ,tb #x100800 #x10000 +pt-read+)) #x2000800)
     (pt-map ,tb #x103000 #x2003000 #x1000)
     (pt-map ,tb #x104000 #x9000000 #x1000)
     (chk "span of 4 pages, then a break" (ldb (byte 64 64) (pt-span ,tb #x100000 #x10000 +pt-read+)) #x4000)
     (chk "span cut at its max" (ldb (byte 64 64) (pt-span ,tb #x100000 #x1800 +pt-read+)) #x1800)
     (pt-map ,tb #x10E000 #x700E000 #x4000)
     (chk "span across a chunk's edge" (ldb (byte 64 64) (pt-span ,tb #x10E000 #x100000 +pt-read+)) #x4000)
     ;; a page out of the middle: the hints before it are cut
     (pt-unmap ,tb #x101000 #x1000)
     (chk "span after a hole" (ldb (byte 64 64) (pt-span ,tb #x100000 #x10000 +pt-read+)) #x1000)
     (chk "span at the hole" (pt-span ,tb #x101000 #x10000 +pt-read+) 0)
     (chk "a read at the hole" (pt-read ,tb 32 #x101000) ,(if fine #xDEAD #xBEEF))
     ;; the bounds: 2 MiB more is refused, counted, said once
     (chk "a map past the bounds" (pt-map ,tb #x800000 #x1000000 #x200000) 0)
     (chk "another" (pt-map ,tb #xA00000 #x1000000 #x200000) 0)
     (chk "refusals counted" (pt-full-count ,tb) 2)
     (chk "the hooks' calls" *toy-faults* ,(if fine 4 2))
     (pt-reset ,tb)
     (chk "after a reset, nothing" (pt-entry ,tb #x204000) 0)
     (chk "and nothing refused" (pt-full-count ,tb) 0)))

(define-entry main "main" ()
  (host-wmem-reserve 39)
  (host-write-string "fine") (host-newline)
  (toy-run toyf t)
  (host-write-string "sparse") (host-newline)
  (toy-run toys nil))

#-ctil (main)

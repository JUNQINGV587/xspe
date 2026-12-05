;;;; font.lisp - cellFont and cellFontFT: the library's start and end, as far as RPCS3 has them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As RPCS3's Modules/cellFont.cpp, cellFontFT.cpp and cellFont.h [RPCS3] have them (facts
;;;; only): cellFontInitializeWithRevision checks the configuration's file cache size,
;;;; cellFontInitLibraryFreeTypeWithRevision gives the game a CellFontLibrary (12 bytes of the
;;;; main region, here the PRX arena as sysPrxForUser's heap blocks), cellFontEndLibrary gives it
;;;; back. No font is opened or rendered yet.

(in-package :sys.ps3.lv2)

(defconstant cell_font_error_invalid_parameter #x80540002)

;; CellFontConfig: the file cache (buffer, size), the user font entries (count, address), flags
(define-guest-struct cell-font-config (:pack 4)
  (fc-buffer u32) (fc-size u32) (user-font-entry-max u32) (user-font-entrys u32) (flags u32))

(defhle "cellFont" "cellFontInitializeWithRevision" ((revision-flags u64) (config u32))
  (cond ((= config 0) cell_font_error_invalid_parameter)
        ((< (guest-ref cell-font-config fc-size config) 24) cell_font_error_invalid_parameter)
        (t (unless (= (guest-ref cell-font-config flags config) 0)
             (lib:say 0 "cellFont: cellFontInitializeWithRevision: flags " (hex (guest-ref cell-font-config flags config) 8)
                      " have no meaning known here; the library starts as with none"))
           cell_ok)))

(defhle "cellFont" "cellFontEnd" ()
  cell_ok)

(defhle "cellFontFT" "cellFontInitLibraryFreeTypeWithRevision" ((revision-flags u64) (config u32) (lib u32))
  (if (= lib 0)
      cell_font_error_invalid_parameter
      (progn
        (mem-write 32 lib 0)
        (if (= config 0)
            cell_font_error_invalid_parameter
            (let ((a (arena-alloc *prx-arena* 12 16)))
              (if (= a 0)
                  (progn (lib:say 0 "cellFontFT: cellFontInitLibraryFreeTypeWithRevision: the main region has no room for "
                                  "the library's 12 bytes; it answers CELL_FONT_ERROR_INVALID_PARAMETER with no library")
                         cell_font_error_invalid_parameter)
                  (progn (guest-fill a 12 0)
                         (mem-write 32 lib a)
                         cell_ok)))))))

(defhle "cellFont" "cellFontEndLibrary" ((library u32))
  (unless (= library 0)
    (when (= (arena-free *prx-arena* library) 0)
      (lib:say 0 "cellFont: cellFontEndLibrary of " (hex library 8) ": no library starts there; nothing is freed")))
  cell_ok)

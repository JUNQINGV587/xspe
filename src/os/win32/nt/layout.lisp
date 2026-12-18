;;;; layout.lisp - the Windows process's memory map in the core's flat 4 GiB.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A Windows x64 process has a 64-bit address space; xspe's x86 guest reads
;;;; the core's flat 4 GiB (src/core/mem.lisp), so every image is placed
;;;; below 4 GiB and rebased with its base relocations (src/sys/x64/pe.lisp).
;;;; As the PS4's and the PS5's maps (src/sys/ps4/params.lisp), the fixed
;;;; areas are packed low and the regions a program allocates (nt/vm.lisp)
;;;; take the rest, up to FFFF0000h; the system information says that space
;;;; and its size as the machine's (nt/sysinfo.lisp). A 64-bit program
;;;; reserves much: Unity's allocator takes arenas of 512 MiB.
;;;;
;;;;   00010000-00210000  the thunks (params.lisp): the virtual DLLs' functions, the unknown imports; at its top
;;;;                      the unix-call, syscall, exit and return thunks (nt/syscall.lisp, src/sys/x64/cpu.lisp)
;;;;   00400000-10000000  the images, the executable first, each 64 KiB aligned
;;;;   10000000-14000000  the threads' stacks, the main thread's at the top
;;;;   14000000-14400000  the threads' blocks, 64 KiB each: the TEB (8 KiB), the TLS slot array, the TLS blocks
;;;;   14400000-14410000  the PEB (4 KiB), the process parameters (4 KiB), then their strings
;;;;   14800000-14900000  the loader's names (+kdata-base+, params.lisp), 256 bytes a module
;;;;   14900000-14A00000  the DLL manager's buffers (file names, paths)
;;;;   14A00000-14B00000  the API-set map (start B: the .apiset section of apisetschema.dll, start.lisp)
;;;;   14B00000-FFFF0000  the regions (nt/vm.lisp: NtAllocateVirtualMemory, the views), around two fixed areas:
;;;;   60000000-70000000  lib's staging area: a file read whole (src/lib/util.lisp), made empty again after
;;;;                      each image is mapped
;;;;   7FFE0000-7FFE2000  KUSER_SHARED_DATA, read only, and the page after it
;;;;
;;;; The PEB's, the TEB's and the process parameters' offsets are the x64 ones of Wine's
;;;; include/winternl.h ([WINESRC], facts; each field's offset is in its comments there).

(in-package :os.win32)

(defconstant +stack-base+ #x10000000)
(defconstant +stack-end+ #x14000000)
(defconstant +teb-base+ #x14000000)
(defconstant +teb-block+ #x10000)           ; a thread's block
(defconstant +teb-size+ #x2000)
(defconstant +tls-slots+ #x2000)            ; the slot array's offset in the block (8 bytes an index)
(defconstant +tls-blocks+ #x3000)           ; the TLS blocks' offset in the block
(defconstant +peb-base+ #x14400000)
(defconstant +params-base+ #x14401000)
(defconstant +pstr-base+ #x14402000)        ; the parameters' strings
(defconstant +pstr-end+ #x14410000)
(defconstant +buf-base+ (+ +kdata-base+ #x100000))
(defconstant +kuser-base+ #x7FFE0000)
(defconstant +main-stack-size+ #x800000)
(defconstant +syscall-thunk+ (- +exit-thunk+ 16) "the thunk KUSER_SHARED_DATA+1000h names (syscall.lisp)")
(defconstant +unixcall-thunk+ (- +exit-thunk+ 32) "the thunk __wine_unix_call_dispatcher names (syscall.lisp)")
(defconstant +apiset-base+ (+ +kdata-base+ #x200000))
(defconstant +apiset-max+ #x100000)
;; GDI's shared handle table and its DC_ATTR blocks (nt/gdi.lisp), read by gdi32 in the process: after the API-set map
(defconstant +gdi-table-base+ (+ +apiset-base+ +apiset-max+))
(defconstant +gdi-area-max+ #x190000 "the table (65536 entries of 24 bytes) and the DC_ATTR pool, to 64 KiB")

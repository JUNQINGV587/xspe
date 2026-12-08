;;;; cpu.lisp - the PS5's processor as CPUID and XGETBV report it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PS5's CPU is eight AMD Zen 2 cores with AVX2 [ROADPS5]. A game asks
;;;; CPUID which instruction sets it may use (Unity's start-up: leaf 1's
;;;; OSXSAVE and AVX, XGETBV's XCR0, leaf 7's AVX2) and picks its code paths
;;;; by the answer. What is reported here is what the x86 guest runs: the
;;;; feature bits are those of [SDM] Vol. 2A, CPUID (tables "Feature
;;;; Information Returned in the ECX Register", "... EDX Register", leaf 07H
;;;; and leaf 80000001H), set for the extensions src/isa/x86 reads (SSE to
;;;; SSE4.2, AVX, AVX2, FMA, BMI1/2, POPCNT, LZCNT, MOVBE, CMPXCHG16B, SSE4a)
;;;; and clear for the ones it does not (F16C, RDRAND, AES, RDTSCP,
;;;; AVX-512). AVX2's gathers are not read yet: a game that uses them stops.
;;;;
;;;; Unverified: the vendor string (the processor's maker, "AuthenticAMD"),
;;;; the highest leaves (#xD and #x80000001: those answered here) and leaf
;;;; 1's signature (#x00870F10, family 17h, a Zen 2 model) are not the
;;;; console's as read from one.

(in-package :sys.ps5)

;; leaf 1 ECX: SSE3 0, PCLMULQDQ 1 (not read: clear), SSSE3 9, FMA 12, CMPXCHG16B 13, SSE4.1 19,
;; SSE4.2 20, MOVBE 22, POPCNT 23, XSAVE 26, OSXSAVE 27, AVX 28 (F16C 29 clear: VCVTPH2PS is not read)
(defconstant +cpuid-1-ecx+ (logior (ash 1 0) (ash 1 9) (ash 1 12) (ash 1 13) (ash 1 19) (ash 1 20) (ash 1 22)
                                   (ash 1 23) (ash 1 26) (ash 1 27) (ash 1 28)))
;; leaf 1 EDX: FPU 0, TSC 4, CX8 8, CMOV 15, CLFSH 19, MMX 23, FXSR 24, SSE 25, SSE2 26
(defconstant +cpuid-1-edx+ (logior (ash 1 0) (ash 1 4) (ash 1 8) (ash 1 15) (ash 1 19) (ash 1 23) (ash 1 24)
                                   (ash 1 25) (ash 1 26)))
;; leaf 7 subleaf 0 EBX: BMI1 3, AVX2 5, BMI2 8
(defconstant +cpuid-7-ebx+ (logior (ash 1 3) (ash 1 5) (ash 1 8)))
;; leaf 80000001H ECX: LAHF/SAHF 0, LZCNT 5, SSE4a 6 (AMD's, not the SDM's: Clang 19.1.7's cpuid.h
;; bit_SSE4a [CLANGAMM]; src/isa/x86/sse4a.lisp), PREFETCHW 8; EDX: SYSCALL 11, XD 20, 64-bit mode 29
(defconstant +cpuid-e1-ecx+ (logior (ash 1 0) (ash 1 5) (ash 1 6) (ash 1 8)))
(defconstant +cpuid-e1-edx+ (logior (ash 1 11) (ash 1 20) (ash 1 29)))

(defun isa.x86:x86-cpuid (cpu leaf sub reg)
  (declare (type isa.x86::x86 cpu) (type u64 leaf sub reg) (ignorable cpu))
  (let ((l (wrap 32 leaf)))
    (cond
      ;; the highest leaf, then "AuthenticAMD" in EBX, EDX, ECX (*unverified*)
      ((= l 0) (case reg (0 #xD) (1 #x68747541) (2 #x444D4163) (t #x69746E65)))
      ;; the signature (*unverified*); EBX: CLFLUSH's line in 8-byte units (8: 64 bytes) in bits 15:8,
      ;; 16 logical processors in bits 23:16
      ((= l 1) (case reg (0 #x00870F10) (1 (logior (ash 8 8) (ash 16 16))) (2 +cpuid-1-ecx+) (t +cpuid-1-edx+)))
      ((and (= l 7) (= (wrap 32 sub) 0)) (case reg (0 0) (1 +cpuid-7-ebx+) (t 0)))
      ((= l #x80000000) (if (= reg 0) #x80000001 0))
      ((= l #x80000001) (case reg (2 +cpuid-e1-ecx+) (3 +cpuid-e1-edx+) (t 0)))
      (t 0))))

;; XCR0: the x87, SSE and AVX states enabled (bits 0, 1, 2, [SDM] Vol. 1, 13.3), as an operating
;; system that supports AVX sets it
(defun isa.x86:x86-xcr (cpu n)
  (declare (type isa.x86::x86 cpu) (type u64 n) (ignorable cpu))
  (if (= n 0) 7 0))

;;;; ccplex.lisp - the T210's CCPLEX: four Cortex-A57s on the SoC's bus, their interrupts and timers, stepped beside the BPMP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Four cores of src/isa/a64's a57 model, one A64 each (*CCPLEX*). A core
;;;; runs while the SoC says it may (SOC-CPU-RUNNING: out of reset in CAR's
;;;; RST_CPUG_CMPLX, its power partitions on): when it is released it starts
;;;; at a cold reset, MPIDR_EL1 8000_000nh (core n of cluster 0), RVBAR_EL3
;;;; the reset vector SB_AA64_RESET_LOW/HIGH hold (SOC-CPU-RESET-VECTOR);
;;;; held in reset again, it stops and starts over at its next release. A
;;;; core's warm reset request (RMR_EL3.RR, A64-WARM-REQ) is done when the
;;;; core then waits (WFI or WFE, as Atmosphère's loader stub does after the
;;;; request): a warm reset (A64-WARM-RESET) at RVBAR the SoC holds then.
;;;;
;;;; The bus: A64-BUS-READ8 .. A64-BUS-WRITE64 are defined again here over
;;;; the SoC's (SOC-READ, SOC-WRITE), each access with the core's number and
;;;; the access's NS attribute in *SOC-CPU* and *SOC-NS* (the GIC's banked
;;;; registers and views), both back to the BPMP's (0, secure) after it. A
;;;; 64-bit access is two 32-bit ones, low word first. The memory
;;;; controller's TrustZone carve-outs are not described: a non-secure
;;;; access reaches TZRAM and the secure carve-outs (said nowhere yet).
;;;;
;;;; Interrupts: before each step a core's IRQ and FIQ inputs are the GIC's
;;;; outputs for its CPU interface (src/dev/gic); its generic timers' outputs
;;;; (A64-TIMER-LINES) drive its PPIs 29 (CNTPS), 30 (CNTP), 27 (CNTV) and 26
;;;; (CNTHP) ([GIC400TRM]'s A57 PPI map *(unverified)*), told to the GIC when
;;;; they change. The counter (A64-COUNTER) is SysCtr0's (SOC-COUNTER). SEV
;;;; sets the event register of every core (A64-SEND-EVENT), the sender's too
;;;; *(unverified: [SAILARM]'s SendEvent leaves the PEs to the system)*.
;;;; The exclusive monitors: a core's store clears the local monitor of
;;;; every other core that marks the same 64-byte granule (the A57's ERG,
;;;; CTR_EL0.ERG 4), and that sets the other core's event register: the
;;;; event the architecture sends when a global monitor is cleared (the Arm
;;;; ARM's WFE wake-up events *(unverified)*; [SAILARM] stubs.sail leaves
;;;; ClearExclusiveByAddress and SendEvent to the system); Horizon's spin
;;;; locks wait in WFE for it. So
;;;; A64-EXCL-GLOBAL keeps its default (passes): the local monitor, cleared
;;;; here, already says whether another core wrote.
;;;;
;;;; Time: CCPLEX-STEP runs one instruction of each running core; the BPMP's
;;;; loop calls it once for each instruction of its own, so the cores run at
;;;; the BPMP's rate (their 1 GHz against its 408 MHz not modelled).
;;;;
;;;; What a core cannot do yet (an A64-REFUSED reason: AArch32, a 16 or 64
;;;; KiB granule, stage 2, big-endian data) stops that core, said once with
;;;; its state.

(in-package :sys.nx.ccplex)

(defconstant +ccplex-cores+ 4)

(declaim (type (simple-array a64 (4)) *ccplex*) (type (simple-array (unsigned-byte 64) (4)) *ccplex-insns*)
         (type (simple-array (unsigned-byte 8) (4)) *ccplex-lines*)
         (type u32 *ccplex-on* *ccplex-stopped*))
(defparameter *ccplex* (let ((v (make-array 4))) (dotimes (i 4 v) (setf (aref v i) (make-a64)))))
(defparameter *ccplex-insns* (make-array 4 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *ccplex-lines* (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ccplex-on* 0)            ; the cores running, a bit each
(defparameter *ccplex-stopped* 0)       ; the cores stopped on a refusal, a bit each

;;; ---- the bus ---------------------------------------------------------------------------------------

(defmacro with-access ((ns) &body body)
  "BODY as an access of the current core's with security NS; the bus the BPMP's (CPU 0, secure) after it"
  `(progn (setq *soc-ns* ,ns)
          (let ((r (progn ,@body)))
            (setq *soc-ns* 0)
            r)))

(defun ccplex-snoop (pa)
  "a store of the current core at PA: the other cores' exclusives on its granule cleared, their events set"
  (declare (type u64 pa))
  (let ((g (logand pa #xFFFFFFFFFFC0)))
    (dotimes (n +ccplex-cores+)
      (let ((c (aref *ccplex* n)))
        (when (and (/= n *soc-cpu*) (= (a64-excl-on c) 1) (= (logand (a64-excl-addr c) #xFFFFFFFFFFC0) g))
          (setf (a64-excl-on c) 0 (a64-event c) 1)))))
  nil)

(defun a64-bus-read8 (pa ns) (declare (type u64 pa) (type u1 ns)) (with-access (ns) (soc-read pa 1)))
(defun a64-bus-read16 (pa ns) (declare (type u64 pa) (type u1 ns)) (with-access (ns) (soc-read pa 2)))
(defun a64-bus-read32 (pa ns) (declare (type u64 pa) (type u1 ns)) (with-access (ns) (soc-read pa 4)))
(defun a64-bus-read64 (pa ns)
  (declare (type u64 pa) (type u1 ns))
  (with-access (ns) (logior (soc-read pa 4) (ash (soc-read (+ pa 4) 4) 32))))
(defun a64-bus-write8 (pa ns v)
  (declare (type u64 pa) (type u1 ns) (type u8 v)) (ccplex-snoop pa) (with-access (ns) (soc-write pa 1 v)) nil)
(defun a64-bus-write16 (pa ns v)
  (declare (type u64 pa) (type u1 ns) (type u16 v)) (ccplex-snoop pa) (with-access (ns) (soc-write pa 2 v)) nil)
(defun a64-bus-write32 (pa ns v)
  (declare (type u64 pa) (type u1 ns) (type u32 v)) (ccplex-snoop pa) (with-access (ns) (soc-write pa 4 v)) nil)
(defun a64-bus-write64 (pa ns v)
  (declare (type u64 pa) (type u1 ns) (type u64 v))
  (ccplex-snoop pa)
  (with-access (ns)
    (soc-write pa 4 (ldb (byte 32 0) v))
    (soc-write (+ pa 4) 4 (ldb (byte 32 32) v)))
  nil)

(defun a64-counter (cpu)
  "the cores' system counter: SysCtr0's"
  (declare (type a64 cpu) (ignore cpu))
  (soc-counter))

(defun a64-send-event (cpu)
  "SEV: every core's event register set"
  (declare (type a64 cpu) (ignore cpu))
  (dotimes (n +ccplex-cores+) (setf (a64-event (aref *ccplex* n)) 1))
  nil)

;;; ---- reset and the step ----------------------------------------------------------------------------

(defun ccplex-reset ()
  "every core held, its GIC lines low"
  (setq *ccplex-on* 0 *ccplex-stopped* 0)
  (dotimes (n +ccplex-cores+) (setf (aref *ccplex-insns* n) 0 (aref *ccplex-lines* n) 0))
  nil)

(defun ccplex-start (n)
  "core N at its cold reset: MPIDR core N of cluster 0, RVBAR the SoC's reset vector"
  (declare (type u32 n))
  (let ((c (aref *ccplex* n)))
    (setf (a64-mpidr c) (logior #x80000000 n) (a64-rvbar c) (soc-cpu-reset-vector))
    (a64-reset c)
    (setf (a64-exc c) 0)
    (say 1 "nx ccplex: core " (udec n) " starts at EL3 at " (hex (a64-pc c) 10)))
  nil)

(defun ccplex-timer-ppis (n lines)
  "core N's timer outputs LINES to its PPIs, where they changed"
  (declare (type u32 n lines))
  (let ((was (aref *ccplex-lines* n)))
    (unless (= was lines)
      (setf (aref *ccplex-lines* n) lines)
      (unless (= (ldb (byte 1 0) was) (ldb (byte 1 0) lines)) (gic-ppi *gic* n 29 (ldb (byte 1 0) lines)))
      (unless (= (ldb (byte 1 1) was) (ldb (byte 1 1) lines)) (gic-ppi *gic* n 30 (ldb (byte 1 1) lines)))
      (unless (= (ldb (byte 1 2) was) (ldb (byte 1 2) lines)) (gic-ppi *gic* n 27 (ldb (byte 1 2) lines)))
      (unless (= (ldb (byte 1 3) was) (ldb (byte 1 3) lines)) (gic-ppi *gic* n 26 (ldb (byte 1 3) lines)))))
  nil)

(defun ccplex-say-core (n)
  (declare (type u32 n))
  (let ((c (aref *ccplex* n)))
    (say 0 "nx ccplex: core " (udec n) " pc " (hex (a64-pc c) 10) " EL" (udec (a64-el c)) " wait "
         (udec (a64-wait c)) " (1 WFI, 2 WFE), " (udec (aref *ccplex-insns* n)) " instructions")
    (say 0 "nx ccplex: core " (udec n) " ELR_EL3 " (hex (aref (a64-sr c) +sr-elr-el3+) 10)
         " ESR_EL3 " (hex (aref (a64-sr c) +sr-esr-el3+) 8) ", ELR_EL1 " (hex (aref (a64-sr c) +sr-elr-el1+) 10)
         " ESR_EL1 " (hex (aref (a64-sr c) +sr-esr-el1+) 8)))
  nil)

(defun ccplex-refused (n)
  (declare (type u32 n))
  (let ((r (a64-refused (aref *ccplex* n))))
    (cond ((= r +refused-aarch32+) (say 0 "nx ccplex: core " (udec n) " stops: AArch32 is not described"))
          ((= r +refused-granule+) (say 0 "nx ccplex: core " (udec n) " stops: a 16 or 64 KiB granule is not described"))
          ((= r +refused-stage2+) (say 0 "nx ccplex: core " (udec n) " stops: stage 2 translation is not described"))
          ((= r +refused-bigend+) (say 0 "nx ccplex: core " (udec n) " stops: big-endian data is not described"))
          (t (say 0 "nx ccplex: core " (udec n) " stops: exception " (udec (a64-exc (aref *ccplex* n)))))))
  (ccplex-say-core n)
  (setq *ccplex-stopped* (logior *ccplex-stopped* (ash 1 n)))
  nil)

(defun ccplex-step ()
  "an instruction of each core the SoC lets run; a core released starts at its reset, one held stops"
  (dotimes (n +ccplex-cores+)
    (if (= (soc-cpu-running n) 0)
        (setq *ccplex-on* (logand *ccplex-on* (lognot (ash 1 n))))
        (progn
          (unless (logbitp n *ccplex-on*)
            (setq *ccplex-on* (logior *ccplex-on* (ash 1 n)) *ccplex-stopped* (logand *ccplex-stopped* (lognot (ash 1 n))))
            (ccplex-start n))
          (unless (logbitp n *ccplex-stopped*)
            (let ((c (aref *ccplex* n)))
              (setq *soc-cpu* n)
              (ccplex-timer-ppis n (a64-timer-lines c))
              (setf (a64-irq c) (gic-irq *gic* n) (a64-fiq c) (gic-fiq *gic* n))
              (a64-step c)
              (setq *soc-cpu* 0)
              (setf (aref *ccplex-insns* n) (+ (aref *ccplex-insns* n) 1))
              (when (and (= (a64-warm-req c) 1) (/= (a64-wait c) 0))
                (setf (a64-rvbar c) (soc-cpu-reset-vector))
                (a64-warm-reset c)
                (say 1 "nx ccplex: core " (udec n) " warm reset at " (hex (a64-pc c) 10)))
              (unless (= (a64-exc c) 0) (ccplex-refused n)))))))
  nil)

(defun ccplex-say-summary ()
  (dotimes (n +ccplex-cores+)
    (when (> (aref *ccplex-insns* n) 0) (ccplex-say-core n)))
  nil)

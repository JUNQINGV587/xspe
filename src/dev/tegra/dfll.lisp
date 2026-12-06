;;;; dfll.lisp - Tegra's DFLL (CL-DVFS): the CPU clock's closed loop, and its monitor.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The registers as [LINUXDFLL] clk-dfll.c names them (the T210 TRM's
;;;; "CL-DVFS" not read here):
;;;;
;;;;   00h CTRL: MODE (1:0): 0 disabled, 1 open loop, 2 closed loop
;;;;   14h FREQ_REQ: MULT (6:0), FREQ_VALID (7), SCALE (15:8),
;;;;       FORCE (27:16), FORCE_ENABLE (28)
;;;;   20h OUTPUT_CFG: I2C_ENABLE (30), the output's SAFE, MAX and MIN
;;;;       (29:24, 21:16, 13:8)
;;;;   24h OUTPUT_FORCE: VALUE (5:0), ENABLE (6)
;;;;   28h MONITOR_CTRL: the monitor's source, 6 the DVCO's frequency
;;;;   2Ch MONITOR_DATA: VAL (15:0), NEW (16), read only
;;;;   48h I2C_STS: REQ_PENDING (0), I2C_LAST (the last output sent to
;;;;       the PMIC, from bit 1), read only
;;;;
;;;; In the closed loop the DVCO runs at MULT x (the reference / 2), and
;;;; the monitor counts its cycles in 4 cycles of the reference, so VAL =
;;;; 2 x MULT ([LINUXDFLL]: DVCO_RATE_TO_MULT, REF_CLK_CYC_PER_DVCO_SAMPLE,
;;;; dfll_calc_monitored_rate). The loop locks at once here: no voltage,
;;;; no integrator, no time. NEW is set at each read (a new sample each
;;;; time it is read, *(unverified)*: the hardware takes one each sample
;;;; period). In the open loop and when FREQ_VALID is clear, VAL is 0:
;;;; the open loop's rate comes from the output's force value and the
;;;; DVCO's tuning, which are not described.
;;;;
;;;; The output (an index in the LUT at 200h, the PMIC's voltage codes) is
;;;; sent at once while I2C_ENABLE is set and the loop runs: I2C_STS
;;;; says no request pending and, as the last output, OUTPUT_FORCE's
;;;; value when it is enabled, else MIN (the integrator, which moves the
;;;; output between MIN and MAX, is not described: the loop sits at its
;;;; floor, *(unverified)*). The width of I2C_LAST (6 bits, OUT_MASK) is
;;;; *(unverified)*. No byte reaches the PMIC on the I2C bus: the voltage
;;;; is not modelled. The other registers hold what is written.

(in-package :dev.tegra)

(defstruct (tegra-dfll (:include dev) (:conc-name tdfll-)))

(defun tdfll-output (d)
  "the output the loop sends: OUTPUT_FORCE's value when enabled, else OUTPUT_CFG's MIN"
  (declare (type tegra-dfll d))
  (let ((force (dev-read d #x24)))
    (if (logbitp 6 force) (ldb (byte 6 0) force) (ldb (byte 6 8) (dev-read d #x20)))))

(defun tdfll-read (d off)
  (declare (type tegra-dfll d) (type u32 off))
  (let ((mode (ldb (byte 2 0) (dev-read d 0))))
    (cond ((= off #x2C)
           (let ((req (dev-read d #x14)))
             (if (and (= mode 2) (= (dev-read d #x28) 6) (logbitp 7 req))
                 (logior (ash 1 16) (* 2 (ldb (byte 7 0) req)))
                 (ash 1 16))))
          ((= off #x48)
           (if (and (/= mode 0) (logbitp 30 (dev-read d #x20))) (ash (tdfll-output d) 1) 0))
          (t (dev-read d off)))))

(defun tdfll-write (d off v mask)
  (declare (type tegra-dfll d) (type u32 off v mask))
  (unless (or (= off #x2C) (= off #x48)) (dev-store d off v mask))
  nil)

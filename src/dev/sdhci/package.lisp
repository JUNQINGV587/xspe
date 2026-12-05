;;;; package.lisp - the DEV.SDHCI package: an SD host controller of the standard register set.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :dev.sdhci
  (:use :cl :core :lib :dev :dev.sdcard)
  (:export
    #:sdhci #:make-sdhci #:sdhci-card #:sdhci-attach #:sdhci-read #:sdhci-write #:sdhci-reset
    #:sdhci-present #:sdhci-paused #:sdhci-p #:sdhci-iova #:sdhci-client))

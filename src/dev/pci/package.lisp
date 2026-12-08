;;;; package.lisp - the DEV.PCI package: a PCI function's interrupts, MSI, MSI-X and INTx, and the messages they send.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :dev.pci
  (:use :cl :core :lib :dev)
  (:export
    #:pci-irq #:make-pci-irq #:+pci-vectors+ #:+pci-messages+
    #:pci-irq-setup #:pci-irq-reset #:pci-irq-set-source #:pci-irq-command #:pci-irq-power
    #:pci-irq-msi-read #:pci-irq-msi-write #:pci-irq-msix-read #:pci-irq-msix-write
    #:pci-irq-table-read #:pci-irq-table-write #:pci-irq-pba-read
    #:pci-irq-levels #:pci-irq-pulse #:pci-irq-line #:pci-irq-status
    #:pci-irq-msi-enabled-p #:pci-irq-msix-enabled-p #:pci-irq-refused
    #:pci-msg-count #:pci-msg-address #:pci-msg-data #:pci-msg-source #:pci-msg-consume #:pci-msg-reset))

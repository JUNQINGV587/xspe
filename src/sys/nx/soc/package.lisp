;;;; package.lisp - the SYS.NX.SOC package: the Switch's T210 SoC and board as a bus, in a build with devices.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.nx.soc
  (:use :cl :core :lib :dev :dev.i2c :dev.spi :dev.sdcard :dev.sdhci :dev.fb :dev.tegra :dev.gic :sys.nx)
  (:export
    #:+iram+ #:+iram-size+ #:+dram+ #:*soc-us* #:*soc-unmapped* #:*soc-last-unmapped* #:*soc-last-read* #:soc-say-accesses
    #:*mc* #:*emc0* #:*emc1* #:*dc* #:*dsi* #:*se* #:*tsec* #:*gpio* #:*i2c1* #:*i2c5* #:*spi4* #:*sdmmc1*
    #:*car* #:*tmr* #:*rtc* #:*pmc* #:*misc* #:*gic* #:*flow* #:*sb* #:*sysctr* #:*soc-cpu* #:*soc-ns*
    #:soc-cpu-reset-vector #:soc-cpu-running #:soc-counter
    #:soc-reset #:soc-insert-sd #:soc-insert-emmc #:soc-share-emmc #:soc-advance #:soc-read32 #:soc-write32 #:soc-read #:soc-write))

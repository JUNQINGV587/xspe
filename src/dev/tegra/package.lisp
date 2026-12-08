;;;; package.lisp - the DEV.TEGRA package: the blocks of NVIDIA's Tegra SoCs, each derived from its family's baseline.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :dev.tegra
  (:use :cl :core :lib :dev :dev.i2c :dev.spi :dev.gpio :dev.fb :dev.sdcard :dev.sdhci)
  (:export
    ;; I2C (i2c.lisp)
    #:tegra-i2c #:make-tegra-i2c #:ti2c-bus #:ti2c-read #:ti2c-write
    ;; SPI (spi.lisp)
    #:tegra-spi #:make-tegra-spi #:tspi-bus #:tspi-reset #:tspi-read #:tspi-write
    ;; GPIO (gpio.lisp)
    #:tegra-gpio #:make-tegra-gpio #:tgpio-read #:tgpio-write #:tgpio-drive
    ;; SDMMC (sdmmc.lisp)
    #:tegra-sdmmc #:make-tegra-sdmmc #:tsdmmc-reset #:tsdmmc-read #:tsdmmc-write
    ;; MC and EMC (mc.lisp)
    #:tegra-mc #:make-tegra-mc #:tmc-read #:tmc-write #:tmc-dram-mib #:tmc-translate #:tmc-ptb
    #:tegra-emc #:make-tegra-emc #:temc-read #:temc-write
    ;; DC (dc.lisp)
    #:tegra-dc #:make-tegra-dc #:tdc-read #:tdc-write #:tdc-frame #:tdc-fetch #:tdc-hash
    #:tdc-general-syncpt #:tdc-frame-syncpt #:tdc-frame-syncpt-done #:tdc-spt-n #:+dc-no-syncpt+
    ;; DSI (dsi.lisp)
    #:tegra-dsi #:make-tegra-dsi #:tdsi-read #:tdsi-write
    ;; SE (se.lisp)
    #:tegra-se #:make-tegra-se #:tse-attach #:tse-read #:tse-write #:tse-keys #:tse-iova
    ;; TSEC (tsec.lisp)
    #:tegra-tsec #:make-tegra-tsec #:ttsec-read #:ttsec-write #:ttsec-imem #:ttsec-dmem #:ttsec-answer #:ttsec-answered
    ;; host1x (host1x.lisp)
    #:tegra-host1x #:make-tegra-host1x #:th1x-reset #:th1x-incr #:th1x-read #:th1x-write
    ;; DFLL (dfll.lisp)
    #:tegra-dfll #:make-tegra-dfll #:tdfll-reset #:tdfll-read #:tdfll-write
    ;; GM20B (gm20b.lisp)
    #:+gm20b-bar0+ #:+gm20b-boot0+ #:tgm20b-read #:tgm20b-write #:tgm20b-bar1-read #:tgm20b-bar1-write))

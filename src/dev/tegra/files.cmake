# SPDX-License-Identifier: GPL-3.0-or-later
# The blocks of NVIDIA's Tegra SoCs, named as Tegra names them, each derived
# from its family in src/dev: I2C (src/dev/i2c's bus), SPI (src/dev/spi's
# bus), GPIO (src/dev/gpio),
# SDMMC (src/dev/sdhci), DC (src/dev/fb); MC, EMC, DSI, SE, TSEC, host1x and
# the DFLL on the baseline device (src/dev/dev).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/i2c.lisp
    ${CMAKE_CURRENT_LIST_DIR}/spi.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gpio.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sdmmc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dsi.lisp
    ${CMAKE_CURRENT_LIST_DIR}/se.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tsec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/host1x.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dfll.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gm20b.lisp)

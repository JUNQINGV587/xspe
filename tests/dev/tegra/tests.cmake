# SPDX-License-Identifier: GPL-3.0-or-later
# Tegra's blocks (src/dev/tegra) and the families they derive from, in a
# build with them (the nx machine's lle mode): I2C with the PMIC,
# GPIO, MC and EMC, SDMMC with an SD card, DC, DSI, SE, TSEC.
if(XSPE_TEGRA)
    xspe_eval_test(dev_tegra ${XSPE_CORE} ${XSPE_LIB} ${XSPE_DEV} ${XSPE_I2C} ${XSPE_SPI} ${XSPE_GPIO} ${XSPE_FB}
        ${XSPE_BLK} ${XSPE_SDCARD} ${XSPE_SDHCI} ${XSPE_TEGRA} ${CMAKE_CURRENT_LIST_DIR}/tegra.lisp)
endif()

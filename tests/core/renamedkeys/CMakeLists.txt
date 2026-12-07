# SPDX-License-Identifier: GPL-3.0-or-later
# A project with cmake/renamed.cmake and the renamed keys' declarations alone, configured by renamedkeys.cmake
# over caches as old trees left them
cmake_minimum_required(VERSION 3.28)
project(renamedkeys NONE)
include(${XSPE_SRC}/cmake/renamed.cmake)
include(${XSPE_SRC}/tests/input.cmake)
xspe_renamed_keys()
option(XSPE_GBSM83_SST "Fetch SingleStepTests/sm83 for the gbsm83_sst tests" OFF)
xspe_test_input(XSPE_SST_GBSM83_DIR PATH "a SingleStepTests/sm83 checkout" gbsm83_sst)

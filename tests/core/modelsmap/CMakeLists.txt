# SPDX-License-Identifier: GPL-3.0-or-later
# tests/core/modelsmap.cmake's project: a family DUO with the models one, two and three (fam/model/), a machine's
# default list DEFAULT (";" a list), then what a family's files.cmake does: the old key read, the list checked
cmake_minimum_required(VERSION 3.28)
project(modelsmap NONE)
include(${XSPE_SRC}/cmake/models.cmake)
if(NOT DEFINED CACHE{XSPE_DUO_MODELS})
    set(XSPE_DUO_MODELS ${DEFAULT} CACHE STRING "the machine's default")
endif()
xspe_isa_old_model(duo XSPE_DUO_MODEL)
xspe_isa_models(duo ${CMAKE_CURRENT_SOURCE_DIR}/fam one)
string(REPLACE ";" " " shown "${XSPE_DUO_MODELS}")
message(STATUS "models: ${shown}")

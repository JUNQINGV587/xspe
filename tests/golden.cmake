# SPDX-License-Identifier: GPL-3.0-or-later
# Run ctil and compare what it prints (stdout, then stderr, then the exit
# status as "[exit N]") with a golden file; -DACCEPT=ON writes the file.
# cmake -DCTIL=... -DMODE="--eval" -DINPUT="a.lisp;b.lisp" -DEXPECTED=f.out
#       [-DSRC=<source tree>] [-DBIN=<build tree>] [-DACCEPT=ON] -P golden.cmake
# MODE is split as a shell command line ("--emit <file>.c" for lowering
# rejections); INPUT is a CMake list.
include(${CMAKE_CURRENT_LIST_DIR}/goldcmp.cmake)
separate_arguments(mode_args UNIX_COMMAND "${MODE}")
execute_process(COMMAND ${CTIL} ${mode_args} ${INPUT}
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
golden_check("${out}${err}[exit ${rc}]\n" "${EXPECTED}")

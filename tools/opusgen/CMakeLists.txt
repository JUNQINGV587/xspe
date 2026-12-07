# SPDX-License-Identifier: GPL-3.0-or-later
# opusgen: the tables of the Opus decoder, src/lib/opus/gen/*.lisp (committed), from the source of RFC 6716's
# Appendix A; built with XSPE_OPUS_VECTORS (cmake/opus.cmake), which extracts that source.
add_executable(opusgen opusgen.c)
target_compile_options(opusgen PRIVATE -Wall -Wextra)

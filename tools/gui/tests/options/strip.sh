#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A `cmake -LH` listing (or `gui --options`) without its values and without
# CMAKE_INSTALL_PREFIX: "// doc" and "NAME:TYPE" lines (tests/options/golden.sh)
awk '/^\/\/ / { doc = $0; next }
     /^[A-Za-z_0-9]+:[A-Z]+=/ { split($0, p, "="); if (p[1] != "CMAKE_INSTALL_PREFIX:PATH") print doc "\n" p[1]; doc = "" }'

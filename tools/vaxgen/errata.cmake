# SPDX-License-Identifier: GPL-3.0-or-later
# The input vaxgen is built with: binutils' include/opcode/vax.h with each
# line the VAX Architecture Reference Manual contradicts corrected (the
# ERRATA of vaxgen.c, which checks the result). Stops when binutils' header
# no longer has a wrong line (a newer binutils fixed it): the entry goes,
# here and in vaxgen.c.
#   cvtgf "rgwh" -> "rgwf": CVTGF converts G_floating to F_floating
#   [VAXARM], "CVT" (unverified).
# xspe_vax_errata(<in vax.h> <out dir>): writes <out dir>/opcode/vax.h
function(xspe_vax_errata in out)
    file(READ ${in} h)
    foreach(fix "\"cvtgf\",\t{\"rgwh\"|\"cvtgf\",\t{\"rgwf\"")
        string(REPLACE "|" ";" pair "${fix}")
        list(GET pair 0 wrong)
        list(GET pair 1 right)
        string(FIND "${h}" "${wrong}" at)
        if(at EQUAL -1)
            message(FATAL_ERROR "vaxgen erratum no longer applies to ${in} (binutils fixed it?): ${wrong}")
        endif()
        string(REPLACE "${wrong}" "${right}" h "${h}")
    endforeach()
    file(WRITE ${out}/opcode/vax.h "${h}")
endfunction()

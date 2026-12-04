# SPDX-License-Identifier: GPL-3.0-or-later
# pdp11gen: binutils' opcodes/pdp11-opc.c -> src/isa/pdp11/gen/opcodes.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides binutils.
# The table is compiled into the generator as it is (plain data).
add_executable(pdp11gen pdp11gen.c ${XSPE_PDP11_OPC})
target_include_directories(pdp11gen PRIVATE ${XSPE_BINUTILS_DIR}/include)
target_compile_options(pdp11gen PRIVATE -Wall -Wextra)
set_source_files_properties(${XSPE_PDP11_OPC} PROPERTIES COMPILE_OPTIONS "-w")

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json xspe_cpm_json)
string(JSON XSPE_BINUTILS_VERSION GET "${xspe_cpm_json}" binutils version)
# the targets, NAME:binutils-extensions: one per CPU model of
# src/isa/pdp11/model. The sets are gas's -mcpu and -mmachine sets
# (gas/config/tc-pdp11.c set_cpu_model, set_machine_model); a model with
# a floating point option (the KEV11's FIS, an FP11) adds fis or fpp, as
# the maintainer chose one model per variant sold. Add a model's target
# here and regenerate.
set(XSPE_PDP11GEN_ARGS -v ${XSPE_BINUTILS_VERSION}
    -t lsi11:basic,leis,mxps
    -t lsi11kev:basic,leis,mxps,eis,fis
    -t pdp1134:basic,leis,eis,mxps
    -t pdp1134f:basic,leis,eis,mxps,fpp
    -t pdp1145:basic,leis,eis,spl
    -t pdp1145f:basic,leis,eis,spl,fpp
    -t pdp1170:basic,leis,eis,spl
    -t pdp1170f:basic,leis,eis,spl,fpp
    -t j11:basic,leis,csm,eis,mfpt,mproc,mxps,spl,fpp CACHE INTERNAL "")

# rewrite the committed file (then review and commit it)
add_custom_target(pdp11-regen
    COMMAND pdp11gen ${XSPE_PDP11GEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/pdp11/gen/opcodes.lisp
    COMMENT "Regenerating src/isa/pdp11/gen from binutils ${XSPE_BINUTILS_VERSION}")

# SPDX-License-Identifier: GPL-3.0-or-later
# The PS3 autotests (github.com/AlexAltea/ps3autotests): prebuilt programs
# whose output on a real PS3 is in <name>.expected. ECL boots each through
# the loader and the HLE (run.lisp) and compares, as run-tests.py does.
# The harness is ECL's (compiled), so it runs under LPS3_ECL_ORACLE only.
# -DLPS3_AUTOTESTS=<checkout>; the tests are skipped when it is absent.
set(LPS3_AUTOTESTS "$ENV{HOME}/ps3autotests" CACHE PATH "a ps3autotests checkout (read only)")
# Tests of run-tests.py: <dir>:<output mode>. Those it comments out
# (too long, or a wrong .expected) are not registered.
set(auto_tests
    cpu/basic:tty
    cpu/ppu_branch:file
    cpu/ppu_float_arithmetic:file
    cpu/ppu_float_compare:file
    cpu/ppu_float_conversion:file
    cpu/ppu_float_load:file
    cpu/ppu_float_store:file
    cpu/ppu_integer_arithmetic:file
    cpu/ppu_integer_compare:file
    cpu/ppu_integer_logical:file
    cpu/ppu_integer_rotate:file
    cpu/ppu_integer_shift:file
    cpu/ppu_vector_integer_arithmetic:file
    lv2/sys_event_flag:tty
    lv2/sys_process:tty
    lv2/sys_semaphore:tty
    rsx/methods_pfifo_puller:file
    rsx/methods_sce_driver:file)
# Known failures: registered WILL_FAIL, so a fix shows as a failure to remove
# from this list. What is left in them is not the emulated machine's to give:
#  - ppu_float_arithmetic, ppu_float_conversion: a single result is printed
#    as a u64 (*(uint64_t*)&float), whose low word is whatever the stack
#    held: on the PS3, words the firmware's PRX code left there (strings
#    such as "prx\0") and the console's stack addresses. Every other
#    difference is gone.
#  - sys_process: _sys_process_get_paramsfo of a process with no PARAM.SFO
#    (64 undocumented bytes on the console), and an fs descriptor object
#    that LV2 still counts after fclose.
#  - methods_sce_driver: four flip-flags reads where the console's vblank
#    on head 1 raced the test and cleared the queued bit (timing).
set(auto_xfail ppu_float_arithmetic ppu_float_conversion sys_process methods_sce_driver)
if(LPS3_ECL_ORACLE)
    set(auto_dir ${CMAKE_CURRENT_LIST_DIR})
    set(auto_bin ${CMAKE_CURRENT_BINARY_DIR}/auto)
    set(auto_src ${LPS3_CORE} ${LPS3_LIB} ${LPS3_PPC} ${LPS3_RSX} ${LPS3_LV2} ${LPS3_LOADER})
    add_test(NAME auto_fasl
        COMMAND ${CMAKE_COMMAND} -DECL=${LPS3_ECL} -DOUT=${auto_bin}/fasl "-DINPUT=${auto_src}"
            -P ${auto_dir}/fasl.cmake)
    set_tests_properties(auto_fasl PROPERTIES FIXTURES_SETUP auto_fasl TIMEOUT 1200 LABELS oracle)
    foreach(t ${auto_tests})
        string(REPLACE ":" ";" t ${t})
        list(GET t 0 dir)
        list(GET t 1 mode)
        get_filename_component(name ${dir} NAME)
        add_test(NAME auto_${name}
            COMMAND ${CMAKE_COMMAND} -DECL=${LPS3_ECL} -DDIR=${LPS3_AUTOTESTS}/tests/${dir} -DMODE=${mode}
                -DFASL=${auto_bin}/fasl "-DINPUT=${auto_src}" -DRUN=${auto_dir}/run.lisp
                -DOUT=${auto_bin}/${name} -P ${auto_dir}/auto.cmake)
        set_tests_properties(auto_${name} PROPERTIES FIXTURES_REQUIRED auto_fasl
            SKIP_REGULAR_EXPRESSION "SKIP: " TIMEOUT 3000 LABELS "auto;oracle")
        if(name IN_LIST auto_xfail)
            set_tests_properties(auto_${name} PROPERTIES WILL_FAIL ON)
        endif()
    endforeach()
endif()

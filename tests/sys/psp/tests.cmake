# SPDX-License-Identifier: GPL-3.0-or-later
# The PSP (src/sys/psp), in a build of it (XSPE_MACHINE=psp): pspautotests' CPU and thread programs
# [PSPAUTOTESTS], prebuilt PRX files whose output on a PSP is in <name>.expected, each run by the emulator
# binary and its output compared with the console's (auto.cmake): psp_auto_<family>_<folder>_<name>.
# XSPE_TEST_PSPAUTOTESTS names the suite's checkout (-DXSPE_PSPAUTOTESTS_SUITE=ON fetches the pinned one);
# empty, they are not registered.
include(${PROJECT_SOURCE_DIR}/tests/input.cmake)
if(TARGET ${XSPE_PREFIX} AND XSPE_MACHINE STREQUAL "psp")
    xspe_test_input(XSPE_TEST_PSPAUTOTESTS PATH "a hrydgard/pspautotests checkout (read only)" psp_auto_*)
    if(XSPE_TEST_PSPAUTOTESTS_GIVEN AND NOT EXISTS "${XSPE_TEST_PSPAUTOTESTS}/tests/cpu/cpu_alu/cpu_alu.prx")
        message(FATAL_ERROR "XSPE_TEST_PSPAUTOTESTS=${XSPE_TEST_PSPAUTOTESTS} has no tests/cpu/cpu_alu/cpu_alu.prx: it is not a pspautotests checkout")
    endif()
endif()
# Every program of the suite's tests/cpu, as <folder>/<name>
set(psp_auto_cpu
    cop0/eret cpu_alu/allegrex_encodings cpu_alu/branch_link_ra cpu_alu/cpu_alu cpu_alu/cpu_branch
    cpu_alu/cpu_branch2 cpu_alu/cpu_div cpu_alu/shift_encodings delayslot/branch exec/exec_addr fpu/denormal
    fpu/fcr fpu/fpu fpu/fpu_branch fpu/fpu_branch_hazard fpu/fpu_nan fpu/rounding fpu/roundmode icache/icache
    jump/unaligned lsu/cacheop lsu/llsc lsu/lsu vfpu/callout vfpu/colors vfpu/convert vfpu/convert_scaled
    vfpu/exact vfpu/fcr31 vfpu/gum vfpu/matrix vfpu/minmax vfpu/minmax_tie vfpu/minmax_zero vfpu/nan_gen
    vfpu/overlap vfpu/overlap_vcrsp vfpu/prefix_branch vfpu/prefix_consume vfpu/prefix_ctrl vfpu/prefix_lanes
    vfpu/prefix_load vfpu/prefix_sat vfpu/prefix_unpack vfpu/prefixes vfpu/signed_zero vfpu/specials
    vfpu/undefined vfpu/vavg vfpu/vbranch vfpu/vbranch_hazard vfpu/vector vfpu/vfim vfpu/vregs vfpu/vrnd
    vfpu/vrot)
# Known failures (<family>/<folder>/<name>): registered WILL_FAIL, so a fix shows as a failure to take off
# this list. Each with where it parts from the console's output, or stops:
set(psp_auto_xfail
    cpu/cop0/eret                   # a kernel-mode program: coprocessor 0 (EXL, EPC, ERET) is refused
    cpu/lsu/cacheop                 # no data cache: an uncached read sees a cached store at once
    cpu/vfpu/prefix_consume         # VUC2I.S with S's swizzle past its lane, as prefix_unpack
    cpu/vfpu/prefix_unpack          # an unpack's S swizzle past its lanes reads a zero here; the console
                                    # replays an earlier prefixed value, a rule the suite's own note says
                                    # "is recorded rather than understood"
    cpu/vfpu/vbranch_hazard         # BVT sees MTVC's CC at once here; the suite's note on the console:
                                    # "more than two; three is on the edge and varies, six is enough"
)
# Every program of the suite's tests/threads that has its PRX (semaphore_greater_than_zero has none)
set(psp_auto_threads
    alarm/alarm alarm/cancel/cancel alarm/pending/pending alarm/refer/refer alarm/set/set callbacks/afterwait
    callbacks/callbacks callbacks/cancel callbacks/cbtimeout callbacks/check callbacks/combos callbacks/count
    callbacks/create callbacks/delete callbacks/delivery callbacks/exit callbacks/intrnotify callbacks/nested
    callbacks/notify callbacks/otherthread callbacks/recursion callbacks/refer callbacks/releasewait
    callbacks/waittypes events/cancel/cancel events/clear/clear events/create/create events/delete/delete
    events/events events/poll/poll events/refer/refer events/set/set events/wait/wait fpl/allocate fpl/cancel
    fpl/create fpl/delete fpl/fpl fpl/free fpl/priority fpl/refer fpl/tryallocate k0/k0 lwmutex/callbacks
    lwmutex/create lwmutex/delete lwmutex/lock lwmutex/priority lwmutex/refer lwmutex/try lwmutex/try600
    lwmutex/unlock mbx/cancel/cancel mbx/create/create mbx/delete/delete mbx/mbx mbx/poll/poll
    mbx/priority/priority mbx/receive/receive mbx/refer/refer mbx/send/send msgpipe/cancel msgpipe/create
    msgpipe/data msgpipe/delete msgpipe/msgpipe msgpipe/receive msgpipe/refer msgpipe/send msgpipe/tryreceive
    msgpipe/trysend mutex/cancel mutex/create mutex/delete mutex/lock mutex/mutex mutex/priority mutex/refer
    mutex/try mutex/unlock mutex/unlock2 returnstatus/returnstatus scheduling/alarmcosts scheduling/callcosts
    scheduling/costs scheduling/delaylen scheduling/delayzero scheduling/dispatch scheduling/dispatchwake
    scheduling/handoff scheduling/mutexhandoff scheduling/preemptsyscall scheduling/preemptuser
    scheduling/readyqueue scheduling/scheduling scheduling/syscallkinds scheduling/vblankwake
    scheduling/waittimeouts semaphores/cancel semaphores/create semaphores/delete semaphores/fifo
    semaphores/poll semaphores/priority semaphores/refer semaphores/semaphores semaphores/signal
    semaphores/wait threads/change threads/create threads/exitstatus threads/extend threads/kernel/priority
    threads/profiler threads/refer threads/release threads/rotate threads/stackfree threads/start
    threads/suspend threads/terminate threads/termsuspended threads/threadend threads/threadmanidlist
    threads/threadmanidtype threads/threads tls/allocate tls/create tls/delete tls/free tls/get
    tls/kernel/partition tls/memory tls/partition tls/priority tls/refer tls/timeout vpl/allocate vpl/cancel
    vpl/create vpl/delete vpl/fifo vpl/free vpl/memory vpl/order vpl/priority vpl/refer vpl/try vpl/vpl
    vtimers/cancelhandler vtimers/create vtimers/delete vtimers/getbase vtimers/gettime vtimers/interrupt
    vtimers/pending/cancelpending vtimers/pending/pending vtimers/refer vtimers/sethandler vtimers/settime
    vtimers/start vtimers/stop vtimers/vtimer wakeup/wakeup)
# The kernel's objects this machine does not describe yet, by family
list(APPEND psp_auto_xfail
    # alarms not described yet
    threads/alarm/alarm threads/alarm/cancel/cancel threads/alarm/pending/pending threads/alarm/refer/refer
    threads/alarm/set/set
    # callbacks not described yet
    threads/callbacks/afterwait threads/callbacks/callbacks threads/callbacks/cancel
    threads/callbacks/cbtimeout threads/callbacks/check threads/callbacks/combos threads/callbacks/count
    threads/callbacks/create threads/callbacks/delete threads/callbacks/delivery threads/callbacks/exit
    threads/callbacks/intrnotify threads/callbacks/nested threads/callbacks/notify
    threads/callbacks/otherthread threads/callbacks/recursion threads/callbacks/refer
    threads/callbacks/releasewait threads/callbacks/waittypes
    # event flags not described yet
    threads/events/cancel/cancel threads/events/clear/clear threads/events/create/create
    threads/events/delete/delete threads/events/events threads/events/poll/poll threads/events/refer/refer
    threads/events/set/set threads/events/wait/wait
    # fixed pools not described yet
    threads/fpl/allocate threads/fpl/cancel threads/fpl/create threads/fpl/delete threads/fpl/fpl
    threads/fpl/free threads/fpl/priority threads/fpl/refer threads/fpl/tryallocate
    # the kernel thread's state not described yet
    threads/k0/k0
    # lightweight mutexes not described yet
    threads/lwmutex/callbacks threads/lwmutex/create threads/lwmutex/delete threads/lwmutex/lock
    threads/lwmutex/priority threads/lwmutex/refer threads/lwmutex/try threads/lwmutex/try600
    threads/lwmutex/unlock
    # message boxes not described yet
    threads/mbx/cancel/cancel threads/mbx/create/create threads/mbx/delete/delete threads/mbx/mbx
    threads/mbx/poll/poll threads/mbx/priority/priority threads/mbx/receive/receive threads/mbx/refer/refer
    threads/mbx/send/send
    # message pipes not described yet
    threads/msgpipe/cancel threads/msgpipe/create threads/msgpipe/data threads/msgpipe/delete
    threads/msgpipe/msgpipe threads/msgpipe/receive threads/msgpipe/refer threads/msgpipe/send
    threads/msgpipe/tryreceive threads/msgpipe/trysend
    # mutexes not described yet
    threads/mutex/cancel threads/mutex/create threads/mutex/delete threads/mutex/lock threads/mutex/mutex
    threads/mutex/priority threads/mutex/refer threads/mutex/try threads/mutex/unlock threads/mutex/unlock2
    # a thread's return status
    threads/returnstatus/returnstatus
    # the scheduler's costs and orders not described yet
    threads/scheduling/alarmcosts threads/scheduling/callcosts threads/scheduling/costs
    threads/scheduling/delaylen threads/scheduling/delayzero threads/scheduling/dispatch
    threads/scheduling/dispatchwake threads/scheduling/handoff threads/scheduling/mutexhandoff
    threads/scheduling/preemptsyscall threads/scheduling/preemptuser threads/scheduling/readyqueue
    threads/scheduling/scheduling threads/scheduling/syscallkinds threads/scheduling/vblankwake
    threads/scheduling/waittimeouts
    # semaphores in part
    threads/semaphores/cancel threads/semaphores/create threads/semaphores/delete threads/semaphores/fifo
    threads/semaphores/poll threads/semaphores/priority threads/semaphores/refer threads/semaphores/semaphores
    threads/semaphores/signal threads/semaphores/wait
    # the thread functions in part
    threads/threads/change threads/threads/create threads/threads/exitstatus threads/threads/extend
    threads/threads/kernel/priority threads/threads/profiler threads/threads/refer threads/threads/release
    threads/threads/rotate threads/threads/stackfree threads/threads/start threads/threads/suspend
    threads/threads/terminate threads/threads/termsuspended threads/threads/threadend
    threads/threads/threadmanidlist threads/threads/threadmanidtype
    # thread-local storage not described yet
    threads/tls/allocate threads/tls/create threads/tls/delete threads/tls/free threads/tls/get
    threads/tls/kernel/partition threads/tls/memory threads/tls/partition threads/tls/priority
    threads/tls/refer threads/tls/timeout
    # variable pools not described yet
    threads/vpl/allocate threads/vpl/cancel threads/vpl/create threads/vpl/delete threads/vpl/fifo
    threads/vpl/free threads/vpl/memory threads/vpl/order threads/vpl/priority threads/vpl/refer
    threads/vpl/try threads/vpl/vpl
    # virtual timers not described yet
    threads/vtimers/cancelhandler threads/vtimers/create threads/vtimers/delete threads/vtimers/getbase
    threads/vtimers/gettime threads/vtimers/interrupt threads/vtimers/pending/cancelpending
    threads/vtimers/pending/pending threads/vtimers/refer threads/vtimers/sethandler threads/vtimers/settime
    threads/vtimers/start threads/vtimers/stop threads/vtimers/vtimer
    # wakeup counts not described yet
    threads/wakeup/wakeup
)
if(TARGET ${XSPE_PREFIX} AND XSPE_MACHINE STREQUAL "psp" AND XSPE_TEST_PSPAUTOTESTS_GIVEN)
    foreach(family cpu threads)
        foreach(t ${psp_auto_${family}})
            string(REPLACE "/" "_" id ${family}_${t})
            add_test(NAME psp_auto_${id}
                COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${XSPE_PREFIX}>
                    -DPROGRAM=${XSPE_TEST_PSPAUTOTESTS}/tests/${family}/${t}.prx
                    -DOUT=${CMAKE_CURRENT_BINARY_DIR}/psp_auto/${id} -P ${CMAKE_CURRENT_LIST_DIR}/auto.cmake)
            set_tests_properties(psp_auto_${id} PROPERTIES TIMEOUT 300 LABELS psp_auto)
            if(${family}/${t} IN_LIST psp_auto_xfail)
                set_tests_properties(psp_auto_${id} PROPERTIES WILL_FAIL ON)
            endif()
        endforeach()
    endforeach()
endif()
# the committed gen/sce.lisp against a fresh run of pspgen (any build with XSPE_REGEN)
if(XSPE_REGEN AND TARGET pspgen)
    add_test(NAME psp_sce_regen
        COMMAND ${CMAKE_COMMAND} -DPSPGEN=$<TARGET_FILE:pspgen> -DVERSION=${XSPE_PSPSDK_VERSION}
            -DIN=${XSPE_PSPSDK_DIR}/src/user/pspkerror.h -DOUT=${CMAKE_CURRENT_BINARY_DIR}/pspgen
            -DREF=${PROJECT_SOURCE_DIR}/src/sys/psp/gen/sce.lisp -P ${CMAKE_CURRENT_LIST_DIR}/regen.cmake)
endif()

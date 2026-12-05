| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 7.54 ± 1.01 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 27.48 ± 3.95 | | 1 | |
| gpu | vkCmdDispatch | heavy | 0.3229 ± 0.0135 | groups of 64: 14.64 ± 0.00662 | 4 | 0% |
| cpu_record | vkCmdDispatch | heavy | 14.43 ± 0.288 | groups of 64: 0.0001582 ± 3.97e-05 | 4 | 4% |
| gpu | vkCmdDispatch | trivial | 6.702 ± 0.428 | groups of 64: 0.5948 ± 0.0216 | 4 | 7% |
| cpu_record | vkCmdDispatch | trivial | 14.16 ± 0.0519 | groups of 64: 2.76e-05 ± 6.47e-06 | 4 | 1% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 482.2 ± 0.314 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 44.13 ± 0.916 | | 1 | |
| gpu | vkCmdDispatch | medium | 8.062 ± 0.459 | groups of 64: 0.6031 ± 0.02 | 4 | 7% |
| cpu_record | vkCmdDispatch | medium | 14.22 ± 0.027 | groups of 64: 5.13e-05 ± 3.43e-06 | 4 | 0% |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 543.5 ± 0.494 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 44.32 ± 0.804 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 34.23 ± 14.7 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 35.54 ± 0.43 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 48.3 ± 15.2 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 13.33 ± 0.125 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 6.84 ± 2.5 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 21.79 ± 0.279 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 6.84 ± 0.254 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 14.16 ± 0.211 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 562.4 ± 0.58 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 44.56 ± 0.456 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 1412 ± 17.9 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 44.47 ± 0.374 | | 1 | |

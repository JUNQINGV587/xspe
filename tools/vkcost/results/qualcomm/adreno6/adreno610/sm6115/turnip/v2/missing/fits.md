| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 552.9 ± 307 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 2515 ± 334 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 2344 ± 457 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 2587 ± 42.5 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 4412 ± 459 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 2547 ± 60.3 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 4.972e+04 ± 0.0559 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 2514 ± 71.8 | | 1 | |

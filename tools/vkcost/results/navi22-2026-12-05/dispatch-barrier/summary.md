
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 7.5 ns (N=4096) | 7.2 ns..8.0 ns | 80 ns | 7.7 ns | 27 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 34 ns (N=4096) | 33 ns..36 ns | 80 ns | 35 ns | 36 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 6.8 ns (N=4096) | 6.8 ns..7.0 ns | 80 ns | 6.9 ns | 22 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 6.8 ns (N=4096) | 6.8 ns..6.8 ns | 120 ns | 6.9 ns | 14 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 48 ns (N=4096) | 48 ns..48 ns | 240 ns | 48 ns | 13 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

No draw case in these runs (vkcost --only).

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 7.2 ns | 48 ns | 600 ns | 9467 ns |
| medium | 8.6 ns | 50 ns | 611 ns | 9643 ns |
| heavy | 15 ns | 936 ns | 15.0 us | 239.9 us |
| **median** | 8.6 ns | 50 ns | 611 ns | 9643 ns |

Median over every dispatch case: 606 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 482 ns (N=4096) | 481 ns..483 ns | 760 ns | 481 ns | 44 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 543 ns (N=4096) | 542 ns..545 ns | 760 ns | 534 ns | 44 ns |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 562 ns (N=4096) | 562 ns..564 ns | 760 ns | 562 ns | 45 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 1412 ns (N=4096) | 1387 ns..1419 ns | 1440 ns | 1413 ns | 44 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|

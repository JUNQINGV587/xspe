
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

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

No draw case in these runs (vkcost --only).

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

No dispatch case in these runs (vkcost --only).

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 553 ns (N=4096) | 448 ns..1086 ns | 1126 ns | 595 ns | 2515 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 2344 ns (N=4096) | 1463 ns..2346 ns | 1722 ns | 2721 ns | 2587 ns |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 4412 ns (N=4096) | 3547 ns..4413 ns | 11.8 us | 2458 ns | 2547 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 49.7 us (N=1024) | 49.7 us..49.7 us | 64.3 us | 47.1 us | 2514 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|

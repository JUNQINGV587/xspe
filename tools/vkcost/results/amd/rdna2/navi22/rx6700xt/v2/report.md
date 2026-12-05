# A dispatch followed by a barrier, on the RX 6700 XT (case set 2)

`dispatch-barrier/`: five runs of `tools/vkcost --only ispatch` (`--seed 1` to `5`), 2026-12-05 08:56 to 08:57
(UTC-3), the GPU alone, built from #261's branch: case set 1 and its case "pair dispatch+barrier", which is case set
2 once #261 records it (fingerprint 6ff8ed89c8539916). The machine is `../v1/report.md`'s.

A dispatch of the medium compute shader followed by a
compute-to-compute barrier, against the same dispatch left to overlap the next:

| groups of 64 | dispatch alone | dispatch + barrier |
|---|---|---|
| 1 | 8.6 ns | 482 ns |
| 16 | (no case) | 544 ns |
| 64 | 50 ns | 562 ns |
| 1024 | 611 ns | 1.41 us |

A barrier after each dispatch costs about half a microsecond: the dispatch drains
before the next one starts. The `navi22` model does not have it: its case set has
no such case.


## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 560 ns | 0.0 ns | 108 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.2 ns | 600 ns | 0.0 ns | 120 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 240 ns | 0.0 ns | 116 ns |
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.2 ns (N=4096) | 0.1 ns..0.2 ns | 620 ns | 0.0 ns | 74 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 168 ns (N=4096) | 167 ns..168 ns | 120 ns | 168 ns | 26 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 1189 ns (N=4096) | 1170 ns..1200 ns | 840 ns | 1185 ns | 169 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.2 ns (N=4096) | 0.1 ns..0.2 ns | 520 ns | 0.0 ns | 204 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.2 ns | 440 ns | 0.0 ns | 121 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 70 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 124 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 200 ns | 0.0 ns | 103 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 176 ns (N=4096) | 175 ns..176 ns | 120 ns | 176 ns | 34 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 102 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 182 ns (N=4096) | 181 ns..182 ns | 160 ns | 182 ns | 30 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.2 ns | 600 ns | 0.0 ns | 88 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 380 ns | 0.0 ns | 103 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 520 ns | 0.0 ns | 137 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 98 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 560 ns | 0.0 ns | 192 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 1626 ns (N=4096) | 1626 ns..1627 ns | 2320 ns | 1626 ns | 189 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 680 ns | 0.0 ns | 96 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 680 ns | 0.0 ns | 134 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 118 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 440 ns | 0.0 ns | 108 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.2 ns | 600 ns | 0.0 ns | 108 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 75 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 92 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 88 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 341 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 76 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 76 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 72 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 90 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 96 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 440 ns | 0.0 ns | 74 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 440 ns | 0.0 ns | 91 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 1565 ns (N=4096) | 1560 ns..1573 ns | 2160 ns | 1567 ns | 292 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 680 ns | 0.0 ns | 75 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 72 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 1300 ns (N=4096) | 1300 ns..1300 ns | 920 ns | 1300 ns | 268 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.2 ns | 520 ns | 0.0 ns | 91 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 76 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 520 ns | 0.0 ns | 120 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 182 ns (N=4096) | 182 ns..182 ns | 160 ns | 182 ns | 32 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 400 ns | 0.0 ns | 106 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 93 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 31.3 us (N=4096) | 30.9 us..31.7 us | 190.2 us | 31.0 us | 1791 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 102 ns (N=4096) | 102 ns..103 ns | 1100 ns | 102 ns | 418 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 182.4 us (N=1024) | 181.9 us..182.7 us | 183.6 us | 182.5 us | 426 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 93 ns (N=4096) | 77 ns..102 ns | -40 ns | 100 ns | 413 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 69 ns (N=4096) | 62 ns..81 ns | 440 ns | 74 ns | 414 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 10.5 us (N=4096) | 10.5 us..10.5 us | 6920 ns | 10.5 us | 423 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 645 ns (N=4096) | 628 ns..646 ns | 13.3 us | 717 ns | 1769 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 274 ns (N=4096) | 235 ns..324 ns | 12.0 us | 289 ns | 419 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 71 ns (N=4096) | 61 ns..83 ns | 0.0 ns | 75 ns | 417 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 246.1 us (N=1024) | 243.5 us..248.6 us | 256.7 us | 245.9 us | 1771 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 220 ns (N=4096) | 218 ns..221 ns | 1420 ns | 221 ns | 1768 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 207 ns (N=4096) | 206 ns..207 ns | 2120 ns | 227 ns | 1765 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 216 ns (N=4096) | 190 ns..249 ns | 160 ns | 228 ns | 419 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 10.0 us (N=4096) | 10.0 us..10.0 us | 12.5 us | 9996 ns | 1783 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 5.04 ms (N=16) | 4.98 ms..5.19 ms | 5.24 ms | 5.03 ms | 2160 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 214 ns (N=4096) | 214 ns..214 ns | 1800 ns | 214 ns | 1771 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 2.92 ms (N=64) | 2.91 ms..2.93 ms | 2.92 ms | 2.92 ms | 436 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 87 ns (N=4096) | 70 ns..101 ns | 440 ns | 95 ns | 415 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 66 ns (N=4096) | 58 ns..77 ns | -40 ns | 70 ns | 415 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 202 ns (N=4096) | 201 ns..202 ns | 1680 ns | 211 ns | 1776 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 450.5 us (N=256) | 449.4 us..450.6 us | 445.4 us | 450.5 us | 431 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 641 ns (N=4096) | 632 ns..642 ns | 1360 ns | 710 ns | 1778 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 214 ns (N=4096) | 214 ns..215 ns | 2280 ns | 224 ns | 1767 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 203 ns (N=4096) | 196 ns..203 ns | 1120 ns | 222 ns | 1766 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 7288 ns (N=4096) | 6153 ns..8104 ns | 5680 ns | 7895 ns | 1736 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 316 ns (N=4096) | 309 ns..316 ns | 760 ns | 350 ns | 1719 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 2517 ns (N=4096) | 2515 ns..2522 ns | 5400 ns | 2650 ns | 1873 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 13.1 us (N=4096) | 13.0 us..13.2 us | 19.2 us | 12.9 us | 1882 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 2524 ns (N=4096) | 2521 ns..2527 ns | 6080 ns | 2507 ns | 1869 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 41.8 us (N=4096) | 41.6 us..42.0 us | 82.4 us | 42.1 us | 1755 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 10.4 us (N=4096) | 10.3 us..10.5 us | 12.4 us | 10.3 us | 1883 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 5035 ns (N=4096) | 5033 ns..5037 ns | 4440 ns | 5284 ns | 1732 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 1096 ns (N=4096) | 880 ns..1274 ns | 2120 ns | 1218 ns | 859 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 1274 ns (N=4096) | 1273 ns..1275 ns | 3640 ns | 1273 ns | 1700 ns |
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 3319 ns (N=4096) | 3009 ns..3620 ns | 3480 ns | 3478 ns | 900 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 20.2 us (N=4096) | 20.1 us..20.4 us | 41.2 us | 18.7 us | 1741 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 20.7 us (N=4096) | 20.6 us..20.7 us | 24.9 us | 20.7 us | 1885 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 11.4 us (N=4096) | 11.0 us..13.0 us | 21.2 us | 10.1 us | 1878 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 5474 ns (N=4096) | 5434 ns..5521 ns | 10.6 us | 5277 ns | 1874 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 160 ns (N=4096) | 153 ns..160 ns | 700 ns | 160 ns | 892 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 9988 ns (N=4096) | 9976 ns..9992 ns | 12.2 us | 9980 ns | 1876 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 27 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 8.8 ns (N=4096) | 8.8 ns..8.9 ns | -40 ns | 8.9 ns | 70 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 3.7 ns (N=4096) | 3.6 ns..3.8 ns | 520 ns | 3.7 ns | 59 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 6.9 ns (N=4096) | 6.9 ns..6.9 ns | 920 ns | 6.7 ns | 68 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.1 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 5.0 ns (N=4096) | 4.8 ns..5.1 ns | 400 ns | 4.9 ns | 48 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 4.0 ns (N=4096) | 4.0 ns..4.1 ns | 400 ns | 3.9 ns | 19 ns |
| vkCmdPushConstants | 16 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 10 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 78 ns (N=4096) | 76 ns..79 ns | 360 ns | 78 ns | 53 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 5.1 ns (N=4096) | 4.9 ns..5.2 ns | 560 ns | 5.0 ns | 53 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 4.5 ns (N=4096) | 4.5 ns..4.5 ns | 360 ns | 4.6 ns | 37 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.5 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.5 ns |
| vkCmdPushConstants | 4 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 9.2 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 8.4 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.6 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 14 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 32 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 129 ns (N=4096) | 113 ns..151 ns | 320 ns | 136 ns | 426 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.5 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.8 ns |
| vkCmdPushConstants | 64 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 10 ns |
| vkCmdPushConstants | 128 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 12 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 71 ns (N=4096) | 68 ns..73 ns | -40 ns | 72 ns | 99 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 147 ns (N=4096) | 146 ns..147 ns | 840 ns | 147 ns | 68 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 137 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 16 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 138 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.8 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 4.3 ns (N=4096) | 4.2 ns..4.5 ns | 440 ns | 4.3 ns | 121 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 15 ns (N=4096) | 15 ns..16 ns | -40 ns | 16 ns | 58 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 3.7 ns (N=4096) | 3.6 ns..3.7 ns | 360 ns | 3.6 ns | 35 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 11 ns (N=4096) | 11 ns..12 ns | 480 ns | 11 ns | 77 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 12 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 61 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.5 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 7.3 ns (N=4096) | 7.2 ns..8.3 ns | -40 ns | 7.5 ns | 39 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 11 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 4.5 ns (N=4096) | 4.5 ns..4.6 ns | 440 ns | 4.6 ns | 25 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 6.9 ns (N=4096) | 6.9 ns..6.9 ns | 920 ns | 6.7 ns | 22 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 14 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 149 ns (N=4096) | 149 ns..149 ns | 920 ns | 149 ns | 210 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 148 ns (N=4096) | 135 ns..148 ns | 720 ns | 148 ns | 250 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 217 ns (N=4096) | 217 ns..217 ns | 880 ns | 217 ns | 478 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 6.9 ns (N=4096) | 6.9 ns..6.9 ns | 880 ns | 6.7 ns | 65 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 3.9 ns (N=4096) | 3.7 ns..3.9 ns | 360 ns | 3.8 ns | 69 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 27 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 6.1 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 9.4 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 17 ns (N=4096) | 17 ns..17 ns | 920 ns | 17 ns | 76 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 3.5 ns (N=4096) | 3.5 ns..3.5 ns | 320 ns | 3.4 ns | 18 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 4.2 ns (N=4096) | 4.1 ns..4.2 ns | 440 ns | 4.1 ns | 45 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 91 ns (N=4096) | 89 ns..92 ns | 440 ns | 91 ns | 43 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 6.9 ns (N=4096) | 6.8 ns..6.9 ns | 840 ns | 6.7 ns | 38 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 6.1 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 16 ns (N=4096) | 16 ns..16 ns | 880 ns | 16 ns | 50 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.9 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 17 ns (N=4096) | 17 ns..17 ns | 780 ns | 17 ns | 76 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 147 ns (N=4096) | 147 ns..147 ns | 920 ns | 147 ns | 53 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 15 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 152 ns (N=4096) | 152 ns..153 ns | 920 ns | 152 ns | 92 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.8 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 152 ns (N=4096) | 133 ns..177 ns | 360 ns | 161 ns | 386 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 138 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 17 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 133 ns (N=4096) | 130 ns..136 ns | 760 ns | 135 ns | 60 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 87 ns (N=4096) | 86 ns..89 ns | 440 ns | 88 ns | 61 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 21 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 94 ns (N=4096) | 93 ns..94 ns | -40 ns | 94 ns | 615 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 20.2 us (N=4096) | 19.2 us..20.2 us | 11.2 us | 22.2 us | 4311 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 15.1 us (N=4096) | 13.9 us..15.1 us | 9040 ns | 16.6 us | 3369 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 47 ns (N=4096) | 47 ns..47 ns | -40 ns | 47 ns | 172 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 20.2 us (N=4096) | 20.1 us..20.2 us | 11.4 us | 22.1 us | 4692 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 26 ns (N=4096) | 23 ns..29 ns | -40 ns | 27 ns | 307 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 40 ns (N=4096) | 39 ns..40 ns | -40 ns | 40 ns | 179 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 58 ns (N=4096) | 57 ns..58 ns | -40 ns | 58 ns | 219 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 3742 ns (N=4096) | 3142 ns..4367 ns | 3360 ns | 4036 ns | 1117 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 25 ns (N=4096) | 22 ns..28 ns | -40 ns | 26 ns | 305 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 94 ns (N=4096) | 93 ns..94 ns | -40 ns | 94 ns | 314 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 20.2 us (N=4096) | 20.2 us..20.2 us | 12.3 us | 21.3 us | 4716 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 71 ns (N=4096) | 63 ns..80 ns | -40 ns | 74 ns | 312 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 25 ns (N=4096) | 23 ns..27 ns | -40 ns | 26 ns | 179 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 92 ns (N=4096) | 70 ns..94 ns | -40 ns | 102 ns | 612 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 76 ns (N=4096) | 75 ns..76 ns | -40 ns | 76 ns | 286 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 20.2 us (N=4096) | 20.2 us..20.2 us | 16.4 us | 20.5 us | 4306 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 68 ns (N=4096) | 55 ns..90 ns | -40 ns | 75 ns | 613 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 40 ns (N=4096) | 39 ns..40 ns | -40 ns | 40 ns | 307 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 93 ns (N=4096) | 73 ns..94 ns | -40 ns | 94 ns | 614 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 53 ns (N=4096) | 48 ns..59 ns | -40 ns | 56 ns | 284 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 58 ns (N=4096) | 57 ns..58 ns | -40 ns | 58 ns | 218 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 32 ns (N=4096) | 30 ns..35 ns | -40 ns | 33 ns | 219 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 54 ns (N=4096) | 49 ns..56 ns | -40 ns | 56 ns | 203 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 39 ns (N=4096) | 39 ns..40 ns | -40 ns | 40 ns | 178 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 15.1 us (N=4096) | 15.1 us..15.2 us | 13.5 us | 15.2 us | 3374 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 1273 ns (N=4096) | 1272 ns..1274 ns | 2840 ns | 1285 ns | 1111 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 4385 ns (N=4096) | 3750 ns..4946 ns | 4040 ns | 4707 ns | 1119 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 94 ns (N=4096) | 93 ns..94 ns | -40 ns | 94 ns | 312 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 64 ns (N=4096) | 57 ns..73 ns | -40 ns | 68 ns | 285 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 5036 ns (N=4096) | 5034 ns..5038 ns | 6680 ns | 5034 ns | 1291 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 10.1 us (N=4096) | 8570 ns..10.1 us | 6440 ns | 11.2 us | 2392 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 9405 ns (N=4096) | 9400 ns..9410 ns | 12.1 us | 9407 ns | 3089 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 62 ns (N=4096) | 56 ns..70 ns | -40 ns | 65 ns | 310 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 35 ns (N=4096) | 33 ns..38 ns | -40 ns | 37 ns | 219 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 24 ns (N=4096) | 22 ns..26 ns | -40 ns | 25 ns | 306 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 76 ns (N=4096) | 75 ns..76 ns | -40 ns | 76 ns | 284 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 10.1 us (N=4096) | 8602 ns..10.1 us | 6360 ns | 11.2 us | 2388 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 39 ns (N=4096) | 38 ns..40 ns | -40 ns | 40 ns | 178 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 6542 ns (N=4096) | 6534 ns..6557 ns | 8740 ns | 6540 ns | 2355 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 1829 ns (N=4096) | 1751 ns..1912 ns | 2480 ns | 1872 ns | 478 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 5040 ns (N=4096) | 5037 ns..5042 ns | 5280 ns | 5038 ns | 1290 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 1698 ns (N=4096) | 1620 ns..1778 ns | 2520 ns | 1739 ns | 479 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 197 ns (N=4096) | 196 ns..198 ns | 520 ns | 197 ns | 23 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 23.7 us (N=4096) | 23.1 us..24.7 us | 50.4 us | 23.2 us | 23 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 92.6 us (N=1024) | 92.5 us..95.2 us | 156.5 us | 92.5 us | 25 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 29 ns (N=4096) | 29 ns..29 ns | 440 ns | 29 ns | 14 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 460 ns (N=4096) | 460 ns..460 ns | 1280 ns | 460 ns | 22 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 129 ns (N=4096) | 129 ns..129 ns | 600 ns | 129 ns | 22 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 154 ns (N=4096) | 154 ns..154 ns | 1040 ns | 153 ns | 23 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 24.1 us (N=4096) | 23.2 us..25.1 us | 50.5 us | 23.6 us | 22 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 52 ns (N=4096) | 52 ns..53 ns | -40 ns | 53 ns | 30 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 34 ns (N=4096) | 33 ns..34 ns | 360 ns | 34 ns | 21 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 92.7 us (N=1024) | 92.6 us..92.8 us | 115.7 us | 92.5 us | 24 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 26.5 us (N=4096) | 26.4 us..26.6 us | 20.0 us | 26.1 us | 15 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 1607 ns (N=4096) | 1515 ns..1613 ns | 2440 ns | 1551 ns | 22 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 3024 ns (N=4096) | 2420 ns..3042 ns | 4620 ns | 3018 ns | 20 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 1841 ns (N=4096) | 1841 ns..1842 ns | 1800 ns | 1841 ns | 22 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 6088 ns (N=4096) | 6048 ns..6431 ns | 10.1 us | 5691 ns | 22 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 704 ns (N=4096) | 681 ns..727 ns | 1080 ns | 692 ns | 23 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 31 ns (N=4096) | 31 ns..31 ns | 320 ns | 31 ns | 20 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 5816 ns (N=4096) | 5795 ns..5829 ns | 6600 ns | 5778 ns | 23 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 4.0 ns | 2184 ns | 126 ns | 3392 ns | 3677 ns | 24.1 us | 38.3 us | 97.6 us |
| trivial, blend off, depth on | 3.5 ns | 3463 ns | 127 ns | 4524 ns | 3973 ns | 32.5 us | 38.4 us | 101.6 us |
| trivial, blend on, depth off | 4.1 ns | 5399 ns | 137 ns | 6284 ns | 3864 ns | 16.7 us | 38.3 us | 99.5 us |
| trivial, blend on, depth on | 3.6 ns | 5518 ns | 116 ns | 6476 ns | 4707 ns | 16.7 us | 38.3 us | 97.7 us |
| medium, blend off, depth off | 4.7 ns | 5992 ns | 145 ns | 7121 ns | 3963 ns | 31.3 us | 38.3 us | 101.2 us |
| medium, blend off, depth on | 3.6 ns | 6013 ns | 125 ns | 8966 ns | 3919 ns | 41.6 us | 38.3 us | 100.3 us |
| medium, blend on, depth off | 3.9 ns | 6095 ns | 116 ns | 6901 ns | 3959 ns | 12.7 us | 38.3 us | 98.5 us |
| medium, blend on, depth on | 6.7 ns | 6123 ns | 185 ns | 7222 ns | 3721 ns | 13.5 us | 38.3 us | 100.4 us |
| heavy, blend off, depth off | 6.9 ns | 92.9 us | 153 ns | 101.5 us | 4716 ns | 164.2 us | 38.3 us | 447.8 us |
| heavy, blend off, depth on | 6.9 ns | 93.0 us | 186 ns | 102.3 us | 3650 ns | 165.0 us | 38.3 us | 447.5 us |
| heavy, blend on, depth off | 3.6 ns | 93.0 us | 120 ns | 101.3 us | 4254 ns | 162.3 us | 38.3 us | 449.0 us |
| heavy, blend on, depth on | 5.7 ns | 92.9 us | 134 ns | 101.9 us | 4712 ns | 163.2 us | 38.3 us | 445.9 us |
| **median** | 4.0 ns | 6054 ns | 131 ns | 7172 ns | 3961 ns | 31.9 us | 38.3 us | 100.8 us |

Median over every draw case: 6689 ns.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 6.8 ns | 61 ns | 970 ns | 10.2 us |
| medium | 13 ns | 53 ns | 622 ns | 9989 ns |
| heavy | 21 ns | 842 ns | 10.3 us | 166.3 us |
| **median** | 13 ns | 61 ns | 970 ns | 10.2 us |

Median over every dispatch case: 732 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 205 ns (N=4096) | 205 ns..205 ns | -40 ns | 205 ns | 810 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 1438 ns (N=4096) | 1433 ns..1446 ns | 1120 ns | 1448 ns | 584 ns |
| pair clear+draw | pass(load) + draw | trivial | 1757 ns (N=4096) | 1684 ns..1840 ns | 2840 ns | 1798 ns | 480 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 631 ns (N=4096) | 553 ns..756 ns | 440 ns | 671 ns | 581 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 1126 ns (N=4096) | 1053 ns..1213 ns | 880 ns | 1161 ns | 602 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 21.0 us (N=4096) | 21.0 us..21.1 us | 17.5 us | 21.0 us | 883 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 1721 ns (N=4096) | 1719 ns..1723 ns | 1280 ns | 1801 ns | 1207 ns |
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 746 ns (N=4096) | 745 ns..746 ns | 680 ns | 745 ns | 150 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 5059 ns (N=4096) | 3998 ns..5062 ns | 3640 ns | 5531 ns | 1568 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 681 ns (N=4096) | 680 ns..681 ns | 560 ns | 680 ns | 774 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 185 ns (N=4096) | 132 ns..204 ns | -40 ns | 209 ns | 872 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 19.9 us (N=4096) | 19.9 us..19.9 us | 19.8 us | 19.9 us | 1110 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 1845 ns (N=4096) | 1640 ns..1849 ns | 1240 ns | 1863 ns | 1103 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 685 ns (N=4096) | 685 ns..686 ns | 560 ns | 686 ns | 875 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 463 ns (N=4096) | 454 ns..472 ns | 360 ns | 464 ns | 149 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 854 ns (N=4096) | 676 ns..860 ns | 440 ns | 860 ns | 660 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 860 ns (N=4096) | 860 ns..860 ns | 760 ns | 860 ns | 599 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 958 ns (N=4096) | 791 ns..959 ns | 400 ns | 1061 ns | 1103 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 18.8 us (N=4096) | 18.8 us..18.9 us | 19.5 us | 18.8 us | 1223 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 1169 ns (N=4096) | 1080 ns..1323 ns | 960 ns | 1213 ns | 667 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 2270 ns (N=4096) | 2226 ns..2311 ns | 3240 ns | 2296 ns | 473 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 868 ns (N=4096) | 868 ns..868 ns | 640 ns | 869 ns | 603 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 8073 ns (N=4096) | 6039 ns..8078 ns | 5080 ns | 9155 ns | 2157 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 960 ns (N=4096) | 958 ns..960 ns | 760 ns | 959 ns | 1083 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 10.9 us (N=4096) | 10.9 us..10.9 us | 8040 ns | 11.0 us | 3444 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 21.0 us (N=4096) | 21.0 us..21.1 us | 17.5 us | 21.0 us | 778 ns |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 794 ns (N=4096) | 782 ns..794 ns | 600 ns | 794 ns | 149 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 8073 ns (N=4096) | 7203 ns..8080 ns | 5480 ns | 8854 ns | 2141 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 9418 ns (N=4096) | 9399 ns..9429 ns | 12.8 us | 9385 ns | 671 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 205 ns (N=4096) | 201 ns..205 ns | -40 ns | 208 ns | 857 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 1467 ns (N=4096) | 1429 ns..1513 ns | 1280 ns | 1441 ns | 151 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 152 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 842 ns (N=4096) | 709 ns..843 ns | 480 ns | 844 ns | 580 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 2871 ns (N=4096) | 2558 ns..2889 ns | 1980 ns | 2875 ns | 1210 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 9463 ns (N=4096) | 9417 ns..9498 ns | 9600 ns | 9422 ns | 586 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 9419 ns (N=4096) | 9409 ns..9435 ns | 9760 ns | 9384 ns | 608 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 400 ns | 0.0 ns | 93 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 1689 ns (N=4096) | 1688 ns..1690 ns | 1760 ns | 1689 ns | 1211 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 868 ns (N=4096) | 868 ns..868 ns | 760 ns | 867 ns | 666 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 126 ns (N=4096) | 125 ns..126 ns | -20 ns | 126 ns | 772 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 10.3 us | 9694 ns..10.6 us |
| vkQueueSubmit | 2 command buffers empty | 2 | 10.6 us | 10.4 us..11.2 us |
| vkQueueSubmit | 4 command buffers empty | 4 | 11.7 us | 11.6 us..12.6 us |
| vkQueueSubmit | 8 command buffers empty | 8 | 15.4 us | 14.2 us..16.1 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 19.9 us | 19.6 us..21.3 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 31.1 us | 30.8 us..32.2 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 56.3 us | 55.9 us..56.8 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 10.4 us | 10.2 us..10.9 us |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 11.1 us | 10.9 us..11.7 us |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 12.3 us | 12.2 us..12.7 us |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 16.0 us | 14.7 us..16.1 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 20.2 us | 20.0 us..20.8 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 31.4 us | 31.2 us..32.2 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 57.0 us | 55.7 us..58.3 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 9653 ns | 9547 ns..10.1 us |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 10.5 us | 10.4 us..11.3 us |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 11.7 us | 11.5 us..12.1 us |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 14.3 us | 14.0 us..15.2 us |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 19.6 us | 19.2 us..20.5 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 32.0 us | 31.8 us..32.8 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 56.1 us | 55.8 us..57.2 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 10.9 us | 10.2 us..11.6 us |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 11.8 us | 10.9 us..12.3 us |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 12.2 us | 12.2 us..12.8 us |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 14.8 us | 14.7 us..15.6 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 20.4 us | 20.0 us..21.4 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 31.3 us | 31.0 us..32.0 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 55.9 us | 55.5 us..56.6 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 10.1 us | 9873 ns..10.4 us |
| vkWaitForFences | signaled fence | 1 | 1120 ns | 1111 ns..1142 ns |
| vkGetFenceStatus | signaled fence | 1 | 1077 ns | 1066 ns..1092 ns |
| vkResetFences | unsignaled fence | 1 | 899 ns | 887 ns..911 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 965 ns | 961 ns..979 ns |
| vkWaitSemaphores | value reached | 1 | 1170 ns | 1161 ns..1182 ns |
| vkSignalSemaphore | host signal | 1 | 1314 ns | 1293 ns..1368 ns |
| vkWaitForFences | submit+wait round trip | 1 | 41.6 us | 41.2 us..42.3 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 43.4 us | 43.2 us..44.5 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 42.3 us | 42.0 us..43.3 us |

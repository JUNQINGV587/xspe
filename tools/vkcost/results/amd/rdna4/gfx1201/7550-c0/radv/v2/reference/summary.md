
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 440 ns | 0.0 ns | 35 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 600 ns | 0.0 ns | 46 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 280 ns | 0.0 ns | 41 ns |
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 680 ns | 0.0 ns | 29 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 163 ns (N=4096) | 163 ns..163 ns | 120 ns | 163 ns | 11 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 981 ns (N=4096) | 977 ns..1010 ns | 640 ns | 978 ns | 70 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 600 ns | 0.0 ns | 96 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 45 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 27 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 280 ns | 0.0 ns | 42 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 200 ns | 0.0 ns | 41 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 163 ns (N=4096) | 163 ns..163 ns | 120 ns | 163 ns | 14 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 42 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 170 ns (N=4096) | 170 ns..171 ns | 160 ns | 170 ns | 12 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 480 ns | 0.0 ns | 39 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 320 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 53 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 400 ns | 0.0 ns | 38 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 560 ns | 0.0 ns | 88 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 1535 ns (N=4096) | 1469 ns..1539 ns | 2080 ns | 1534 ns | 88 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.2 ns (N=4096) | 0.1 ns..0.2 ns | 560 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 760 ns | 0.0 ns | 61 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 51 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 640 ns | 0.0 ns | 37 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 33 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 41 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 40 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 174 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 29 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 29 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 32 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 42 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 39 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 420 ns | 0.0 ns | 26 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 680 ns | 0.0 ns | 39 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 1213 ns (N=4096) | 1168 ns..1281 ns | 1720 ns | 1185 ns | 122 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 720 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 29 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 1113 ns (N=4096) | 1078 ns..1132 ns | 840 ns | 1107 ns | 112 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.2 ns (N=4096) | 0.1 ns..0.2 ns | 600 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 35 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 580 ns | 0.0 ns | 46 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 186 ns (N=4096) | 185 ns..186 ns | 160 ns | 186 ns | 13 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 380 ns | 0.0 ns | 46 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 35 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 3376 ns (N=4096) | 3138 ns..3677 ns | 88.2 us | 3477 ns | 950 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 92 ns (N=4096) | 83 ns..105 ns | 600 ns | 97 ns | 248 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 2692 ns (N=4096) | 2317 ns..2707 ns | 84.8 us | 2661 ns | 247 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 97 ns (N=4096) | 86 ns..108 ns | -40 ns | 102 ns | 248 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 61 ns (N=4096) | 56 ns..67 ns | 280 ns | 63 ns | 254 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 2176 ns (N=4096) | 2170 ns..2184 ns | 2120 ns | 2166 ns | 254 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 350 ns (N=4096) | 329 ns..352 ns | 6780 ns | 378 ns | 945 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 123 ns (N=4096) | 114 ns..131 ns | 5120 ns | 126 ns | 250 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 89 ns (N=4096) | 80 ns..99 ns | -40 ns | 93 ns | 249 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 91.9 us (N=1024) | 91.3 us..92.3 us | 111.4 us | 91.4 us | 958 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 219 ns (N=4096) | 217 ns..220 ns | 1360 ns | 229 ns | 944 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 218 ns (N=4096) | 166 ns..220 ns | 1460 ns | 241 ns | 955 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 108 ns (N=4096) | 100 ns..117 ns | 80 ns | 112 ns | 251 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 4454 ns (N=4096) | 4247 ns..4850 ns | 7800 ns | 4204 ns | 953 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 1.34 ms (N=64) | 1.32 ms..1.47 ms | 1.46 ms | 1.34 ms | 1320 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 228 ns (N=4096) | 227 ns..229 ns | 1960 ns | 232 ns | 945 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 1.34 ms (N=64) | 1.32 ms..1.46 ms | 1.37 ms | 1.34 ms | 248 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 66 ns (N=4096) | 61 ns..72 ns | 280 ns | 69 ns | 247 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 88 ns (N=4096) | 80 ns..99 ns | -40 ns | 92 ns | 246 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 216 ns (N=4096) | 203 ns..217 ns | 1600 ns | 228 ns | 946 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 224.8 us (N=1024) | 224.8 us..224.9 us | 220.1 us | 224.8 us | 272 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 342 ns (N=4096) | 240 ns..349 ns | 1240 ns | 363 ns | 954 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 228 ns (N=4096) | 210 ns..229 ns | 1880 ns | 234 ns | 949 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 214 ns (N=4096) | 207 ns..217 ns | 1200 ns | 227 ns | 951 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 3328 ns (N=4096) | 2902 ns..3708 ns | 3400 ns | 3551 ns | 1091 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 207 ns (N=4096) | 151 ns..208 ns | 720 ns | 234 ns | 1100 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 1385 ns (N=4096) | 1142 ns..1391 ns | 3320 ns | 1385 ns | 1032 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 6285 ns (N=4096) | 5530 ns..6333 ns | 11.0 us | 6273 ns | 1009 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 1388 ns (N=4096) | 1376 ns..1397 ns | 4240 ns | 1387 ns | 1015 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 20.4 us (N=4096) | 20.3 us..20.4 us | 32.6 us | 20.3 us | 1109 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 5245 ns (N=4096) | 5174 ns..5506 ns | 6960 ns | 5090 ns | 1021 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 2655 ns (N=4096) | 2650 ns..2659 ns | 3400 ns | 2649 ns | 1102 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 513 ns (N=4096) | 435 ns..613 ns | 1320 ns | 551 ns | 520 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 677 ns (N=4096) | 672 ns..679 ns | 2520 ns | 676 ns | 1086 ns |
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 1522 ns (N=4096) | 1410 ns..1617 ns | 2160 ns | 1583 ns | 581 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 10.1 us (N=4096) | 9952 ns..10.3 us | 22.4 us | 9415 ns | 1091 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 10.1 us (N=4096) | 10.1 us..10.1 us | 12.6 us | 10.0 us | 1031 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 6363 ns (N=4096) | 5678 ns..7494 ns | 11.6 us | 5243 ns | 1028 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 2665 ns (N=4096) | 2659 ns..2670 ns | 6480 ns | 2655 ns | 1016 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 137 ns (N=4096) | 111 ns..170 ns | 640 ns | 150 ns | 574 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 3902 ns (N=4096) | 3751 ns..4015 ns | 4880 ns | 4013 ns | 1018 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 16 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 8.7 ns (N=4096) | 8.7 ns..8.7 ns | -40 ns | 8.8 ns | 35 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 3.7 ns (N=4096) | 3.7 ns..3.8 ns | 520 ns | 3.7 ns | 32 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 6.6 ns (N=4096) | 6.5 ns..6.7 ns | 800 ns | 6.5 ns | 26 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.6 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 4.1 ns (N=4096) | 4.1 ns..4.2 ns | 440 ns | 4.1 ns | 25 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 3.6 ns (N=4096) | 3.6 ns..3.6 ns | 400 ns | 3.5 ns | 7.7 ns |
| vkCmdPushConstants | 16 B | trivial | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 5.3 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 79 ns (N=4096) | 78 ns..79 ns | 360 ns | 79 ns | 19 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 4.0 ns (N=4096) | 4.0 ns..4.0 ns | 400 ns | 3.9 ns | 31 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 3.6 ns (N=4096) | 3.6 ns..3.7 ns | 360 ns | 3.6 ns | 18 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 1.9 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 2.0 ns |
| vkCmdPushConstants | 4 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.5 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 4.7 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 2.9 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 9.3 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 20 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 117 ns (N=4096) | 111 ns..124 ns | 360 ns | 120 ns | 196 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 1.9 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 2.4 ns |
| vkCmdPushConstants | 64 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 6.3 ns |
| vkCmdPushConstants | 128 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 6.0 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 61 ns (N=4096) | 60 ns..62 ns | -40 ns | 62 ns | 35 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 156 ns (N=4096) | 154 ns..156 ns | 1040 ns | 156 ns | 24 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 56 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 9.9 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 55 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 4.6 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 4.0 ns (N=4096) | 3.9 ns..4.1 ns | 400 ns | 3.9 ns | 46 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 16 ns (N=4096) | 16 ns..16 ns | -40 ns | 16 ns | 25 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 3.8 ns (N=4096) | 3.8 ns..3.9 ns | 440 ns | 3.8 ns | 19 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 11 ns (N=4096) | 11 ns..11 ns | 440 ns | 11 ns | 36 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.2 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 25 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 1.9 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 5.8 ns (N=4096) | 5.7 ns..5.9 ns | -40 ns | 5.9 ns | 15 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.2 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 3.9 ns (N=4096) | 3.9 ns..3.9 ns | 400 ns | 3.8 ns | 10 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 5.8 ns (N=4096) | 5.8 ns..5.9 ns | 760 ns | 5.7 ns | 9.0 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 6.1 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 128 ns (N=4096) | 124 ns..131 ns | 680 ns | 129 ns | 88 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 104 ns (N=4096) | 100 ns..108 ns | 520 ns | 106 ns | 113 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 229 ns (N=4096) | 227 ns..230 ns | 1000 ns | 229 ns | 203 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 4.8 ns (N=4096) | 4.7 ns..4.9 ns | 560 ns | 4.7 ns | 25 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 4.8 ns (N=4096) | 4.8 ns..4.9 ns | 560 ns | 4.7 ns | 30 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 17 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.6 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.8 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 18 ns (N=4096) | 18 ns..18 ns | 920 ns | 18 ns | 31 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 3.5 ns (N=4096) | 3.5 ns..3.6 ns | 360 ns | 3.5 ns | 7.8 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 5.5 ns (N=4096) | 5.4 ns..5.6 ns | 680 ns | 5.4 ns | 19 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 90 ns (N=4096) | 90 ns..91 ns | 440 ns | 91 ns | 18 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 4.7 ns (N=4096) | 4.6 ns..4.8 ns | 520 ns | 4.6 ns | 19 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.8 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 17 ns (N=4096) | 17 ns..17 ns | 1040 ns | 17 ns | 24 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 2.1 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 11 ns (N=4096) | 11 ns..11 ns | 480 ns | 11 ns | 30 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 156 ns (N=4096) | 155 ns..157 ns | 1040 ns | 156 ns | 23 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.7 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 162 ns (N=4096) | 161 ns..162 ns | 1040 ns | 162 ns | 40 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.9 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 140 ns (N=4096) | 135 ns..145 ns | 440 ns | 142 ns | 149 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 55 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 9.5 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 94 ns (N=4096) | 93 ns..95 ns | 480 ns | 94 ns | 25 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 79 ns (N=4096) | 79 ns..80 ns | 360 ns | 80 ns | 25 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 13 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 91 ns (N=4096) | 81 ns..99 ns | -40 ns | 96 ns | 301 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 10.6 us (N=4096) | 10.5 us..10.6 us | 7960 ns | 11.2 us | 2979 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 7770 ns (N=4096) | 5746 ns..7971 ns | 4840 ns | 8555 ns | 2253 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 42 ns (N=4096) | 40 ns..44 ns | -40 ns | 43 ns | 86 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 10.6 us (N=4096) | 8982 ns..10.6 us | 6280 ns | 11.9 us | 3129 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 23 ns (N=4096) | 22 ns..24 ns | -40 ns | 24 ns | 139 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 42 ns (N=4096) | 41 ns..42 ns | -40 ns | 42 ns | 90 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 61 ns (N=4096) | 60 ns..61 ns | -40 ns | 61 ns | 106 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 2130 ns (N=4096) | 1919 ns..2304 ns | 2720 ns | 2243 ns | 736 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 23 ns (N=4096) | 22 ns..24 ns | -40 ns | 23 ns | 143 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 76 ns (N=4096) | 73 ns..80 ns | -40 ns | 78 ns | 163 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 10.6 us (N=4096) | 9880 ns..10.6 us | 6520 ns | 11.6 us | 3175 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 56 ns (N=4096) | 53 ns..59 ns | -40 ns | 57 ns | 165 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 23 ns (N=4096) | 23 ns..24 ns | -40 ns | 24 ns | 89 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 64 ns (N=4096) | 58 ns..72 ns | -40 ns | 68 ns | 320 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 50 ns (N=4096) | 49 ns..53 ns | -40 ns | 52 ns | 154 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 10.6 us (N=4096) | 9963 ns..10.6 us | 7280 ns | 11.4 us | 2950 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 56 ns (N=4096) | 51 ns..61 ns | -40 ns | 59 ns | 306 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 38 ns (N=4096) | 35 ns..41 ns | -40 ns | 40 ns | 138 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 89 ns (N=4096) | 78 ns..99 ns | -40 ns | 95 ns | 302 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 49 ns (N=4096) | 47 ns..51 ns | -40 ns | 51 ns | 151 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 40 ns (N=4096) | 39 ns..42 ns | -40 ns | 41 ns | 105 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 32 ns (N=4096) | 31 ns..33 ns | -40 ns | 32 ns | 111 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 42 ns (N=4096) | 41 ns..44 ns | -40 ns | 43 ns | 97 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 41 ns (N=4096) | 39 ns..42 ns | -40 ns | 42 ns | 86 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 7934 ns (N=4096) | 6711 ns..7968 ns | 5760 ns | 8197 ns | 2271 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 673 ns (N=4096) | 562 ns..679 ns | 1640 ns | 706 ns | 760 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 1785 ns (N=4096) | 1611 ns..1956 ns | 2280 ns | 1878 ns | 732 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 99 ns (N=4096) | 98 ns..99 ns | -40 ns | 99 ns | 166 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 52 ns (N=4096) | 50 ns..54 ns | -40 ns | 53 ns | 150 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 2655 ns (N=4096) | 2632 ns..2663 ns | 3760 ns | 2657 ns | 836 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 5300 ns (N=4096) | 4485 ns..5323 ns | 3720 ns | 5405 ns | 1616 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 5255 ns (N=4096) | 5246 ns..5262 ns | 7320 ns | 5267 ns | 2067 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 55 ns (N=4096) | 53 ns..57 ns | -40 ns | 56 ns | 163 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 39 ns (N=4096) | 38 ns..40 ns | -40 ns | 40 ns | 100 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 22 ns (N=4096) | 21 ns..24 ns | -40 ns | 23 ns | 145 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 80 ns (N=4096) | 79 ns..80 ns | -40 ns | 80 ns | 142 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 5275 ns (N=4096) | 4731 ns..5324 ns | 4680 ns | 5374 ns | 1624 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 26 ns (N=4096) | 25 ns..27 ns | -40 ns | 27 ns | 89 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 3624 ns (N=4096) | 3607 ns..3636 ns | 5340 ns | 3618 ns | 1576 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 1022 ns (N=4096) | 1005 ns..1038 ns | 1840 ns | 1033 ns | 292 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 2225 ns (N=4096) | 1961 ns..2503 ns | 2720 ns | 2367 ns | 832 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 974 ns (N=4096) | 955 ns..991 ns | 1880 ns | 985 ns | 301 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 284 ns (N=4096) | 280 ns..290 ns | 880 ns | 281 ns | 13 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 14.3 us (N=4096) | 14.3 us..14.6 us | 20.6 us | 14.3 us | 15 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 57.2 us (N=4096) | 57.1 us..57.4 us | 80.0 us | 57.2 us | 16 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 31 ns (N=4096) | 31 ns..31 ns | 400 ns | 31 ns | 7.6 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 491 ns (N=4096) | 491 ns..491 ns | 1400 ns | 491 ns | 13 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 123 ns (N=4096) | 123 ns..123 ns | 600 ns | 123 ns | 12 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 161 ns (N=4096) | 160 ns..163 ns | 1080 ns | 161 ns | 12 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 14.4 us (N=4096) | 14.3 us..14.7 us | 21.6 us | 14.2 us | 15 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 31 ns (N=4096) | 31 ns..31 ns | -40 ns | 31 ns | 14 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 35 ns (N=4096) | 34 ns..35 ns | 360 ns | 35 ns | 11 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 57.3 us (N=4096) | 57.1 us..57.4 us | 64.4 us | 57.2 us | 16 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 9168 ns (N=4096) | 9020 ns..9256 ns | 21.4 us | 8710 ns | 14 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 938 ns (N=4096) | 917 ns..944 ns | 1820 ns | 932 ns | 13 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 1451 ns (N=4096) | 1302 ns..1663 ns | 3480 ns | 1332 ns | 11 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 1860 ns (N=4096) | 1860 ns..1860 ns | 1760 ns | 1860 ns | 15 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 3741 ns (N=4096) | 3727 ns..3753 ns | 6180 ns | 3501 ns | 14 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 732 ns (N=4096) | 704 ns..767 ns | 1280 ns | 714 ns | 12 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 35 ns (N=4096) | 34 ns..35 ns | 360 ns | 35 ns | 11 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 3579 ns (N=4096) | 3574 ns..3589 ns | 4400 ns | 3576 ns | 13 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 4.0 ns | 1060 ns | 63 ns | 1735 ns | 1890 ns | 9050 ns | 20.0 us | 53.8 us |
| trivial, blend off, depth on | 3.7 ns | 1657 ns | 62 ns | 3174 ns | 1975 ns | 9373 ns | 20.1 us | 54.0 us |
| trivial, blend on, depth off | 4.9 ns | 2985 ns | 65 ns | 3165 ns | 1965 ns | 8867 ns | 20.1 us | 53.8 us |
| trivial, blend on, depth on | 3.6 ns | 2951 ns | 62 ns | 3241 ns | 2681 ns | 8912 ns | 20.1 us | 53.9 us |
| medium, blend off, depth off | 4.4 ns | 3553 ns | 65 ns | 3686 ns | 1974 ns | 15.6 us | 20.0 us | 54.7 us |
| medium, blend off, depth on | 3.6 ns | 3606 ns | 78 ns | 3856 ns | 1978 ns | 17.9 us | 20.1 us | 54.8 us |
| medium, blend on, depth off | 4.6 ns | 4174 ns | 59 ns | 3652 ns | 1974 ns | 7174 ns | 20.1 us | 54.7 us |
| medium, blend on, depth on | 7.1 ns | 3702 ns | 77 ns | 3863 ns | 1905 ns | 7592 ns | 20.2 us | 54.9 us |
| heavy, blend off, depth off | 5.6 ns | 53.8 us | 70 ns | 53.6 us | 3278 ns | 87.0 us | 20.1 us | 235.9 us |
| heavy, blend off, depth on | 6.3 ns | 53.9 us | 103 ns | 54.0 us | 1886 ns | 87.3 us | 20.1 us | 234.1 us |
| heavy, blend on, depth off | 3.6 ns | 53.8 us | 65 ns | 52.9 us | 2103 ns | 86.5 us | 20.1 us | 235.5 us |
| heavy, blend on, depth on | 6.0 ns | 53.9 us | 66 ns | 53.9 us | 3334 ns | 86.8 us | 20.0 us | 233.8 us |
| **median** | 4.5 ns | 3654 ns | 65 ns | 3771 ns | 1975 ns | 12.5 us | 20.1 us | 54.8 us |

Median over every draw case: 3694 ns.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 5.7 ns | 63 ns | 474 ns | 5166 ns |
| medium | 11 ns | 32 ns | 337 ns | 5121 ns |
| heavy | 13 ns | 332 ns | 5431 ns | 86.7 us |
| **median** | 11 ns | 63 ns | 474 ns | 5166 ns |

Median over every dispatch case: 335 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 217 ns (N=4096) | 215 ns..217 ns | 0.0 ns | 217 ns | 520 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 1207 ns (N=4096) | 1202 ns..1217 ns | 1200 ns | 1207 ns | 306 ns |
| pair clear+draw | pass(load) + draw | trivial | 993 ns (N=4096) | 983 ns..1003 ns | 2000 ns | 1000 ns | 303 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 551 ns (N=4096) | 532 ns..570 ns | 440 ns | 561 ns | 302 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 874 ns (N=4096) | 855 ns..888 ns | 720 ns | 882 ns | 304 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 10.5 us (N=4096) | 10.5 us..10.5 us | 6960 ns | 10.5 us | 530 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 1345 ns (N=4096) | 1215 ns..1484 ns | 1160 ns | 1414 ns | 641 ns |
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 787 ns (N=4096) | 783 ns..787 ns | 800 ns | 785 ns | 66 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 2039 ns (N=4096) | 1689 ns..2411 ns | 2200 ns | 2213 ns | 964 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 391 ns (N=4096) | 383 ns..393 ns | 360 ns | 391 ns | 487 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 139 ns (N=4096) | 119 ns..169 ns | -40 ns | 149 ns | 532 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 7675 ns (N=4096) | 7662 ns..7684 ns | 7740 ns | 7675 ns | 580 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 1049 ns (N=4096) | 986 ns..1129 ns | 840 ns | 1080 ns | 564 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 396 ns (N=4096) | 387 ns..398 ns | 360 ns | 395 ns | 539 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 468 ns (N=4096) | 463 ns..474 ns | 360 ns | 466 ns | 61 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 590 ns (N=4096) | 559 ns..626 ns | 440 ns | 605 ns | 308 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 822 ns (N=4096) | 785 ns..857 ns | 600 ns | 846 ns | 302 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 763 ns (N=4096) | 667 ns..893 ns | 440 ns | 811 ns | 578 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 8855 ns (N=4096) | 8832 ns..8903 ns | 9120 ns | 8841 ns | 647 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 1053 ns (N=4096) | 1031 ns..1082 ns | 880 ns | 1069 ns | 315 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 1136 ns (N=4096) | 1120 ns..1147 ns | 2080 ns | 1143 ns | 297 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 665 ns (N=4096) | 654 ns..748 ns | 520 ns | 677 ns | 312 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 3553 ns (N=4096) | 3488 ns..4037 ns | 3520 ns | 3683 ns | 1354 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 1009 ns (N=4096) | 1002 ns..1015 ns | 720 ns | 1007 ns | 598 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 6936 ns (N=4096) | 5908 ns..7678 ns | 4640 ns | 7731 ns | 2051 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 10.5 us (N=4096) | 10.5 us..10.5 us | 7280 ns | 10.5 us | 486 ns |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 640 ns (N=4096) | 623 ns..653 ns | 600 ns | 635 ns | 64 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 3722 ns (N=4096) | 3111 ns..4383 ns | 3280 ns | 4051 ns | 1373 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 4443 ns (N=4096) | 4436 ns..4446 ns | 4440 ns | 4423 ns | 307 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 181 ns (N=4096) | 151 ns..217 ns | -40 ns | 196 ns | 517 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 1177 ns (N=4096) | 1174 ns..1181 ns | 1280 ns | 1176 ns | 52 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 360 ns | 0.0 ns | 67 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 611 ns (N=4096) | 579 ns..646 ns | 440 ns | 625 ns | 303 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 1794 ns (N=4096) | 1705 ns..1879 ns | 1480 ns | 1839 ns | 633 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 4441 ns (N=4096) | 4437 ns..4472 ns | 4500 ns | 4434 ns | 311 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 4445 ns (N=4096) | 4442 ns..4550 ns | 4680 ns | 4337 ns | 310 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 440 ns | 0.0 ns | 39 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 1785 ns (N=4096) | 1780 ns..1791 ns | 1880 ns | 1783 ns | 632 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 910 ns (N=4096) | 904 ns..911 ns | 840 ns | 909 ns | 315 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 133 ns (N=4096) | 132 ns..133 ns | 0.0 ns | 133 ns | 490 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 5069 ns | 3543 ns..8086 ns |
| vkQueueSubmit | 2 command buffers empty | 2 | 4788 ns | 3781 ns..9125 ns |
| vkQueueSubmit | 4 command buffers empty | 4 | 5664 ns | 4566 ns..8665 ns |
| vkQueueSubmit | 8 command buffers empty | 8 | 6432 ns | 5226 ns..12.1 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 8520 ns | 6819 ns..12.7 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 12.7 us | 10.8 us..19.1 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 23.5 us | 19.1 us..31.9 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 5071 ns | 3742 ns..8283 ns |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 5268 ns | 3955 ns..10.1 us |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 5256 ns | 4435 ns..9009 ns |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 7376 ns | 5318 ns..11.2 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 9057 ns | 7099 ns..13.8 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 13.4 us | 10.7 us..21.6 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 23.2 us | 18.3 us..28.4 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 4646 ns | 3428 ns..7652 ns |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 4599 ns | 3963 ns..6590 ns |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 5656 ns | 4172 ns..7675 ns |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 6110 ns | 5109 ns..9400 ns |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 7755 ns | 6497 ns..12.1 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 12.7 us | 10.5 us..20.8 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 20.7 us | 18.3 us..32.2 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 4866 ns | 3664 ns..8592 ns |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 4758 ns | 3894 ns..7931 ns |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 5718 ns | 4461 ns..9089 ns |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 6991 ns | 5352 ns..10.2 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 9232 ns | 6783 ns..13.0 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 13.4 us | 10.9 us..17.5 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 21.8 us | 19.2 us..31.5 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 5440 ns | 3913 ns..8936 ns |
| vkWaitForFences | signaled fence | 1 | 503 ns | 448 ns..582 ns |
| vkGetFenceStatus | signaled fence | 1 | 478 ns | 438 ns..554 ns |
| vkResetFences | unsignaled fence | 1 | 426 ns | 384 ns..481 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 454 ns | 403 ns..498 ns |
| vkWaitSemaphores | value reached | 1 | 510 ns | 466 ns..558 ns |
| vkSignalSemaphore | host signal | 1 | 635 ns | 552 ns..727 ns |
| vkWaitForFences | submit+wait round trip | 1 | 55.2 us | 33.2 us..103.3 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 57.9 us | 40.9 us..122.6 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 57.8 us | 35.6 us..86.0 us |

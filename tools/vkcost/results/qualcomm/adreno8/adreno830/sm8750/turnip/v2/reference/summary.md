
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 113 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 212 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 178 ns |
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 218 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 140 ns (N=4096) | 136 ns..143 ns | 66 ns | 142 ns | 301 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 678 ns (N=4096) | 592 ns..860 ns | 563 ns | 714 ns | 616 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 479 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 282 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 237 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 273 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 228 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 137 ns (N=4096) | 136 ns..140 ns | 99 ns | 143 ns | 528 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 299 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 310 ns (N=4096) | 309 ns..388 ns | 298 ns | 309 ns | 391 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 259 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 235 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 178 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 280 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 322 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 4178 ns (N=4096) | 3990 ns..4308 ns | 3245 ns | 4154 ns | 1562 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 218 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 348 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 182 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 178 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 242 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 335 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 152 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 217 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 880 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 303 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 234 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 288 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 263 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 232 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 296 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 182 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 895 ns (N=4096) | 748 ns..1224 ns | 1755 ns | 944 ns | 1300 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 314 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 151 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 1196 ns (N=4096) | 992 ns..1598 ns | 331 ns | 1256 ns | 1321 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 350 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 232 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 334 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 1289 ns (N=4096) | 1289 ns..1289 ns | 1291 ns | 1289 ns | 768 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 241 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 179 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 73.8 us (N=1024) | 71.5 us..76.2 us | 74.2 us | 74.5 us | 1541 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 590 ns (N=4096) | 484 ns..967 ns | 1060 ns | 650 ns | 1067 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 98.4 us (N=1024) | 96.5 us..101.2 us | 227.6 us | 98.7 us | 4027 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 118 ns (N=4096) | 104 ns..131 ns | 265 ns | 125 ns | 656 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 118 ns (N=4096) | 104 ns..131 ns | 265 ns | 125 ns | 686 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 98.2 us (N=1024) | 93.7 us..104.0 us | 94.5 us | 97.9 us | 4022 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 1548 ns (N=4096) | 1133 ns..2137 ns | 4603 ns | 1686 ns | 1532 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 3866 ns (N=4096) | 3866 ns..4425 ns | 5613 ns | 3865 ns | 845 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 238 ns (N=4096) | 238 ns..239 ns | 563 ns | 238 ns | 669 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 1.30 ms (N=64) | 1.28 ms..1.33 ms | 2.07 ms | 1.31 ms | 1700 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 125 ns (N=4096) | 125 ns..135 ns | 331 ns | 125 ns | 945 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 186 ns (N=4096) | 153 ns..215 ns | 530 ns | 199 ns | 984 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 4182 ns (N=4096) | 4181 ns..4689 ns | 4752 ns | 4286 ns | 831 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 73.9 us (N=1024) | 68.2 us..78.7 us | 70.0 us | 76.4 us | 1511 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 986.6 us (N=64) | 964.2 us..1.03 ms | 1.47 ms | 985.3 us | 1703 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 310 ns (N=4096) | 269 ns..396 ns | 629 ns | 338 ns | 1362 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 1.61 ms (N=64) | 1.58 ms..1.63 ms | 2.10 ms | 1.62 ms | 55.5 us |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 145 ns (N=4096) | 127 ns..161 ns | 298 ns | 150 ns | 685 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 118 ns (N=4096) | 118 ns..118 ns | 298 ns | 118 ns | 550 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 90 ns (N=4096) | 89 ns..90 ns | 265 ns | 89 ns | 714 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 1.58 ms (N=64) | 1.50 ms..1.65 ms | 2.09 ms | 1.57 ms | 55.6 us |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 1538 ns (N=4096) | 1142 ns..2138 ns | 3493 ns | 1672 ns | 1530 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 848 ns (N=4096) | 848 ns..848 ns | 1324 ns | 848 ns | 1520 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 83 ns (N=4096) | 83 ns..83 ns | 265 ns | 83 ns | 792 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 26.4 us (N=4096) | 25.8 us..27.1 us | 26.9 us | 26.4 us | 1588 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 1650 ns (N=4096) | 1259 ns..2242 ns | 1358 ns | 1779 ns | 1684 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 8356 ns (N=4096) | 8131 ns..8437 ns | 8742 ns | 8190 ns | 2182 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 32.7 us (N=4096) | 32.7 us..32.9 us | 32.6 us | 32.8 us | 2152 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 8340 ns (N=4096) | 8109 ns..8426 ns | 14.0 us | 6977 ns | 2179 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 209.9 us (N=256) | 206.5 us..218.9 us | 210.3 us | 210.0 us | 1709 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 29.8 us (N=4096) | 29.3 us..30.2 us | 25.2 us | 29.9 us | 2208 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 13.4 us (N=4096) | 12.6 us..14.4 us | 13.9 us | 13.4 us | 1656 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 7102 ns (N=4096) | 6859 ns..7736 ns | 13.2 us | 7047 ns | 976 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 7256 ns (N=4096) | 6979 ns..7929 ns | 14.1 us | 7202 ns | 2094 ns |
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 13.3 us (N=4096) | 12.6 us..14.0 us | 13.2 us | 13.4 us | 699 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 51.5 us (N=1024) | 49.3 us..54.0 us | 144.1 us | 51.4 us | 1485 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 62.4 us (N=1024) | 61.4 us..63.5 us | 55.6 us | 62.6 us | 2218 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 36.4 us (N=4096) | 35.9 us..36.9 us | 106.5 us | 36.7 us | 2074 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 15.4 us (N=4096) | 15.3 us..15.5 us | 16.9 us | 15.4 us | 1934 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 1874 ns (N=4096) | 1755 ns..1921 ns | 1060 ns | 1860 ns | 705 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 15.9 us (N=4096) | 15.9 us..16.1 us | 37.3 us | 16.0 us | 2177 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 99 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 206 ns (N=4096) | 206 ns..206 ns | 695 ns | 206 ns | 721 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 156 ns (N=4096) | 156 ns..156 ns | 1689 ns | 155 ns | 694 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 213 ns (N=4096) | 190 ns..250 ns | 1672 ns | 227 ns | 1032 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 29 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 155 ns (N=4096) | 155 ns..167 ns | 1672 ns | 154 ns | 732 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 190 ns (N=4096) | 167 ns..190 ns | 1722 ns | 199 ns | 333 ns |
| vkCmdPushConstants | 16 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 52 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 155 ns (N=4096) | 149 ns..155 ns | 1722 ns | 154 ns | 577 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 230 ns (N=4096) | 202 ns..266 ns | 1887 ns | 242 ns | 826 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 155 ns (N=4096) | 155 ns..155 ns | 1689 ns | 154 ns | 618 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 13 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 30 ns |
| vkCmdPushConstants | 4 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 52 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 63 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 28 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 138 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 111 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 947 ns (N=4096) | 608 ns..1230 ns | 1689 ns | 1054 ns | 2479 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 29 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 31 ns |
| vkCmdPushConstants | 64 B | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 56 ns |
| vkCmdPushConstants | 128 B | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 61 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 276 ns (N=4096) | 275 ns..277 ns | 861 ns | 279 ns | 898 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 266 ns (N=4096) | 216 ns..315 ns | 1722 ns | 290 ns | 1144 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 616 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 79 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 622 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 34 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 377 ns (N=4096) | 329 ns..543 ns | 1722 ns | 392 ns | 1731 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 1040 ns (N=4096) | 1038 ns..1041 ns | 3195 ns | 1039 ns | 1148 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 155 ns (N=4096) | 155 ns..155 ns | 1689 ns | 154 ns | 623 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 176 ns (N=4096) | 176 ns..176 ns | 1689 ns | 175 ns | 675 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 66 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 618 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 31 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 279 ns (N=4096) | 250 ns..352 ns | 695 ns | 298 ns | 868 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 75 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 155 ns (N=4096) | 155 ns..155 ns | 1722 ns | 154 ns | 546 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 155 ns (N=4096) | 155 ns..167 ns | 1656 ns | 154 ns | 938 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | 102 ns (N=4096) | 102 ns..102 ns | 166 ns | 102 ns | 42 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 230 ns (N=4096) | 211 ns..269 ns | 1689 ns | 244 ns | 1010 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 167 ns (N=4096) | 155 ns..190 ns | 1656 ns | 170 ns | 970 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 1483 ns (N=4096) | 1135 ns..2155 ns | 1755 ns | 1653 ns | 3288 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 155 ns (N=4096) | 155 ns..155 ns | 1689 ns | 154 ns | 654 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 155 ns (N=4096) | 155 ns..155 ns | 1772 ns | 154 ns | 814 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 140 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 43 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 34 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 695 ns (N=4096) | 694 ns..713 ns | 5828 ns | 691 ns | 1116 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 190 ns (N=4096) | 167 ns..208 ns | 1854 ns | 196 ns | 331 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 155 ns (N=4096) | 155 ns..168 ns | 1838 ns | 154 ns | 673 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 230 ns (N=4096) | 190 ns..266 ns | 1904 ns | 242 ns | 852 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 604 ns (N=4096) | 393 ns..628 ns | 2815 ns | 601 ns | 1016 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 47 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 155 ns (N=4096) | 155 ns..155 ns | 1623 ns | 154 ns | 572 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 25 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 430 ns (N=4096) | 352 ns..695 ns | 2748 ns | 471 ns | 739 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 604 ns (N=4096) | 399 ns..627 ns | 4205 ns | 594 ns | 1108 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 86 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 604 ns (N=4096) | 604 ns..627 ns | 4404 ns | 601 ns | 1748 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | 102 ns (N=4096) | 102 ns..111 ns | 166 ns | 102 ns | 43 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 1106 ns (N=4096) | 689 ns..1371 ns | 1887 ns | 1266 ns | 2842 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 614 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 96 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 212 ns (N=4096) | 190 ns..266 ns | 1689 ns | 218 ns | 908 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 155 ns (N=4096) | 155 ns..167 ns | 1672 ns | 154 ns | 731 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 88 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 2577 ns (N=4096) | 2476 ns..2666 ns | 2185 ns | 2558 ns | 3566 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 52.9 us (N=1024) | 51.5 us..56.2 us | 53.6 us | 53.4 us | 11.1 us |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 40.5 us (N=4096) | 39.8 us..41.3 us | 40.1 us | 40.7 us | 5547 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 3848 ns (N=4096) | 3758 ns..3912 ns | 3328 ns | 3816 ns | 5303 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 56.7 us (N=1024) | 55.5 us..60.4 us | 52.6 us | 57.0 us | 6660 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 1612 ns (N=4096) | 1144 ns..2642 ns | 762 ns | 1841 ns | 3809 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 1479 ns (N=4096) | 1162 ns..2324 ns | 1126 ns | 1649 ns | 5642 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 1434 ns (N=4096) | 1040 ns..2129 ns | 1076 ns | 1621 ns | 5160 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 13.5 us (N=4096) | 12.7 us..14.5 us | 16.1 us | 12.8 us | 4602 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 1393 ns (N=4096) | 1071 ns..2036 ns | 894 ns | 1592 ns | 3902 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 1808 ns (N=4096) | 1316 ns..2743 ns | 1126 ns | 2069 ns | 9438 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 57.2 us (N=1024) | 55.3 us..60.7 us | 54.9 us | 57.5 us | 6796 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 3938 ns (N=4096) | 3842 ns..4020 ns | 2185 ns | 3953 ns | 10.4 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 3413 ns (N=4096) | 3330 ns..3482 ns | 2119 ns | 3416 ns | 5024 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 1589 ns (N=4096) | 1125 ns..2665 ns | 993 ns | 1843 ns | 6522 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 1827 ns (N=4096) | 1315 ns..2854 ns | 1242 ns | 2107 ns | 7337 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 53.0 us (N=1024) | 51.5 us..55.9 us | 51.8 us | 52.9 us | 9353 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 1187 ns (N=4096) | 875 ns..1733 ns | 927 ns | 1321 ns | 6078 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 1729 ns (N=4096) | 1283 ns..3055 ns | 927 ns | 1955 ns | 4042 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 975 ns (N=4096) | 684 ns..1393 ns | 762 ns | 1079 ns | 3143 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 3417 ns (N=4096) | 2355 ns..3523 ns | 1010 ns | 3409 ns | 6080 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 2633 ns (N=4096) | 1984 ns..3912 ns | 1159 ns | 3049 ns | 6663 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 1627 ns (N=4096) | 1177 ns..2394 ns | 1159 ns | 1843 ns | 5787 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 2637 ns (N=4096) | 1716 ns..3944 ns | 1126 ns | 3104 ns | 5747 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 3815 ns (N=4096) | 3707 ns..3828 ns | 1192 ns | 3840 ns | 5411 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 39.8 us (N=1024) | 38.5 us..42.6 us | 41.0 us | 39.1 us | 8485 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 5529 ns (N=4096) | 5475 ns..5667 ns | 3228 ns | 5527 ns | 5023 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 13.7 us (N=4096) | 12.7 us..14.3 us | 14.4 us | 11.4 us | 5355 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 2041 ns (N=4096) | 1341 ns..3504 ns | 960 ns | 2373 ns | 6671 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 3903 ns (N=4096) | 3839 ns..3995 ns | 1192 ns | 3953 ns | 8012 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 12.1 us (N=4096) | 11.7 us..13.3 us | 14.9 us | 11.6 us | 3655 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 26.9 us (N=4096) | 26.6 us..27.5 us | 28.2 us | 26.9 us | 5701 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 24.7 us (N=1024) | 23.6 us..27.4 us | 26.0 us | 20.5 us | 8907 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 1543 ns (N=4096) | 1079 ns..2299 ns | 960 ns | 1765 ns | 6262 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 2333 ns (N=4096) | 1813 ns..3491 ns | 960 ns | 2691 ns | 5445 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 967 ns (N=4096) | 657 ns..1296 ns | 745 ns | 1069 ns | 2787 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 3436 ns (N=4096) | 3336 ns..3539 ns | 2368 ns | 3429 ns | 6401 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 27.0 us (N=4096) | 26.3 us..27.6 us | 27.4 us | 26.9 us | 5109 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 3397 ns (N=4096) | 1923 ns..3527 ns | 1126 ns | 3473 ns | 5643 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 15.3 us (N=4096) | 14.3 us..15.8 us | 24.2 us | 14.3 us | 5508 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 11.5 us (N=4096) | 11.2 us..12.1 us | 12.6 us | 8883 ns | 6161 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 12.1 us (N=4096) | 11.6 us..13.1 us | 13.4 us | 11.7 us | 3692 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 11.3 us (N=4096) | 11.2 us..11.9 us | 12.5 us | 8660 ns | 5939 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 2371 ns (N=4096) | 2371 ns..2371 ns | 3974 ns | 2370 ns | 363 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 130.3 us (N=1024) | 130.3 us..130.3 us | 132.2 us | 130.2 us | 353 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 521.1 us (N=256) | 521.1 us..521.1 us | 526.8 us | 521.0 us | 401 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 605 ns (N=4096) | 603 ns..627 ns | 3659 ns | 600 ns | 513 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 2565 ns (N=4096) | 2371 ns..3876 ns | 9040 ns | 2370 ns | 461 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 594 ns (N=4096) | 594 ns..642 ns | 2235 ns | 592 ns | 436 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 1563 ns (N=4096) | 1562 ns..1563 ns | 5166 ns | 1623 ns | 492 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 130.3 us (N=1024) | 130.3 us..130.3 us | 227.0 us | 130.2 us | 428 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 2473 ns (N=4096) | 1707 ns..2668 ns | 2020 ns | 2729 ns | 969 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 150 ns (N=4096) | 149 ns..152 ns | 1970 ns | 148 ns | 340 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 521.0 us (N=256) | 521.0 us..521.1 us | 523.0 us | 521.0 us | 506 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 19.5 us (N=4096) | 19.5 us..19.5 us | 111.5 us | 19.5 us | 407 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 8145 ns (N=4096) | 8145 ns..8146 ns | 10.1 us | 8140 ns | 342 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 8144 ns (N=4096) | 8144 ns..8145 ns | 39.7 us | 7524 ns | 416 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 9480 ns (N=4096) | 9480 ns..9480 ns | 11.2 us | 9479 ns | 462 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 32.6 us (N=4096) | 32.6 us..32.6 us | 34.5 us | 32.6 us | 418 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 9480 ns (N=4096) | 9480 ns..9480 ns | 11.2 us | 9479 ns | 366 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 149 ns (N=4096) | 149 ns..150 ns | 1788 ns | 148 ns | 451 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 32.6 us (N=4096) | 32.6 us..32.6 us | 34.5 us | 32.6 us | 352 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 155 ns | 8143 ns | 400 ns | 12.3 us | 11.8 us | 19.5 us | 125.4 us | 125.4 us |
| trivial, blend off, depth on | 155 ns | 8144 ns | 400 ns | 12.3 us | 11.8 us | 19.5 us | 125.4 us | 125.4 us |
| trivial, blend on, depth off | 167 ns | 8143 ns | 546 ns | 12.3 us | 11.8 us | 19.5 us | 125.4 us | 125.4 us |
| trivial, blend on, depth on | 155 ns | 8144 ns | 400 ns | 12.3 us | 11.8 us | 19.6 us | 125.4 us | 125.4 us |
| medium, blend off, depth off | 277 ns | 20.1 us | 546 ns | 39.1 us | 11.8 us | 44.4 us | 125.4 us | 186.8 us |
| medium, blend off, depth on | 171 ns | 20.4 us | 400 ns | 39.8 us | 11.8 us | 44.4 us | 125.4 us | 188.3 us |
| medium, blend on, depth off | 158 ns | 20.4 us | 400 ns | 39.3 us | 11.8 us | 44.5 us | 125.4 us | 188.1 us |
| medium, blend on, depth on | 231 ns | 20.2 us | 1621 ns | 39.0 us | 11.8 us | 44.4 us | 125.4 us | 186.9 us |
| heavy, blend off, depth off | 210 ns | 917.2 us | 1687 ns | 1.36 ms | 11.8 us | 1.76 ms | 125.4 us | 8.00 ms |
| heavy, blend off, depth on | 508 ns | 917.2 us | 1686 ns | 1.36 ms | 11.8 us | 1.75 ms | 125.4 us | 8.06 ms |
| heavy, blend on, depth off | 209 ns | 917.4 us | 1686 ns | 1.36 ms | 11.8 us | 1.76 ms | 125.4 us | 8.03 ms |
| heavy, blend on, depth on | 360 ns | 917.3 us | 1913 ns | 1.36 ms | 11.8 us | 1.76 ms | 125.4 us | 8.06 ms |
| **median** | 190 ns | 20.3 us | 546 ns | 39.2 us | 11.8 us | 44.4 us | 125.4 us | 187.5 us |

Median over every draw case: 19.8 us.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 280 ns | 1214 ns | 7655 ns | 121.6 us |
| medium | 250 ns | 1350 ns | 7672 ns | 121.6 us |
| heavy | 1854 ns | 8457 ns | 125.3 us | 1.96 ms |
| **median** | 280 ns | 1350 ns | 7672 ns | 121.6 us |

Median over every dispatch case: 7664 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 262 ns (N=4096) | 220 ns..285 ns | 497 ns | 285 ns | 1212 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 5616 ns (N=4096) | 5191 ns..6129 ns | 7715 ns | 4008 ns | 964 ns |
| pair clear+draw | pass(load) + draw | trivial | 11.4 us (N=4096) | 11.2 us..12.2 us | 12.7 us | 8752 ns | 5584 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 802 ns (N=4096) | 801 ns..1166 ns | 364 ns | 802 ns | 965 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 5624 ns (N=4096) | 5241 ns..6284 ns | 4702 ns | 5465 ns | 1119 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 198.9 us (N=256) | 175.5 us..213.1 us | 250.1 us | 197.0 us | 7950 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 2502 ns (N=4096) | 1821 ns..3708 ns | 1159 ns | 2803 ns | 2244 ns |
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 2621 ns (N=4096) | 2514 ns..2723 ns | 1871 ns | 2652 ns | 1210 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 13.6 us (N=4096) | 12.7 us..14.3 us | 14.4 us | 11.8 us | 5055 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 7883 ns (N=4096) | 7731 ns..8757 ns | 18.8 us | 5158 ns | 1643 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 295 ns (N=4096) | 295 ns..343 ns | 629 ns | 295 ns | 1362 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 196.5 us (N=256) | 175.1 us..206.5 us | 252.5 us | 196.6 us | 8231 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 9349 ns (N=4096) | 8857 ns..9970 ns | 9222 ns | 9163 ns | 1821 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 7731 ns (N=4096) | 7731 ns..8275 ns | 11.2 us | 6794 ns | 1659 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 1289 ns (N=4096) | 1078 ns..1694 ns | 695 ns | 1360 ns | 910 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 1270 ns (N=4096) | 1071 ns..1517 ns | 497 ns | 1335 ns | 1279 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 2234 ns (N=4096) | 2186 ns..2308 ns | 1159 ns | 2209 ns | 1220 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 2450 ns (N=4096) | 2445 ns..2805 ns | 927 ns | 2565 ns | 2059 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 188.6 us (N=256) | 174.0 us..209.4 us | 250.6 us | 185.0 us | 8347 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 5667 ns (N=4096) | 5371 ns..6287 ns | 5513 ns | 5476 ns | 1238 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 11.2 us (N=4096) | 11.2 us..11.7 us | 12.5 us | 9389 ns | 5470 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 1144 ns (N=4096) | 795 ns..1540 ns | 364 ns | 1259 ns | 1170 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 22.8 us (N=4096) | 22.3 us..23.6 us | 23.4 us | 22.8 us | 6223 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 1101 ns (N=4096) | 778 ns..1528 ns | 397 ns | 1209 ns | 1975 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 25.3 us (N=4096) | 24.3 us..26.1 us | 25.2 us | 25.3 us | 7100 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 200.3 us (N=256) | 180.0 us..212.6 us | 253.4 us | 201.0 us | 8131 ns |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 3885 ns (N=4096) | 3650 ns..4010 ns | 2053 ns | 3993 ns | 1292 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 23.2 us (N=4096) | 22.7 us..23.9 us | 23.9 us | 23.3 us | 5784 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 99.0 us (N=1024) | 92.1 us..102.0 us | 227.2 us | 99.2 us | 4468 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 262 ns (N=4096) | 236 ns..330 ns | 497 ns | 262 ns | 1422 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 11.2 us (N=4096) | 10.9 us..11.9 us | 32.0 us | 10.6 us | 869 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 330 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 1230 ns (N=4096) | 962 ns..1637 ns | 265 ns | 1392 ns | 1175 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 11.3 us (N=4096) | 10.3 us..12.0 us | 11.8 us | 10.9 us | 1630 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 98.5 us (N=1024) | 91.1 us..103.5 us | 124.3 us | 98.0 us | 4189 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 99.5 us (N=1024) | 96.1 us..101.2 us | 130.9 us | 99.9 us | 4337 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 257 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 4514 ns (N=4096) | 4415 ns..4594 ns | 3344 ns | 4535 ns | 2338 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 1539 ns (N=4096) | 1150 ns..2097 ns | 364 ns | 1749 ns | 1272 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 438 ns (N=4096) | 362 ns..600 ns | 695 ns | 477 ns | 1390 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 21.3 us | 10.8 us..23.5 us |
| vkQueueSubmit | 2 command buffers empty | 2 | 15.1 us | 6134 ns..24.5 us |
| vkQueueSubmit | 4 command buffers empty | 4 | 25.5 us | 18.3 us..31.0 us |
| vkQueueSubmit | 8 command buffers empty | 8 | 25.9 us | 11.1 us..35.3 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 32.9 us | 16.3 us..51.3 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 43.9 us | 23.1 us..68.2 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 68.8 us | 36.4 us..96.3 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 20.8 us | 6454 ns..31.2 us |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 26.0 us | 8549 ns..37.5 us |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 30.4 us | 13.8 us..39.2 us |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 31.9 us | 7666 ns..41.7 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 39.4 us | 14.9 us..54.7 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 51.5 us | 24.4 us..65.3 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 72.5 us | 39.3 us..98.2 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 16.6 us | 4992 ns..34.5 us |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 21.8 us | 7101 ns..33.5 us |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 15.6 us | 6890 ns..37.9 us |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 32.8 us | 9010 ns..43.1 us |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 39.3 us | 16.1 us..58.4 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 46.8 us | 20.8 us..69.0 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 70.7 us | 40.5 us..87.5 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 26.7 us | 16.4 us..38.6 us |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 15.3 us | 6428 ns..35.1 us |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 27.4 us | 10.5 us..37.7 us |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 28.3 us | 8921 ns..41.0 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 38.9 us | 16.9 us..49.0 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 50.1 us | 21.0 us..66.7 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 71.8 us | 37.5 us..102.4 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 11.3 us | 6096 ns..31.9 us |
| vkWaitForFences | signaled fence | 1 | 1007 ns | 544 ns..1396 ns |
| vkGetFenceStatus | signaled fence | 1 | 17 ns | 17 ns..17 ns |
| vkResetFences | unsignaled fence | 1 | 8.8 ns | 8.8 ns..8.9 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 51 ns | 51 ns..51 ns |
| vkWaitSemaphores | value reached | 1 | 522 ns | 520 ns..607 ns |
| vkSignalSemaphore | host signal | 1 | 84 ns | 84 ns..84 ns |
| vkWaitForFences | submit+wait round trip | 1 | 295.2 us | 220.0 us..386.2 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 278.1 us | 188.2 us..357.4 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 287.6 us | 202.8 us..407.7 us |

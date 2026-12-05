
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 237 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 286 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 283 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 290 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 2695 ns (N=4096) | 2104 ns..3507 ns | 861 ns | 3024 ns | 2467 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 260 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 309 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 689 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 294 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 233 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 217 ns (N=4096) | 175 ns..217 ns | 397 ns | 217 ns | 241 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 733 ns (N=4096) | 577 ns..1133 ns | 762 ns | 794 ns | 1364 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 259 ns (N=4096) | 245 ns..284 ns | 331 ns | 263 ns | 649 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 271 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 235 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 332 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 882 ns (N=4096) | 586 ns..1526 ns | 430 ns | 996 ns | 2282 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1278 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 279 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 230 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 1383 ns (N=4096) | 1338 ns..1437 ns | 1589 ns | 1378 ns | 1209 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 292 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 279 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 290 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 291 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 231 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 239 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | -0.0 ns | 283 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 285 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 558 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 231 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 229 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 295 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 315 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 259 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 261 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 70 ns (N=4096) | 70 ns..71 ns | 166 ns | 70 ns | 180 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 290 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 300 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 70 ns (N=4096) | 70 ns..71 ns | 166 ns | 70 ns | 529 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 288 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 227 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 283 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 424 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 275 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 285 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 8.25 ms (N=16) | 8.06 ms..8.41 ms | 9.33 ms | 8.29 ms | 6231 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 624 ns (N=4096) | 624 ns..624 ns | 530 ns | 624 ns | 2704 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 20.3 us (N=4096) | 19.9 us..21.3 us | 24.5 us | 20.3 us | 4251 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 205 ns (N=4096) | 124 ns..205 ns | 464 ns | 205 ns | 1480 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 32.8 us (N=4096) | 32.3 us..33.4 us | 64.2 us | 32.9 us | 1988 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 96 ns (N=4096) | 96 ns..101 ns | 331 ns | 96 ns | 912 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 2049 ns (N=4096) | 2049 ns..2049 ns | 2881 ns | 2048 ns | 3619 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 538.7 us (N=256) | 521.6 us..549.8 us | 540.8 us | 543.1 us | 4350 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 512.8 us (N=256) | 496.9 us..528.9 us | 552.9 us | 517.4 us | 4293 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 624 ns (N=4096) | 624 ns..624 ns | 464 ns | 624 ns | 2813 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 8.47 ms (N=4) | 8.40 ms..8.89 ms | 11.47 ms | 7.53 ms | 159.4 us |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 8.52 ms (N=16) | 8.36 ms..8.60 ms | 8.55 ms | 8.57 ms | 156.8 us |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 8.86 ms (N=4) | 8.60 ms..9.60 ms | 8.84 ms | 8.63 ms | 12.0 us |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 284 ns (N=4096) | 284 ns..284 ns | 911 ns | 284 ns | 1075 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 2803 ns (N=4096) | 1897 ns..2824 ns | 2053 ns | 3254 ns | 1999 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 20.2 us (N=4096) | 19.9 us..21.2 us | 33.1 us | 20.3 us | 4256 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 1410 ns (N=4096) | 880 ns..2049 ns | 1308 ns | 1637 ns | 3091 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 205 ns (N=4096) | 204 ns..205 ns | 762 ns | 205 ns | 1898 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 526.6 us (N=256) | 516.4 us..532.4 us | 576.2 us | 529.1 us | 11.2 us |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 65 ns (N=4096) | 64 ns..65 ns | 265 ns | 65 ns | 932 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 524.0 us (N=256) | 514.4 us..529.6 us | 1.12 ms | 526.9 us | 11.2 us |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 32.6 us (N=4096) | 31.8 us..33.0 us | 95.4 us | 32.8 us | 1976 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 2803 ns (N=4096) | 1750 ns..2816 ns | 1970 ns | 3255 ns | 1984 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 64 ns (N=4096) | 63 ns..65 ns | 265 ns | 64 ns | 744 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 175.6 us (N=1024) | 175.6 us..175.6 us | 178.3 us | 175.6 us | 9469 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 11.0 us (N=4096) | 11.0 us..11.0 us | 33.1 us | 10.4 us | 4392 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 182.9 us (N=256) | 182.6 us..183.2 us | 183.9 us | 180.0 us | 6252 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 92.2 us (N=1024) | 92.1 us..92.4 us | 116.7 us | 92.2 us | 6135 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 175.8 us (N=256) | 175.8 us..175.8 us | 381.9 us | 172.5 us | 9001 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 2.81 ms (N=64) | 2.81 ms..2.81 ms | 2.81 ms | 2.81 ms | 4870 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 701.7 us (N=256) | 701.7 us..701.8 us | 702.1 us | 701.7 us | 6132 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 701.7 us (N=256) | 701.7 us..701.7 us | 2.08 ms | 701.7 us | 4350 ns |
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 350.9 us (N=256) | 350.9 us..350.9 us | 351.1 us | 350.9 us | 4733 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 175.4 us (N=1024) | 175.4 us..175.4 us | 175.7 us | 175.4 us | 4448 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 701.7 us (N=256) | 701.7 us..701.7 us | 895.3 us | 701.7 us | 6119 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 351.0 us (N=256) | 351.0 us..351.0 us | 353.1 us | 351.0 us | 6181 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 176.2 us (N=1024) | 176.2 us..176.3 us | 176.7 us | 176.2 us | 6150 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 91.6 us (N=1024) | 91.6 us..91.7 us | 92.2 us | 91.6 us | 6160 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 701.7 us (N=256) | 701.7 us..701.7 us | 2.08 ms | 701.7 us | 3852 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 2374 ns (N=4096) | 1265 ns..2374 ns | 3444 ns | 2855 ns | 8392 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 350.9 us (N=256) | 350.9 us..350.9 us | 351.3 us | 350.9 us | 6184 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 93 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 901 ns (N=4096) | 888 ns..967 ns | 12.0 us | 879 ns | 1725 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1227 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 617 ns (N=4096) | 445 ns..965 ns | 877 ns | 679 ns | 1584 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 869 ns (N=4096) | 868 ns..869 ns | 10.8 us | 866 ns | 753 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 869 ns (N=4096) | 868 ns..869 ns | 10.7 us | 866 ns | 625 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 189 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1198 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | 70 ns (N=4096) | 70 ns..70 ns | 166 ns | 70 ns | 128 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 435 ns (N=4096) | 371 ns..698 ns | 4338 ns | 463 ns | 1396 ns |
| vkCmdPushConstants | 128 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 81 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 52 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 36 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 3039 ns (N=4096) | 2208 ns..3042 ns | 4338 ns | 3510 ns | 8832 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 86 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 236 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 487 ns (N=4096) | 375 ns..849 ns | 4338 ns | 533 ns | 1996 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 967 ns (N=4096) | 885 ns..969 ns | 9901 ns | 966 ns | 1903 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 1020 ns (N=4096) | 602 ns..1047 ns | 4404 ns | 1044 ns | 3136 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 3558 ns (N=4096) | 3535 ns..3572 ns | 10.7 us | 3556 ns | 9068 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 40 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 536 ns (N=4096) | 385 ns..1002 ns | 4305 ns | 596 ns | 1922 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 157 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 82 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 164 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 26 ns |
| vkCmdPushConstants | 4 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 45 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 3518 ns (N=4096) | 3518 ns..3564 ns | 4421 ns | 3597 ns | 9117 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 569 ns (N=4096) | 377 ns..985 ns | 4305 ns | 640 ns | 1929 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1212 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 50 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 29 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 1408 ns (N=4096) | 1330 ns..1430 ns | 7517 ns | 1407 ns | 2466 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 361 ns (N=4096) | 327 ns..623 ns | 927 ns | 377 ns | 1718 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 80 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 1045 ns (N=4096) | 745 ns..1049 ns | 5017 ns | 1208 ns | 3488 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 869 ns (N=4096) | 868 ns..869 ns | 9967 ns | 866 ns | 623 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 1410 ns (N=4096) | 1331 ns..1434 ns | 10.0 us | 1409 ns | 2489 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 572 ns (N=4096) | 405 ns..982 ns | 4321 ns | 646 ns | 2605 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 1022 ns (N=4096) | 967 ns..1029 ns | 10.6 us | 1020 ns | 2410 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 274 ns (N=4096) | 262 ns..302 ns | 894 ns | 279 ns | 1099 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 41 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 35 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 116 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 640 ns (N=4096) | 411 ns..1007 ns | 4354 ns | 729 ns | 2039 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 442 ns (N=4096) | 387 ns..711 ns | 4305 ns | 468 ns | 1442 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 495 ns (N=4096) | 375 ns..703 ns | 4305 ns | 541 ns | 1695 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 888 ns (N=4096) | 877 ns..968 ns | 9089 ns | 886 ns | 1483 ns |
| vkCmdPushConstants | 16 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 47 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 57 ns |
| vkCmdPushConstants | 64 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 71 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 962 ns (N=4096) | 570 ns..992 ns | 4404 ns | 990 ns | 2194 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 359 ns (N=4096) | 317 ns..506 ns | 927 ns | 376 ns | 1315 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 3651 ns (N=4096) | 3650 ns..3700 ns | 4685 ns | 3676 ns | 9174 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 510 ns (N=4096) | 391 ns..966 ns | 4305 ns | 558 ns | 1987 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 1406 ns (N=4096) | 1330 ns..1437 ns | 7417 ns | 1403 ns | 2445 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 33 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 570 ns (N=4096) | 404 ns..978 ns | 4305 ns | 639 ns | 1525 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 30 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 984 ns (N=4096) | 913 ns..986 ns | 12.1 us | 982 ns | 1724 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 57 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 625 ns (N=4096) | 404 ns..979 ns | 4338 ns | 712 ns | 1440 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 47 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | 219 ns (N=4096) | 219 ns..220 ns | 364 ns | 219 ns | 140 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 122 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 617 ns (N=4096) | 421 ns..969 ns | 4371 ns | 699 ns | 2319 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 1022 ns (N=4096) | 965 ns..1028 ns | 5281 ns | 1019 ns | 2109 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1207 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 352.5 us (N=256) | 352.4 us..352.5 us | 352.9 us | 352.5 us | 36.1 us |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 2806 ns (N=4096) | 2606 ns..2938 ns | 1093 ns | 3114 ns | 10.7 us |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 528.6 us (N=256) | 528.5 us..528.6 us | 1.57 ms | 528.6 us | 42.5 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 2809 ns (N=4096) | 2546 ns..3006 ns | 1093 ns | 2949 ns | 12.2 us |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 2698 ns (N=4096) | 2244 ns..2705 ns | 1026 ns | 2948 ns | 8522 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 91.7 us (N=1024) | 91.7 us..91.7 us | 277.4 us | 82.9 us | 26.0 us |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 2717 ns (N=4096) | 2569 ns..2859 ns | 1093 ns | 3156 ns | 9838 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 704.5 us (N=256) | 704.5 us..704.5 us | 705.0 us | 704.5 us | 48.6 us |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 982.5 us (N=64) | 982.4 us..982.5 us | 2.92 ms | 982.4 us | 48.7 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 2859 ns (N=4096) | 2596 ns..3083 ns | 1192 ns | 2959 ns | 12.0 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 2889 ns (N=4096) | 2463 ns..3096 ns | 1192 ns | 3150 ns | 13.4 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 2514 ns (N=4096) | 1690 ns..2679 ns | 877 ns | 2914 ns | 7821 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 2748 ns (N=4096) | 2557 ns..2866 ns | 1093 ns | 3065 ns | 9629 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 528.5 us (N=256) | 528.4 us..528.5 us | 1.57 ms | 528.5 us | 42.6 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 2587 ns (N=4096) | 2398 ns..2928 ns | 1026 ns | 2937 ns | 8478 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 2785 ns (N=4096) | 2566 ns..3026 ns | 1093 ns | 3133 ns | 10.1 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 352.5 us (N=256) | 352.4 us..352.5 us | 451.0 us | 352.5 us | 36.5 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 2722 ns (N=4096) | 2561 ns..3025 ns | 1821 ns | 2626 ns | 12.4 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 2676 ns (N=4096) | 2555 ns..2888 ns | 1093 ns | 2938 ns | 10.3 us |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 715.1 us (N=256) | 715.1 us..715.1 us | 714.4 us | 715.1 us | 30.0 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 2580 ns (N=4096) | 2385 ns..2936 ns | 960 ns | 2648 ns | 8432 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 176.1 us (N=256) | 176.1 us..176.2 us | 176.6 us | 166.8 us | 17.9 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 2706 ns (N=4096) | 2627 ns..3098 ns | 1093 ns | 3017 ns | 8853 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 176.7 us (N=256) | 176.7 us..176.7 us | 226.1 us | 160.3 us | 29.6 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 704.2 us (N=256) | 704.2 us..704.2 us | 704.7 us | 704.2 us | 31.5 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 704.2 us (N=256) | 704.2 us..704.2 us | 704.8 us | 704.2 us | 30.7 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 2856 ns (N=4096) | 2444 ns..3075 ns | 2881 ns | 2751 ns | 13.2 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 2757 ns (N=4096) | 2633 ns..3071 ns | 1722 ns | 2644 ns | 8962 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 2828 ns (N=4096) | 2545 ns..3000 ns | 1126 ns | 3260 ns | 12.0 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 2859 ns (N=4096) | 2604 ns..3077 ns | 1258 ns | 2920 ns | 12.7 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 704.5 us (N=256) | 704.4 us..704.5 us | 705.0 us | 704.5 us | 49.3 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 2653 ns (N=4096) | 2173 ns..2667 ns | 2036 ns | 2677 ns | 7892 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 2614 ns (N=4096) | 2170 ns..2645 ns | 1026 ns | 2612 ns | 7464 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 176.7 us (N=256) | 176.7 us..176.7 us | 226.1 us | 167.3 us | 29.4 us |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 2806 ns (N=4096) | 2411 ns..2953 ns | 1126 ns | 2761 ns | 10.6 us |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 891.1 us (N=64) | 891.0 us..891.1 us | 890.6 us | 891.0 us | 40.1 us |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 91.4 us (N=1024) | 91.4 us..91.4 us | 94.6 us | 82.6 us | 26.1 us |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 2633 ns (N=4096) | 2175 ns..2656 ns | 993 ns | 2749 ns | 7561 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 176.1 us (N=256) | 176.1 us..176.2 us | 523.8 us | 172.8 us | 18.1 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 2731 ns (N=4096) | 2466 ns..2899 ns | 1109 ns | 2981 ns | 10.4 us |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 2743 ns (N=4096) | 2638 ns..3098 ns | 1093 ns | 2984 ns | 8794 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 2686 ns (N=4096) | 2229 ns..2707 ns | 894 ns | 3027 ns | 8082 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 2958 ns (N=4096) | 2606 ns..3079 ns | 1093 ns | 3343 ns | 12.2 us |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 6031 ns (N=256) | 6031 ns..6032 ns | 359.4 us | 6012 ns | 663 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 96.5 us (N=16) | 96.5 us..96.5 us | 5.65 ms | -1.75 ms | 3249 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 3468 ns (N=4096) | 3468 ns..3469 ns | 17.3 us | 3465 ns | 535 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 18.7 us (N=4096) | 18.7 us..18.7 us | 24.8 us | 18.7 us | 516 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 1936 ns (N=4096) | 1685 ns..1939 ns | 7219 ns | 2083 ns | 509 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 19.1 us (N=4096) | 19.0 us..19.1 us | 24.8 us | 19.1 us | 506 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 344 ns (N=4096) | 322 ns..382 ns | 6440 ns | 351 ns | 505 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 1508 ns (N=1024) | 1508 ns..1508 ns | 120.4 us | 1503 ns | 536 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 4992 ns (N=4096) | 4683 ns..5410 ns | 10.7 us | 4419 ns | 508 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 24.1 us (N=64) | 24.1 us..24.1 us | 1.42 ms | 24.0 us | 1179 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 4813 ns (N=4096) | 4792 ns..6209 ns | 13.3 us | 4159 ns | 507 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 324 ns (N=4096) | 293 ns..373 ns | 4570 ns | 334 ns | 484 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 1508 ns (N=1024) | 1508 ns..1508 ns | 94.8 us | 1503 ns | 538 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 4199 ns (N=4096) | 4199 ns..4199 ns | 4669 ns | 4327 ns | 1465 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 24.1 us (N=64) | 24.1 us..24.1 us | 1.64 ms | 24.1 us | 1170 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 6031 ns (N=256) | 6031 ns..6032 ns | 359.5 us | 6012 ns | 667 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 3692 ns (N=256) | 3685 ns..3694 ns | 661.9 us | 3682 ns | 645 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 360 ns (N=4096) | 313 ns..388 ns | 6440 ns | 366 ns | 507 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 96.5 us (N=16) | 96.5 us..96.5 us | 5.96 ms | -1.75 ms | 3210 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 339 ns | 1506 ns | 6459 ns | 1628 ns | 197.7 us | 3685 ns | 2.11 ms | 33.7 us |
| trivial, blend off, depth on | 356 ns | 1516 ns | 6459 ns | 1687 ns | 197.7 us | 3780 ns | 2.11 ms | 33.7 us |
| trivial, blend on, depth off | 339 ns | 1513 ns | 6459 ns | 1679 ns | 197.7 us | 3685 ns | 2.11 ms | 33.7 us |
| trivial, blend on, depth on | 309 ns | 1516 ns | 6459 ns | 1679 ns | 197.7 us | 3741 ns | 2.11 ms | 33.7 us |
| medium, blend off, depth off | 356 ns | 11.1 us | 6459 ns | 11.9 us | 197.7 us | 19.2 us | 2.11 ms | 73.3 us |
| medium, blend off, depth on | 339 ns | 11.1 us | 6459 ns | 11.9 us | 197.7 us | 19.2 us | 2.11 ms | 73.3 us |
| medium, blend on, depth off | 373 ns | 11.1 us | 6459 ns | 11.9 us | 197.7 us | 19.1 us | 2.11 ms | 73.3 us |
| medium, blend on, depth on | 464 ns | 11.2 us | 6459 ns | 11.9 us | 197.7 us | 19.1 us | 2.11 ms | 73.3 us |
| heavy, blend off, depth off | 309 ns | 17.18 ms | 8349 ns | 18.22 ms | 197.7 us | 29.84 ms | 2.11 ms | 93.96 ms |
| heavy, blend off, depth on | 339 ns | 17.18 ms | 8361 ns | 18.22 ms | 197.7 us | 29.85 ms | 2.11 ms | 93.95 ms |
| heavy, blend on, depth off | 309 ns | 17.18 ms | 8354 ns | 18.22 ms | 197.7 us | 29.84 ms | 2.11 ms | 93.96 ms |
| heavy, blend on, depth on | 869 ns | 17.18 ms | 8365 ns | 18.22 ms | 197.7 us | 29.84 ms | 2.11 ms | 93.94 ms |
| **median** | 339 ns | 11.1 us | 6459 ns | 11.9 us | 197.7 us | 19.1 us | 2.11 ms | 73.3 us |

Median over every draw case: 26.4 us.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 286 ns | 4202 ns | 49.6 us | 789.7 us |
| medium | 403 ns | 4317 ns | 49.6 us | 789.8 us |
| heavy | 6261 ns | 95.7 us | 1.50 ms | 24.02 ms |
| **median** | 403 ns | 4317 ns | 49.6 us | 789.8 us |

Median over every dispatch case: 49.6 us.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 1.06 ms (N=64) | 1.05 ms..1.10 ms | 1.07 ms | 1.06 ms | 22.0 us |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 32.6 us (N=4096) | 32.0 us..33.2 us | 68.3 us | 32.8 us | 3935 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 424 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 1031 ns (N=4096) | 601 ns..1441 ns | 265 ns | 1205 ns | 2779 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 2585 ns (N=4096) | 2426 ns..2609 ns | 1722 ns | 2594 ns | 3200 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 1848 ns (N=4096) | 1065 ns..2601 ns | 629 ns | 2163 ns | 3601 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 176.7 us (N=256) | 176.7 us..176.7 us | 176.9 us | 160.5 us | 34.6 us |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 525.9 us (N=256) | 517.0 us..533.6 us | 526.6 us | 527.9 us | 12.4 us |
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 133 ns (N=4096) | 126 ns..146 ns | 298 ns | 134 ns | 1150 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 1.06 ms (N=64) | 1.04 ms..1.10 ms | 1.09 ms | 1.05 ms | 23.7 us |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 32.6 us (N=4096) | 32.0 us..33.1 us | 90.1 us | 32.7 us | 3612 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 1025 ns (N=4096) | 597 ns..1440 ns | 265 ns | 1199 ns | 3530 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 65.0 us (N=1024) | 64.1 us..67.5 us | 145.8 us | 65.1 us | 3709 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 268.9 us (N=256) | 268.8 us..269.0 us | 285.6 us | 254.7 us | 49.3 us |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 32.7 us (N=4096) | 32.1 us..33.8 us | 34.6 us | 32.9 us | 3177 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 523.8 us (N=256) | 513.5 us..530.9 us | 525.2 us | 525.9 us | 13.2 us |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 5222 ns (N=4096) | 4871 ns..5276 ns | 1490 ns | 6092 ns | 6182 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 348 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 1.05 ms (N=64) | 1.04 ms..1.09 ms | 1.08 ms | 1.06 ms | 24.7 us |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 3472 ns (N=4096) | 1816 ns..3613 ns | 960 ns | 4199 ns | 4641 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 1.06 ms (N=64) | 1.05 ms..1.10 ms | 1.10 ms | 1.06 ms | 21.8 us |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 265.6 us (N=256) | 265.6 us..265.6 us | 268.9 us | 241.0 us | 54.9 us |
| pair clear+draw | pass(load op clear) + draw | trivial | 267.9 us (N=256) | 267.9 us..268.0 us | 271.2 us | 242.8 us | 42.9 us |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 313 ns (N=4096) | 270 ns..370 ns | 497 ns | 328 ns | 1819 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 1384 ns (N=4096) | 813 ns..1520 ns | 364 ns | 1512 ns | 3695 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 1406 ns (N=4096) | 797 ns..2044 ns | 960 ns | 1632 ns | 2818 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 91.7 us (N=1024) | 91.7 us..91.7 us | 95.0 us | 82.8 us | 21.9 us |
| pair clear+draw | pass(load) + draw | trivial | 91.7 us (N=256) | 91.6 us..106.2 us | 280.2 us | 31.7 us | 34.8 us |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 941 ns (N=4096) | 586 ns..1439 ns | 265 ns | 1080 ns | 2426 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 64.5 us (N=1024) | 63.7 us..68.2 us | 68.6 us | 65.1 us | 6424 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 64.0 us (N=1024) | 63.5 us..66.8 us | 128.3 us | 64.0 us | 5273 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 523.9 us (N=256) | 515.2 us..530.5 us | 522.5 us | 526.3 us | 12.8 us |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 2664 ns (N=4096) | 1640 ns..2882 ns | 762 ns | 3144 ns | 5491 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 1872 ns (N=4096) | 1130 ns..2620 ns | 613 ns | 2166 ns | 3917 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 64.5 us (N=1024) | 63.6 us..67.1 us | 189.0 us | 64.5 us | 3850 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 1406 ns (N=4096) | 797 ns..2044 ns | 960 ns | 1645 ns | 3655 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 41.4 us | 25.7 us..69.0 us |
| vkQueueSubmit | 2 command buffers empty | 2 | 76.4 us | 54.6 us..96.7 us |
| vkQueueSubmit | 4 command buffers empty | 4 | 81.9 us | 50.1 us..131.4 us |
| vkQueueSubmit | 8 command buffers empty | 8 | 68.7 us | 46.9 us..103.1 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 110.8 us | 76.7 us..186.4 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 278.2 us | 204.6 us..366.9 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 523.5 us | 442.6 us..731.6 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 93.1 us | 53.5 us..165.4 us |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 90.1 us | 59.0 us..136.4 us |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 113.2 us | 78.4 us..153.0 us |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 165.6 us | 127.9 us..304.6 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 301.6 us | 254.0 us..400.7 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 378.4 us | 308.1 us..551.2 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 529.3 us | 460.0 us..826.8 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 97.2 us | 67.0 us..171.9 us |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 87.3 us | 60.1 us..133.2 us |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 99.0 us | 71.5 us..153.5 us |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 124.7 us | 85.3 us..268.0 us |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 259.0 us | 208.1 us..358.6 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 357.7 us | 289.4 us..513.2 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 531.4 us | 460.9 us..734.4 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 84.9 us | 52.2 us..136.9 us |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 91.2 us | 66.8 us..125.8 us |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 110.3 us | 76.8 us..204.2 us |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 152.2 us | 121.1 us..257.7 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 302.9 us | 232.6 us..376.0 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 366.3 us | 315.8 us..529.3 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 522.4 us | 433.9 us..792.5 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 79.7 us | 51.1 us..157.9 us |
| vkWaitForFences | signaled fence | 1 | 1942 ns | 1384 ns..3279 ns |
| vkGetFenceStatus | signaled fence | 1 | 31 ns | 31 ns..31 ns |
| vkResetFences | unsignaled fence | 1 | 16 ns | 16 ns..16 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 76 ns | 76 ns..77 ns |
| vkWaitSemaphores | value reached | 1 | 1258 ns | 1008 ns..1455 ns |
| vkSignalSemaphore | host signal | 1 | 109 ns | 108 ns..110 ns |
| vkWaitForFences | submit+wait round trip | 1 | 178.6 us | 127.8 us..348.4 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 216.0 us | 141.2 us..390.7 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 215.6 us | 102.7 us..349.3 us |

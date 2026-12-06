
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 4040 ns (N=4096) | 3698 ns..4139 ns | 9750 ns | 3964 ns | 1686 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 1.0 ns (N=4096) | 0.6 ns..1.0 ns | 1167 ns | 0.8 ns | 231 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 5081 ns (N=4096) | 4832 ns..5302 ns | 23.7 us | 4956 ns | 2586 ns |
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 2333 ns | 0.0 ns | 48 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 1350 ns (N=4096) | 1341 ns..1362 ns | 2375 ns | 1346 ns | 105 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 3045 ns (N=4096) | 2932 ns..3897 ns | 6167 ns | 2779 ns | 227 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 3833 ns | 0.0 ns | 105 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 1.0 ns (N=4096) | 0.9 ns..1.0 ns | 3667 ns | 0.0 ns | 235 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.9 ns (N=4096) | 0.5 ns..1.0 ns | 1417 ns | 0.1 ns | 61 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.5 ns (N=4096) | 0.5 ns..0.6 ns | 1250 ns | 0.1 ns | 142 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 5041 ns (N=4096) | 4787 ns..5310 ns | 8750 ns | 4899 ns | 2437 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 1350 ns (N=4096) | 1339 ns..1363 ns | 917 ns | 1514 ns | 125 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 4047 ns (N=4096) | 3696 ns..4156 ns | 7667 ns | 3974 ns | 1655 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 1351 ns (N=4096) | 1299 ns..1361 ns | 2417 ns | 1347 ns | 104 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.6 ns | 750 ns | 0.0 ns | 85 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 1.0 ns (N=4096) | 0.9 ns..1.0 ns | 2167 ns | 0.0 ns | 211 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 5576 ns (N=4096) | 4885 ns..6248 ns | 28.2 us | 5133 ns | 3111 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 1250 ns | 0.1 ns | 86 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 6014 ns (N=4096) | 4987 ns..6473 ns | 12.8 us | 3963 ns | 5084 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 3363 ns (N=4096) | 3136 ns..4666 ns | 2583 ns | 2223 ns | 422 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.9 ns (N=4096) | 0.6 ns..1.0 ns | 1167 ns | 0.4 ns | 93 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 3833 ns | 0.0 ns | 94 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.4 ns (N=4096) | 0.3 ns..1.0 ns | 1333 ns | 0.0 ns | 67 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.5 ns (N=4096) | 0.4 ns..0.6 ns | 1833 ns | 0.1 ns | 116 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 1.0 ns (N=4096) | 0.9 ns..1.0 ns | 1167 ns | 0.6 ns | 208 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 2083 ns | 0.0 ns | 71 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | 0.5 ns (N=4096) | 0.4 ns..0.5 ns | 1833 ns | 0.1 ns | 72 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | 0.9 ns (N=4096) | 0.9 ns..0.9 ns | 1750 ns | 0.1 ns | 87 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.9 ns (N=4096) | 0.4 ns..1.0 ns | 1167 ns | 0.4 ns | 141 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | 0.4 ns (N=4096) | 0.2 ns..0.5 ns | 833 ns | 0.0 ns | 44 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | 1.0 ns (N=4096) | 1.0 ns..1.0 ns | 1333 ns | 0.1 ns | 61 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.6 ns (N=4096) | 0.2 ns..0.6 ns | 750 ns | 0.0 ns | 67 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.6 ns (N=4096) | 0.4 ns..1.0 ns | 1250 ns | 0.0 ns | 70 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.6 ns (N=4096) | 0.3 ns..1.0 ns | 1167 ns | 0.1 ns | 106 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 2417 ns | 0.0 ns | 74 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 1542 ns | 0.0 ns | 81 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 3597 ns (N=4096) | 3104 ns..4888 ns | 3250 ns | 2467 ns | 523 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 2417 ns | 0.0 ns | 75 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | 0.9 ns (N=4096) | 0.9 ns..0.9 ns | 3500 ns | 0.0 ns | 61 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 1739 ns (N=4096) | 1688 ns..1754 ns | 6333 ns | 1726 ns | 320 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 3333 ns | 0.0 ns | 92 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 2750 ns | 0.0 ns | 58 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 4043 ns (N=4096) | 3696 ns..4160 ns | 23.2 us | 3966 ns | 1677 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 2399 ns (N=4096) | 2310 ns..3204 ns | 3250 ns | 1913 ns | 147 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 1.0 ns (N=4096) | 1.0 ns..1.0 ns | 1833 ns | 0.0 ns | 70 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | 1.0 ns (N=4096) | 1.0 ns..1.0 ns | 1250 ns | 0.1 ns | 78 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 584.2 us (N=256) | 581.0 us..633.1 us | 779.7 us | 583.7 us | 6881 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 5401 ns (N=4096) | 4821 ns..6063 ns | 33.6 us | 2472 ns | 2390 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 869.9 us (N=256) | 868.8 us..969.2 us | 1.81 ms | 869.7 us | 5493 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 4385 ns (N=4096) | 4107 ns..4587 ns | 8083 ns | 4341 ns | 2354 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 4446 ns (N=4096) | 4134 ns..4605 ns | 12.9 us | 4421 ns | 2386 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 863.5 us (N=256) | 862.4 us..900.8 us | 965.6 us | 863.7 us | 5343 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 14.9 us (N=4096) | 14.5 us..15.0 us | 40.5 us | 14.2 us | 2764 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 49.1 us (N=4096) | 48.9 us..49.4 us | 112.8 us | 49.2 us | 2247 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 5522 ns (N=4096) | 4822 ns..6059 ns | 18.9 us | 2740 ns | 2402 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 9.06 ms (N=16) | 9.04 ms..9.73 ms | 9.10 ms | 9.06 ms | 16.8 us |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 5397 ns (N=4096) | 4596 ns..5812 ns | 23.8 us | 5176 ns | 2953 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 5387 ns (N=4096) | 4728 ns..5848 ns | 27.2 us | 5155 ns | 2814 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 49.0 us (N=4096) | 48.8 us..49.3 us | 55.3 us | 49.0 us | 2254 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 489.4 us (N=256) | 488.5 us..523.9 us | 766.3 us | 488.5 us | 6785 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 9.41 ms (N=16) | 9.38 ms..10.07 ms | 9.44 ms | 9.41 ms | 16.9 us |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 6126 ns (N=4096) | 5162 ns..6694 ns | 9500 ns | 5057 ns | 2860 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 13.98 ms (N=16) | 13.96 ms..14.63 ms | 13.94 ms | 13.98 ms | 18.2 us |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 4871 ns (N=4096) | 4078 ns..5095 ns | 25.0 us | 4797 ns | 2392 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 4859 ns (N=4096) | 4072 ns..5092 ns | 7917 ns | 4781 ns | 2387 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 5603 ns (N=4096) | 4798 ns..5991 ns | 26.5 us | 5381 ns | 2901 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 13.85 ms (N=16) | 13.83 ms..14.44 ms | 13.86 ms | 13.86 ms | 19.8 us |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 14.9 us (N=4096) | 14.5 us..15.0 us | 40.6 us | 14.5 us | 2848 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 6129 ns (N=4096) | 4672 ns..6440 ns | 29.1 us | 5025 ns | 3053 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 5561 ns (N=4096) | 4637 ns..5993 ns | 8333 ns | 5326 ns | 2884 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 4675 ns (N=4096) | 4213 ns..4786 ns | 7583 ns | 4636 ns | 2599 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 2745 ns (N=4096) | 2701 ns..2839 ns | 6583 ns | 2744 ns | 1736 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 320.1 us (N=256) | 318.6 us..343.9 us | 333.2 us | 318.9 us | 6453 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 1.31 ms (N=64) | 1.31 ms..1.40 ms | 1.57 ms | 1.31 ms | 8381 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 320.5 us (N=256) | 318.5 us..341.9 us | 332.8 us | 313.7 us | 6046 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 6480 ns (N=4096) | 6067 ns..6545 ns | 11.3 us | 3714 ns | 2412 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 665.5 us (N=256) | 664.3 us..717.6 us | 662.9 us | 665.3 us | 5805 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 3460 ns (N=4096) | 3318 ns..3603 ns | 13.5 us | 3450 ns | 2262 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 21.7 us (N=4096) | 21.6 us..22.1 us | 34.2 us | 21.7 us | 887 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 21.7 us (N=4096) | 21.6 us..22.1 us | 29.4 us | 21.6 us | 1017 ns |
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 5667 ns (N=4096) | 4878 ns..6621 ns | 17.8 us | 4970 ns | 2660 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 5333 ns (N=4096) | 4240 ns..6350 ns | 7417 ns | 4807 ns | 2493 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 1.89 ms (N=64) | 1.88 ms..2.03 ms | 2.10 ms | 1.89 ms | 8400 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 947.6 us (N=256) | 945.6 us..1.04 ms | 1.13 ms | 946.9 us | 6534 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 651.3 us (N=256) | 649.0 us..697.5 us | 715.0 us | 651.2 us | 6354 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 4228 ns (N=4096) | 3933 ns..5223 ns | 21.5 us | 3384 ns | 1271 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 475.7 us (N=256) | 474.2 us..511.8 us | 540.4 us | 475.4 us | 6531 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 95 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 1168 ns (N=4096) | 1151 ns..1262 ns | 10.0 us | 1176 ns | 458 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 490 ns (N=4096) | 481 ns..498 ns | 7833 ns | 479 ns | 513 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 248 ns (N=4096) | 248 ns..257 ns | 9333 ns | 236 ns | 272 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 60 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 490 ns (N=4096) | 481 ns..498 ns | 7750 ns | 479 ns | 397 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 248 ns (N=4096) | 247 ns..256 ns | 7750 ns | 267 ns | 104 ns |
| vkCmdPushConstants | 16 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 33 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 376 ns (N=4096) | 372 ns..380 ns | 8667 ns | 368 ns | 261 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 490 ns (N=4096) | 481 ns..497 ns | 17.0 us | 479 ns | 363 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 248 ns (N=4096) | 247 ns..256 ns | 9000 ns | 286 ns | 151 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 10 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 10 ns |
| vkCmdPushConstants | 4 B | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 33 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 31 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 13 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 67 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 100 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 406 ns (N=4096) | 401 ns..412 ns | 7833 ns | 394 ns | 508 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 9.4 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 10 ns |
| vkCmdPushConstants | 64 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 35 ns |
| vkCmdPushConstants | 128 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 29 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 4143 ns (N=4096) | 4128 ns..4225 ns | 7792 ns | 4143 ns | 527 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 406 ns (N=4096) | 399 ns..410 ns | 13.3 us | 395 ns | 241 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 237 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 52 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 237 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 21 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 248 ns (N=4096) | 248 ns..256 ns | 10.2 us | 235 ns | 391 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 1115 ns (N=4096) | 1104 ns..1172 ns | 23.8 us | 1108 ns | 273 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 490 ns (N=4096) | 481 ns..497 ns | 24.1 us | 479 ns | 491 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 461 ns (N=4096) | 452 ns..466 ns | 7750 ns | 458 ns | 261 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 31 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 235 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 12 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 1108 ns (N=4096) | 1099 ns..1172 ns | 7792 ns | 1101 ns | 221 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 27 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 289 ns (N=4096) | 284 ns..297 ns | 8167 ns | 286 ns | 267 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 376 ns (N=4096) | 371 ns..380 ns | 7750 ns | 368 ns | 317 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 45 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 385 ns (N=4096) | 382 ns..393 ns | 24.8 us | 372 ns | 454 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 358 ns (N=4096) | 358 ns..366 ns | 24.1 us | 345 ns | 337 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 389 ns (N=4096) | 382 ns..393 ns | 24.9 us | 376 ns | 629 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 460 ns (N=4096) | 452 ns..468 ns | 7792 ns | 448 ns | 402 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 248 ns (N=4096) | 245 ns..257 ns | 7750 ns | 267 ns | 257 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 84 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 19 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 34 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 459 ns (N=4096) | 452 ns..464 ns | 24.1 us | 447 ns | 254 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 248 ns (N=4096) | 247 ns..256 ns | 7750 ns | 236 ns | 136 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 490 ns (N=4096) | 481 ns..498 ns | 39.2 us | 479 ns | 459 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 358 ns (N=4096) | 356 ns..366 ns | 24.5 us | 350 ns | 208 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 490 ns (N=4096) | 481 ns..497 ns | 18.4 us | 479 ns | 495 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 20 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 490 ns (N=4096) | 481 ns..498 ns | 17.7 us | 479 ns | 457 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 14 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 461 ns (N=4096) | 452 ns..469 ns | 9417 ns | 449 ns | 314 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 714 ns (N=4096) | 704 ns..749 ns | 24.8 us | 703 ns | 375 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 50 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 773 ns (N=4096) | 764 ns..837 ns | 24.0 us | 764 ns | 470 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 32 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 620 ns (N=4096) | 611 ns..625 ns | 7792 ns | 609 ns | 1384 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 447 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 45 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 372 ns (N=4096) | 372 ns..381 ns | 7833 ns | 358 ns | 290 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 376 ns (N=4096) | 371 ns..380 ns | 7792 ns | 377 ns | 215 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 60 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 1209 ns (N=4096) | 1198 ns..1214 ns | 3500 ns | 1211 ns | 1840 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 5640 ns (N=4096) | 5223 ns..6156 ns | 10.1 us | 2702 ns | 7024 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 5746 ns (N=4096) | 4894 ns..6457 ns | 9000 ns | 4071 ns | 5321 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 171 ns (N=4096) | 171 ns..180 ns | 1833 ns | 161 ns | 301 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 5718 ns (N=4096) | 5245 ns..6505 ns | 10.1 us | 2789 ns | 7721 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 304 ns (N=4096) | 299 ns..327 ns | 4333 ns | 302 ns | 623 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 2910 ns (N=4096) | 2807 ns..2959 ns | 3417 ns | 2902 ns | 1107 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 607 ns (N=4096) | 600 ns..614 ns | 1333 ns | 609 ns | 783 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 3546 ns (N=4096) | 3433 ns..3669 ns | 11.8 us | 3541 ns | 2412 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 2912 ns (N=4096) | 2849 ns..2958 ns | 5750 ns | 2902 ns | 1339 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 5784 ns (N=4096) | 5019 ns..6351 ns | 5750 ns | 4161 ns | 3605 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 6112 ns (N=4096) | 5479 ns..6604 ns | 32.0 us | 3298 ns | 7750 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 5439 ns (N=4096) | 4962 ns..6749 ns | 5917 ns | 3701 ns | 3643 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 304 ns (N=4096) | 297 ns..322 ns | 1333 ns | 302 ns | 447 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 5764 ns (N=4096) | 5179 ns..6451 ns | 11.8 us | 4132 ns | 4268 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 5530 ns (N=4096) | 4991 ns..6519 ns | 4917 ns | 4730 ns | 2792 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 5786 ns (N=4096) | 5218 ns..6520 ns | 10.1 us | 2945 ns | 7029 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 5542 ns (N=4096) | 5054 ns..6589 ns | 5833 ns | 3845 ns | 4253 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 2903 ns (N=4096) | 2842 ns..2958 ns | 8750 ns | 2890 ns | 1412 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 1209 ns (N=4096) | 1195 ns..1215 ns | 1333 ns | 1211 ns | 1842 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 909 ns (N=4096) | 903 ns..915 ns | 1833 ns | 911 ns | 1041 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 4350 ns (N=4096) | 4137 ns..5054 ns | 9833 ns | 4028 ns | 1898 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 4700 ns (N=4096) | 4265 ns..5144 ns | 3917 ns | 4486 ns | 2005 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 2922 ns (N=4096) | 2850 ns..2964 ns | 3417 ns | 2918 ns | 1229 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 2921 ns (N=4096) | 2849 ns..2949 ns | 3333 ns | 2918 ns | 1118 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 5969 ns (N=4096) | 5201 ns..7170 ns | 28.0 us | 4342 ns | 5649 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 21.6 us (N=4096) | 21.6 us..21.9 us | 85.8 us | 21.6 us | 977 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 3534 ns (N=4096) | 3421 ns..3673 ns | 12.9 us | 3528 ns | 2463 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 1209 ns (N=4096) | 1199 ns..1214 ns | 1750 ns | 1211 ns | 1315 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 5583 ns (N=4096) | 4989 ns..6652 ns | 5208 ns | 4789 ns | 2881 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 3565 ns (N=4096) | 3430 ns..3682 ns | 13.4 us | 3564 ns | 2461 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 5703 ns (N=4096) | 4938 ns..6678 ns | 24.2 us | 5195 ns | 5100 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 95.3 us (N=1024) | 95.2 us..97.1 us | 112.2 us | 95.2 us | 6617 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 1208 ns (N=4096) | 1202 ns..1214 ns | 2750 ns | 1210 ns | 1333 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 607 ns (N=4096) | 597 ns..614 ns | 3750 ns | 608 ns | 722 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 304 ns (N=4096) | 296 ns..327 ns | 1333 ns | 302 ns | 624 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 908 ns (N=4096) | 898 ns..914 ns | 4417 ns | 910 ns | 1030 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 6338 ns (N=4096) | 4794 ns..6626 ns | 24.2 us | 6022 ns | 4994 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 306 ns (N=4096) | 299 ns..324 ns | 1750 ns | 305 ns | 442 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 25.6 us (N=4096) | 25.6 us..25.7 us | 124.3 us | 25.7 us | 4083 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 68.4 us (N=4096) | 68.4 us..68.9 us | 78.4 us | 68.5 us | 1782 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 3558 ns (N=4096) | 3433 ns..3680 ns | 8833 ns | 3552 ns | 2464 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 70.0 us (N=4096) | 69.9 us..70.5 us | 79.8 us | 70.0 us | 2271 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 3786 ns (N=4096) | 3396 ns..4176 ns | 18.9 us | 3614 ns | 473 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 1.07 ms (N=256) | 1.07 ms..1.08 ms | 3.34 ms | 1.07 ms | 1213 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 4.28 ms (N=64) | 4.28 ms..4.30 ms | 4.32 ms | 4.28 ms | 3215 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 494 ns (N=4096) | 486 ns..502 ns | 17.9 us | 486 ns | 136 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 4161 ns (N=4096) | 3912 ns..5624 ns | 18.6 us | 2831 ns | 484 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 2357 ns (N=4096) | 2338 ns..2365 ns | 14.1 us | 2334 ns | 435 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 1387 ns (N=4096) | 1361 ns..1398 ns | 17.0 us | 1371 ns | 421 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 1.07 ms (N=256) | 1.07 ms..1.07 ms | 2.69 ms | 1.07 ms | 1220 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 3425 ns (N=4096) | 3143 ns..4634 ns | 17.7 us | 2526 ns | 484 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 1985 ns (N=4096) | 1971 ns..2012 ns | 8750 ns | 1968 ns | 467 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 4.29 ms (N=64) | 4.28 ms..4.29 ms | 4.33 ms | 4.28 ms | 2939 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 394.8 us (N=256) | 393.4 us..419.6 us | 953.8 us | 394.0 us | 580 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 66.9 us (N=4096) | 66.9 us..67.1 us | 77.8 us | 66.9 us | 468 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 66.9 us (N=4096) | 66.9 us..67.1 us | 169.0 us | 66.9 us | 491 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 9767 ns (N=4096) | 9705 ns..10.2 us | 28.1 us | 8086 ns | 433 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 267.9 us (N=1024) | 267.6 us..268.6 us | 983.4 us | 267.8 us | 562 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 5286 ns (N=4096) | 5096 ns..6017 ns | 65.3 us | 2488 ns | 478 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 2575 ns (N=4096) | 2220 ns..2592 ns | 9000 ns | 2559 ns | 494 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 267.9 us (N=1024) | 267.6 us..268.4 us | 333.9 us | 267.8 us | 542 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 248 ns | 66.9 us | 3086 ns | 142.1 us | 98.7 us | 286.0 us | 1.05 ms | 1.28 ms |
| trivial, blend off, depth on | 248 ns | 66.9 us | 3091 ns | 409.6 us | 98.6 us | 1.65 ms | 1.05 ms | 1.45 ms |
| trivial, blend on, depth off | 248 ns | 68.1 us | 3088 ns | 137.8 us | 98.7 us | 457.4 us | 1.05 ms | 1.28 ms |
| trivial, blend on, depth on | 248 ns | 68.5 us | 3088 ns | 363.6 us | 98.7 us | 1.59 ms | 1.05 ms | 1.60 ms |
| medium, blend off, depth off | 248 ns | 235.8 us | 3086 ns | 301.0 us | 98.6 us | 859.1 us | 1.05 ms | 2.38 ms |
| medium, blend off, depth on | 248 ns | 234.6 us | 3098 ns | 566.1 us | 98.6 us | 1.77 ms | 1.05 ms | 2.51 ms |
| medium, blend on, depth off | 248 ns | 235.0 us | 3093 ns | 326.4 us | 98.8 us | 726.9 us | 1.05 ms | 2.42 ms |
| medium, blend on, depth on | 248 ns | 237.7 us | 3086 ns | 539.5 us | 98.7 us | 1.72 ms | 1.05 ms | 2.59 ms |
| heavy, blend off, depth off | 248 ns | 4.72 ms | 3090 ns | 5.02 ms | 98.6 us | 10.27 ms | 1.05 ms | 29.84 ms |
| heavy, blend off, depth on | 248 ns | 4.72 ms | 3087 ns | 5.03 ms | 98.6 us | 10.31 ms | 1.05 ms | 29.84 ms |
| heavy, blend on, depth off | 248 ns | 4.72 ms | 3093 ns | 5.02 ms | 98.6 us | 10.55 ms | 1.05 ms | 29.84 ms |
| heavy, blend on, depth on | 248 ns | 4.72 ms | 3088 ns | 5.03 ms | 98.6 us | 10.35 ms | 1.05 ms | 29.84 ms |
| **median** | 248 ns | 235.4 us | 3088 ns | 474.5 us | 98.6 us | 1.69 ms | 1.05 ms | 2.47 ms |

Median over every draw case: 313.7 us.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 1114 ns | 3157 ns | 18.9 us | 299.3 us |
| medium | 1113 ns | 3239 ns | 22.1 us | 353.8 us |
| heavy | 1708 ns | 32.1 us | 513.1 us | 8.21 ms |
| **median** | 1114 ns | 3239 ns | 22.1 us | 353.8 us |

Median over every dispatch case: 20.5 us.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 5917 ns (N=4096) | 5139 ns..6765 ns | 11.8 us | 4877 ns | 4580 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 50.6 us (N=4096) | 50.5 us..51.0 us | 217.6 us | 50.6 us | 2533 ns |
| pair clear+draw | pass(load) + draw | trivial | 70.1 us (N=4096) | 69.9 us..70.5 us | 88.5 us | 70.2 us | 2344 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 5574 ns (N=4096) | 4924 ns..6173 ns | 10.2 us | 3132 ns | 2679 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 50.7 us (N=4096) | 50.5 us..51.1 us | 56.8 us | 50.7 us | 2486 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 1.74 ms (N=64) | 1.74 ms..1.84 ms | 1.70 ms | 1.74 ms | 11.6 us |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 8696 ns (N=4096) | 8361 ns..8863 ns | 17.2 us | 5769 ns | 4950 ns |
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 3305 ns (N=4096) | 3083 ns..4674 ns | 29.7 us | 2111 ns | 412 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 3550 ns (N=4096) | 3416 ns..3686 ns | 8917 ns | 3548 ns | 2470 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 97.9 us (N=1024) | 97.8 us..99.7 us | 377.5 us | 97.9 us | 5398 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 5760 ns (N=4096) | 5110 ns..6683 ns | 11.6 us | 3293 ns | 4393 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 1.74 ms (N=64) | 1.74 ms..1.95 ms | 1.80 ms | 1.74 ms | 13.4 us |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 99.5 us (N=1024) | 99.4 us..101.2 us | 145.4 us | 99.4 us | 5535 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 97.9 us (N=1024) | 97.8 us..99.6 us | 378.8 us | 97.8 us | 5374 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 3477 ns (N=4096) | 3129 ns..4632 ns | 17.2 us | 1930 ns | 410 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 5356 ns (N=4096) | 4702 ns..6122 ns | 27.2 us | 3063 ns | 2805 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 5809 ns (N=4096) | 4858 ns..6567 ns | 28.2 us | 3594 ns | 2698 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 6737 ns (N=4096) | 6425 ns..6886 ns | 36.9 us | 3295 ns | 5185 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 1.74 ms (N=64) | 1.74 ms..1.95 ms | 1.80 ms | 1.75 ms | 12.5 us |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 50.9 us (N=4096) | 50.5 us..51.0 us | 57.5 us | 51.0 us | 2519 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 68.5 us (N=4096) | 68.4 us..68.8 us | 99.8 us | 68.5 us | 1760 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 5484 ns (N=4096) | 4698 ns..6244 ns | 28.9 us | 3099 ns | 2608 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 73.6 us (N=1024) | 73.5 us..75.6 us | 80.7 us | 73.5 us | 5198 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 6443 ns (N=4096) | 5932 ns..6603 ns | 13.1 us | 3116 ns | 5003 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 75.5 us (N=1024) | 75.4 us..77.2 us | 299.6 us | 75.4 us | 6739 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 1.74 ms (N=64) | 1.74 ms..1.82 ms | 2.20 ms | 1.74 ms | 12.6 us |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 4324 ns (N=4096) | 4308 ns..5351 ns | 35.7 us | 2820 ns | 410 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 74.8 us (N=1024) | 74.7 us..76.4 us | 302.3 us | 74.7 us | 6018 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 863.9 us (N=256) | 862.8 us..909.2 us | 1.08 ms | 864.3 us | 5761 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 5996 ns (N=4096) | 4915 ns..6824 ns | 8500 ns | 4986 ns | 4654 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 33.4 us (N=4096) | 33.3 us..33.5 us | 129.1 us | 33.4 us | 383 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.6 ns (N=4096) | 0.3 ns..1.0 ns | 1167 ns | 0.1 ns | 125 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 5560 ns (N=4096) | 5048 ns..6138 ns | 16.0 us | 3276 ns | 2609 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 101.1 us (N=1024) | 101.0 us..102.9 us | 107.8 us | 101.1 us | 5603 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 863.8 us (N=256) | 862.6 us..937.9 us | 1.17 ms | 862.7 us | 5872 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 864.2 us (N=256) | 862.8 us..911.0 us | 1.10 ms | 864.7 us | 5967 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.9 ns (N=4096) | 0.6 ns..1.0 ns | 1250 ns | 0.0 ns | 88 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 8667 ns (N=4096) | 8417 ns..8817 ns | 39.6 us | 5209 ns | 5250 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 5487 ns (N=4096) | 4934 ns..6406 ns | 28.9 us | 3062 ns | 2659 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 5743 ns (N=4096) | 4630 ns..6303 ns | 50.2 us | 3289 ns | 4624 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 34.7 us | 30.9 us..35.2 us |
| vkQueueSubmit | 2 command buffers empty | 2 | 35.0 us | 31.9 us..35.2 us |
| vkQueueSubmit | 4 command buffers empty | 4 | 33.2 us | 32.6 us..37.5 us |
| vkQueueSubmit | 8 command buffers empty | 8 | 35.1 us | 34.4 us..36.4 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 37.0 us | 36.9 us..37.5 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 65.9 us | 58.6 us..67.9 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 75.6 us | 73.9 us..77.0 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 31.5 us | 31.0 us..47.9 us |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 32.8 us | 32.5 us..35.3 us |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 34.5 us | 34.3 us..35.0 us |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 43.7 us | 35.2 us..45.9 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 67.7 us | 63.8 us..69.5 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 75.2 us | 74.4 us..77.6 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 89.3 us | 89.0 us..91.9 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 47.4 us | 45.4 us..49.9 us |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 31.5 us | 31.4 us..47.5 us |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 33.0 us | 32.4 us..36.1 us |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 35.7 us | 35.4 us..36.2 us |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 36.7 us | 36.4 us..37.3 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 63.1 us | 58.0 us..63.6 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 78.4 us | 77.7 us..81.9 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 50.4 us | 49.9 us..52.9 us |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 34.9 us | 34.7 us..44.0 us |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 35.3 us | 35.0 us..35.8 us |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 34.7 us | 33.5 us..43.7 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 67.4 us | 59.7 us..71.5 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 77.6 us | 58.4 us..81.7 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 88.1 us | 87.4 us..90.8 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 47.4 us | 45.3 us..50.1 us |
| vkWaitForFences | signaled fence | 1 | 2842 ns | 2823 ns..4083 ns |
| vkGetFenceStatus | signaled fence | 1 | 1547 ns | 1535 ns..1560 ns |
| vkResetFences | unsignaled fence | 1 | 1372 ns | 1366 ns..1391 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 1480 ns | 1468 ns..1489 ns |
| vkWaitSemaphores | value reached | 1 | 2914 ns | 2896 ns..2922 ns |
| vkSignalSemaphore | host signal | 1 | 1859 ns | 1849 ns..1895 ns |
| vkWaitForFences | submit+wait round trip | 1 | 126.2 us | 125.4 us..137.2 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 127.8 us | 127.6 us..131.7 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 132.8 us | 132.4 us..137.2 us |

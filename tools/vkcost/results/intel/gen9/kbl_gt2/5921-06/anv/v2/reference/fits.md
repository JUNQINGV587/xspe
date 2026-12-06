| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdClearColorImage | color | 3235 ± 417 | bytes: 5.777e-05 ± 2.14e-05 | 5 | 21% |
| cpu_record | vkCmdClearColorImage | color | 2094 ± 212 | bytes: 6.574e-06 ± 7.38e-06 | 5 | 21% |
| gpu | vkCmdBindDescriptorSets | alone | 0 ± 0 | sets: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | alone | 32.25 ± 8.59 | sets: 17.36 ± 3.94 | 4 | 11% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 242.4 ± 135 | vertices: 1.054 ± 0.296; pixels: 0.1554 ± 0.07 | 8 | 88% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 133.5 ± 31.5 | vertices: 0.0001853 ± 9.29e-05; pixels: 0.0001343 ± 0.000108 | 8 | 51% |
| gpu | vkCmdDraw | medium, blend off, depth on | 242.4 ± 116 | vertices: 1.054 ± 0.265; pixels: 0.5929 ± 0.192 | 8 | 77% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 136.6 ± 24 | vertices: 0.0001549 ± 7.34e-05; pixels: 0.0004283 ± 0.000122 | 8 | 38% |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 1168 ± 11.8 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 457.8 ± 23.8 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 4040 ± 7.36 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 1686 ± 62.9 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 2.16 | color attachments: 301.8 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 217.3 | color attachments: 405.8 | 2 | 0% |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 5042 ± 1.49e+03 | bytes: 0.06284 ± 0.0227 | 6 | 55% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 2980 ± 319 | bytes: 0.000224 ± 5.68e-05 | 6 | 43% |
| gpu | vkCmdDrawIndirect | 1px | 1487 ± 409 | draws: 64.66 ± 29.1 | 4 | 33% |
| cpu_record | vkCmdDrawIndirect | 1px | 447 ± 17.9 | draws: 0.523 ± 0.564 | 4 | 7% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 242.5 ± 136 | vertices: 1.044 ± 0.295; pixels: 0.1496 ± 0.0693 | 8 | 89% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 136.5 ± 30.8 | vertices: 0.0001742 ± 8.79e-05; pixels: 0.0001366 ± 0.000106 | 8 | 49% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0.96 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 231.1 ± 2.28 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth on | 244 ± 103 | vertices: 0.9871 ± 0.241; pixels: 10.84 ± 2.57 | 8 | 78% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 142.3 ± 27.9 | vertices: 0.0001472 ± 9.07e-05; pixels: 0.002825 ± 0.000534 | 8 | 69% |
| gpu | vkCmdBeginRendering+End | clear/dontcare | 3083 ± 821 | color attachments: 778.5 ± 344 | 4 | 19% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 966.6 ± 575 | color attachments: 1569 ± 301 | 4 | 20% |
| gpu | vkCmdDispatch | heavy | 1212 ± 36.8 | groups of 64: 494.4 ± 6.15 | 4 | 2% |
| cpu_record | vkCmdDispatch | heavy | 229 ± 31.3 | groups of 64: 0.04056 ± 0.0117 | 4 | 28% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 171.4 ± 0.0559 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 300.8 ± 44.9 | | 1 | |
| gpu | vkCmdCopyBuffer | src host-visible | 3962 ± 552 | bytes: 0.1827 ± 0.0215 | 6 | 29% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 2417 ± 224 | bytes: 0.0002555 ± 5.19e-05 | 6 | 36% |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 5081 ± 51.3 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 2586 ± 85.5 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth off | 244 ± 104 | vertices: 0.988 ± 0.243; pixels: 10.83 ± 2.6 | 8 | 78% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 139 ± 26.6 | vertices: 0.0001493 ± 8.77e-05; pixels: 0.002794 ± 0.000513 | 8 | 67% |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | 2848 | color attachments: 717.5 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 707.5 | color attachments: 1753 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0.94 ± 0.292 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 48.44 ± 11.4 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 1350 ± 144 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 104.6 ± 12.3 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 3045 ± 158 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 227.1 ± 13.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0.7177 ± 0.123 | buffer barriers: 0.01678 ± 0.0169 | 5 | 27% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 59.69 ± 4.45 | buffer barriers: 5.488 ± 0.817 | 5 | 13% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 242.5 ± 66.5 | vertices: 1.043 ± 0.139; pixels: 0.161 ± 0.0304 | 8 | 38% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 140.7 ± 28.4 | vertices: 0.000169 ± 7.8e-05; pixels: 0.0001185 ± 9.13e-05 | 8 | 53% |
| gpu | pair copy+copy | one call, two regions | 5021 ± 683 | bytes: 0.1866 ± 0.0226 | 4 | 15% |
| cpu_record | pair copy+copy | one call, two regions | 4674 ± 97.4 | bytes: 0.0009522 ± 5.31e-05 | 4 | 4% |
| gpu | vkCmdBindDescriptorSets | +draw | 489.8 ± 0.122 | sets: 0.03199 ± 0.0445 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 406.8 ± 103 | sets: 4.567 ± 38.7 | 4 | 17% |
| gpu | vkCmdBeginRendering+End | load/store | 2090 ± 480 | color attachments: 966.9 ± 217 | 4 | 10% |
| cpu_record | vkCmdBeginRendering+End | load/store | 261.5 ± 30.9 | color attachments: 837.9 ± 17 | 4 | 2% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 4.562 ± 0.261 | color attachments: 301.1 ± 0.155 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 148.4 ± 25.6 | color attachments: 299.7 ± 13.6 | 4 | 5% |
| gpu | vkCmdCopyBuffer | src device-local | 3988 ± 508 | bytes: 0.1828 ± 0.0197 | 6 | 26% |
| cpu_record | vkCmdCopyBuffer | src device-local | 2405 ± 203 | bytes: 0.0002802 ± 5.1e-05 | 6 | 33% |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 248.2 ± 0.168 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 272.1 ± 64.8 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 242.3 ± 115 | vertices: 1.054 ± 0.262; pixels: 0.6004 ± 0.19 | 8 | 76% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 118.2 ± 23.5 | vertices: 0.0001626 ± 8.02e-05; pixels: 0.0005014 ± 0.000142 | 8 | 40% |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 5.06e+04 ± 85.6 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 2533 ± 66.1 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 60.35 ± 24.8 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0.96 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 234.8 ± 234 | | 1 | |
| gpu | vkCmdDraw | trivial, blend on, depth off | 242.6 ± 83.2 | vertices: 1.044 ± 0.175; pixels: 0.1639 ± 0.0388 | 8 | 59% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 139.3 ± 30.6 | vertices: 0.000181 ± 8.63e-05; pixels: 0.0001062 ± 9.73e-05 | 8 | 56% |
| gpu | vkCmdDraw | medium, blend on, depth off | 242.2 ± 76.6 | vertices: 1.06 ± 0.174; pixels: 0.5602 ± 0.109 | 8 | 46% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 130.2 ± 26 | vertices: 0.0001541 ± 8.18e-05; pixels: 0.0004368 ± 0.00014 | 8 | 43% |
| gpu | vkCmdDraw | heavy, blend off, depth off | 244 ± 103 | vertices: 0.9878 ± 0.241; pixels: 10.82 ± 2.57 | 8 | 78% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 144.3 ± 28.3 | vertices: 0.0001432 ± 8.98e-05; pixels: 0.002696 ± 0.000513 | 8 | 68% |
| gpu | vkCmdBeginRenderPass+End | load/store | 2036 | color attachments: 876.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 367.1 | color attachments: 971.4 | 2 | 0% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 248 ± 0.103 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 103.8 ± 19 | | 1 | |
| gpu | vkCmdPushConstants | alone | 0 ± 0 | bytes: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdPushConstants | alone | 34.06 ± 1.69 | bytes: -0.03541 ± 0.0216 | 4 | 9% |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 376.1 ± 3.29 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 261 ± 44.6 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, nearest | 3.201e+05 ± 1.02e+03 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 6453 ± 355 | | 1 | |
| gpu | vkCmdBeginRendering+End | load/dontcare | 2020 ± 504 | color attachments: 1071 ± 231 | 4 | 11% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 273.4 ± 40.7 | color attachments: 852.8 ± 22.4 | 4 | 2% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 248 ± 3.58 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 150.6 ± 108 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/store | 2706 | color attachments: 851.4 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 702.4 | color attachments: 1762 | 2 | 0% |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 7.014e+04 ± 157 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 2344 ± 77.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0.53 ± 0.0946 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 142.2 ± 29.7 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 10.09 ± 21.2 | | 1 | |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 5574 ± 417 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 2679 ± 151 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 5.067e+04 ± 122 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 2486 ± 56.7 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth on | 243.9 ± 103 | vertices: 0.9872 ± 0.241; pixels: 10.83 ± 2.58 | 8 | 78% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 120.1 ± 25.5 | vertices: 0.0001661 ± 9.31e-05; pixels: 0.002844 ± 0.000565 | 8 | 68% |
| gpu | pair copy+copy | two calls, disjoint | 5059 ± 704 | bytes: 0.1865 ± 0.0231 | 4 | 15% |
| cpu_record | pair copy+copy | two calls, disjoint | 4617 ± 157 | bytes: 0.0008447 ± 8.07e-05 | 4 | 6% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 5041 ± 63.1 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 2437 ± 133 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 1350 ± 3.34 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 125.3 ± 11.4 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 10.07 ± 27.3 | | 1 | |
| gpu | vkCmdDrawIndirect | half the target | -42.22 ± 20.7 | draws: 6.697e+04 ± 10.7 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | half the target | 403.5 ± 31.5 | draws: 45.11 ± 3.72 | 4 | 8% |
| gpu | vkCmdDispatch | trivial | 1188 ± 203 | groups of 64: 18.57 ± 2.43 | 4 | 25% |
| cpu_record | vkCmdDispatch | trivial | 216.1 ± 8.71 | groups of 64: 0.02425 ± 0.00256 | 4 | 7% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 31.02 ± 32.5 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 8696 ± 34.5 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 4950 ± 287 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 12.58 ± 0.679 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 1.12e+06 | dst pixels: 0.7308 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 8374 | dst pixels: 2.516e-05 | 2 | 0% |
| gpu | vkCmdDraw | medium, blend off, depth off | 242.2 ± 81.6 | vertices: 1.059 ± 0.185; pixels: 0.5471 ± 0.114 | 8 | 55% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 137.8 ± 26.1 | vertices: 0.0001494 ± 7.98e-05; pixels: 0.0004403 ± 0.000137 | 8 | 46% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 67.09 ± 22.2 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 3608 ± 741 | image barriers: 663.8 ± 324 | 3 | 11% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 502.6 ± 234 | image barriers: 1194 ± 141 | 3 | 7% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 3305 ± 86.4 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 411.9 ± 24.3 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 3550 ± 11.7 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 2470 ± 53.2 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 405.9 ± 2.96 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 508.4 ± 60.4 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 1351 ± 3.46 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 104.2 ± 16.4 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 2.688e+05 | dst pixels: 0.1973 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 5884 | dst pixels: 0.000617 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 1.718 ± 0.618 | color attachments: 302.2 ± 0.368 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 153.6 ± 12.1 | color attachments: 290.7 ± 6.38 | 4 | 2% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 1950 | color attachments: 953.4 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 460.5 | color attachments: 951.9 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0.22 ± 0.155 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 84.55 ± 8.27 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0.96 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 210.9 ± 14.3 | | 1 | |
| gpu | vkCmdDispatch | medium | 1166 ± 172 | groups of 64: 21.9 ± 2.39 | 4 | 21% |
| cpu_record | vkCmdDispatch | medium | 208.8 ± 11.5 | groups of 64: 0.02479 ± 0.00352 | 4 | 10% |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 5032 ± 1.38e+03 | bytes: 0.06298 ± 0.0205 | 6 | 53% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 2991 ± 310 | bytes: 0.000221 ± 5.44e-05 | 6 | 42% |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.742e+06 ± 2.14e+05 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.336e+04 ± 1.16e+03 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 9.95e+04 ± 54.2 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 5535 ± 154 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 9.43 ± 27.2 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/store | 3056 ± 1.05e+03 | color attachments: 849.6 ± 446 | 4 | 25% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 976.2 ± 487 | color attachments: 1607 ± 256 | 4 | 16% |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 10.06 ± 25.4 | | 1 | |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 494.2 ± 1.75 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 135.7 ± 7.37 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 3477 ± 139 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 409.5 ± 13.6 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 5356 ± 278 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 2805 ± 144 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 2170 ± 215 | draws: 117.4 ± 17.4 | 4 | 12% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 470.6 ± 21.8 | draws: -0.542 ± 0.627 | 4 | 8% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 5809 ± 388 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 2698 ± 58.3 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0.94 ± 0.271 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 86.4 ± 8.02 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 2.437 | color attachments: 301.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 217.8 | color attachments: 406.1 | 2 | 0% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 3363 ± 280 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 422.4 ± 19.6 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 6737 ± 10.5 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 5185 ± 250 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0.94 ± 0.245 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 93.4 ± 46 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 4143 ± 346 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 527.1 ± 30.1 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 6.655e+05 ± 3.3e+03 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 5805 ± 443 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 405.8 ± 3.33 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 241.4 ± 54.6 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | -16.05 ± 27.4 | draws: 6.696e+04 ± 14.2 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 437.1 ± 37.7 | draws: 41.03 ± 4.06 | 4 | 10% |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 236.7 ± 1.51 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1.744e+06 ± 2.02e+05 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1.247e+04 ± 769 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0.41 ± 0.288 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 67.22 ± 14 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 3425 ± 243 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 484.2 ± 18.5 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 237.1 ± 4.4 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 20.74 ± 18.2 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0.53 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 115.7 ± 36.2 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 248 ± 0.0258 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 390.7 ± 79.3 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 2.166e+04 ± 12 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 887.5 ± 21.5 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 1115 ± 3.7 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 272.7 ± 12.7 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 5.091e+04 ± 131 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 2519 ± 111 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0.96 ± 0.086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 208.1 ± 2.01 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0.94 ± 0.279 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 70.85 ± 14.6 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 489.7 ± 0.288 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 491.4 ± 2.68 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | 0.45 ± 0.0516 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 72.16 ± 50.6 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 460.2 ± 1.54 | bytes: 0.005901 ± 0.0186 | 3 | 0% |
| cpu_record | vkCmdPushConstants | +draw | 300.7 ± 35.3 | bytes: -0.3873 ± 0.406 | 3 | 9% |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 2.166e+04 ± 8.51 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 1017 ± 55.6 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 30.82 ± 27 | | 1 | |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 6.846e+04 ± 54 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 1760 ± 50.3 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 2922 ± 28.7 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 1229 ± 80.8 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 0.9 ± 0.228 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 86.95 ± 7.7 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 234.9 ± 1.97 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 12.39 ± 20.8 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 5484 ± 142 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 2608 ± 71.6 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 1108 ± 2.41 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 220.9 ± 17.8 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 27 ± 5.2 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 4222 | pixels: 0.001378 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 1265 | pixels: 0.00133 | 2 | 0% |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 7.365e+04 ± 39.4 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 5198 ± 142 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 6443 ± 138 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 5003 ± 165 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 288.6 ± 0.133 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 267 ± 38.5 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 3.948e+05 ± 1.5e+05 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 580.5 ± 48.2 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 7.553e+04 ± 47.8 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 6739 ± 333 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 376.2 ± 3.41 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 317.2 ± 46.2 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 2.162e+04 ± 8.72 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 977.2 ± 53.9 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 0.36 ± 0.107 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 44.17 ± 12.9 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 4324 ± 9.37 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 409.9 ± 7.82 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 44.95 ± 26.1 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 385 ± 3.35 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 453.8 ± 131 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 0.96 ± 0.245 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 60.73 ± 6.71 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 358.1 ± 0.314 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 337.4 ± 40 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0.55 ± 0.159 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 67.12 ± 17.5 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 388.7 ± 3.25 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 629.5 ± 25.7 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 9.532e+04 ± 141 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 6617 ± 168 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 460.3 ± 6.62 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 401.6 ± 54.6 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 7.479e+04 ± 38 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 6018 ± 97.7 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 248.1 ± 3.6 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 256.8 ± 35.2 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0.59 ± 0.241 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 105.9 ± 18.8 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 84.01 ± 13.6 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0.94 ± 0.271 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 74.05 ± 15 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 5.526e+05 | dst pixels: 0.3767 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 6294 | dst pixels: 0.0002288 | 2 | 0% |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 8.639e+05 ± 1.2e+05 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 5761 ± 547 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 19.47 ± 1.38 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 34.43 ± 20.9 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 3.339e+04 ± 36.8 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 382.9 ± 21.7 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 0.94 ± 0.279 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 80.62 ± 10.9 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 3597 ± 192 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 523.4 ± 26.6 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 248.2 ± 0.0774 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 136.5 ± 9.12 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0.59 ± 0.262 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 125 ± 25 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 358.1 ± 6.53 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 207.6 ± 30.1 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 5560 ± 238 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 2609 ± 112 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0.94 ± 0.241 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 75.06 ± 12.1 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 0.9 ± 0.258 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 61.36 ± 13.3 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1.011e+05 ± 17.6 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 5603 ± 143 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 489.9 ± 0.159 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 494.9 ± 72.2 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1739 ± 2.92 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 320.2 ± 9.07 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 20.08 ± 25.3 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0.94 ± 0.292 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 92 ± 16.5 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 489.7 ± 0.284 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 457.2 ± 63.5 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 0.94 ± 0.245 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 58.07 ± 12.3 | | 1 | |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 8.638e+05 ± 8.35e+04 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 5872 ± 222 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 8.642e+05 ± 1.21e+05 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 5967 ± 540 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 14.4 ± 18.2 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0.94 ± 0.279 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 87.91 ± 19.4 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 8667 ± 34.3 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 5250 ± 83.8 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 5487 ± 94.3 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 2659 ± 226 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 2.56e+04 ± 16.8 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 4083 ± 167 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 713.6 ± 1.19 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 374.7 ± 22.7 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 50.05 ± 23.9 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 772.6 ± 2.98 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 470.2 ± 88.5 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 32.48 ± 4.68 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 4043 ± 4.94 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 1677 ± 83.8 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 2399 ± 50.9 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 147 ± 17.2 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 6.844e+04 ± 17 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 1782 ± 71.7 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 619.8 ± 0.275 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 1384 ± 22.8 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 447.1 ± 6.59 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 44.81 ± 8.66 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 1 ± 0.284 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 69.95 ± 17.9 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 372 ± 3.37 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 290.5 ± 42.3 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 0.96 ± 0.241 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 78.06 ± 18.8 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 7.002e+04 ± 107 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 2271 ± 79.6 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 376.3 ± 3.32 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 215 ± 28.2 | | 1 | |
| cpu | vkQueueSubmit | empty | 3.137e+04 ± 2.16e+03 | command buffers: 706.9 ± 132 | 7 | 18% |
| cpu | vkQueueSubmit | fill64 | 3.22e+04 ± 2.84e+03 | command buffers: 1100 ± 196 | 7 | 26% |
| cpu | vkQueueSubmit2 | empty | 3.172e+04 ± 3.36e+03 | command buffers: 704 ± 203 | 7 | 32% |
| cpu | vkQueueSubmit2 | fill64 | 3.479e+04 ± 4.57e+03 | command buffers: 958.4 ± 292 | 7 | 29% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 4.736e+04 ± 931 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 2842 ± 6.25 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 1547 ± 4.77 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 1372 ± 4.83 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 1480 ± 1.63 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 2914 ± 5.27 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 1859 ± 8.44 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 1.262e+05 ± 2.04e+03 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 1.278e+05 ± 1.94e+03 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 1.328e+05 ± 188 | | 1 | |

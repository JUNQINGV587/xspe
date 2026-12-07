# src/sys/flash: Adobe Flash Player (AVM1 and AVM2)

Package `SYS.FLASH` (uses `CL`, `CORE`, `LIB`). Loads SWF containers (`FWS` uncompressed and `CWS` zlib-compressed via `src/lib/swf.lisp`) and dispatches automatically between ActionScript 1/2 (`src/isa/avm1`) and ActionScript 3 ABC v46.16 (`src/isa/avm2` via `src/lib/abc.lisp`).

| File | Contents |
| --- | --- |
| `link.lisp` | SWF loading, `CWS` inflation, ABC parsing, AVM1/AVM2 initial frame setup, HLE hooks. |
| `rt.lisp` | Multiname/global resolution, native call dispatch, `rt-slice`, `rt-run`, `rt-report`. |
| `main.lisp` | Machine entry for `kit` (`-DXSPE_MACHINE=flash`). |
| `hle/flash.lisp` | Core builtins (`trace`, `Math`) in `hle` mode. |

## Gaps

- `ZWS` (LZMA) SWF compression returns `fmt-e-unsupported`.
- No 2D vector shape tessellation, morph shapes, bitmaps, text/fonts, audio mixer, or display list rendering yet.
- `flash.*` API classes (`flash.display.*`, `flash.events.*`, `flash.utils.*`) and timeline actions stop cleanly with the unresolved class/property/API name.

## The command line

`kit [options] IMAGE`. The options and settings of every machine, what the
command line refuses and what a run says first are in
[docs/run.md](../../../docs/run.md#options-of-every-machine). This page has
the machine's own.

<!-- modes -->
Modes: `hle`, `lle` (the first is the default; `-DXSPE_MODE`).

The machine declares no option of its own.

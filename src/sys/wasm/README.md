# WebAssembly (src/sys/wasm)

A build with `-DXSPE_MACHINE=wasm` runs a WebAssembly binary module, a WASI command (#2032):

    kit.wasm.lle [options] MODULE [-- ARGS...]

- MODULE is read into guest memory and instantiated with WASI preview 1's functions as its imports
  (`wasi.lisp`): `fd_write`, `fd_read`, `proc_exit`, `args_sizes_get`, `args_get`, `environ_sizes_get`,
  `environ_get` and `clock_time_get`. An import of anything else, or of another type, fails the instantiation,
  said with the import's names.
- Its start function runs, if it has one, then its export `_start`; with `--invoke NAME` its export NAME
  instead, ARGS its arguments (decimal integers for its i32 and i64 parameters), its results printed
  (`result K VALUE`, an integer signed).
- `args_get` gives MODULE's path, then ARGS (only the path with `--invoke`). The environment is empty.
  `fd_write` writes fd 1 to standard output and fd 2 to standard error; `fd_read`'s fd 0 is `--input FILE`'s
  bytes, then the end. The exit status is `proc_exit`'s code, or 0 when the call returns.
- A trap stops the run as a fault, said with its kind and the instructions run. The code runs on the ISA's
  executor through the runner (`run.lisp`), in slices of a million instructions (a "frame" for the watchdog and
  `--frames`). No display: the run is as with `--no-gpu`. No state loads yet.

<!-- modes -->
Modes: `lle` (the only one: the module runs on its modelled memories; WASI's functions are the host's).

<!-- options -->
| Option | Default | |
|---|---|---|
| `--invoke NAME` | `_start` | call the export NAME in place of `_start`, ARGS its integer arguments; its results said |
| `--input FILE` | the end | fd 0's bytes (`fd_read`): FILE's, then the end |
| `-- ARGS` | none | the module's arguments after its own path (`args_get`), or `--invoke`'s |

Tests: `tests/sys/wasm/tests.cmake` in a build of the machine (`ctest -R wasm_kit`); the area's own tests are
`tests/isa/wasm/tests.cmake`'s, in any build.

## The area

`SYS.WASM` is the store of WebAssembly instances around the instructions of `ISA.WASM` (`src/isa/wasm`), and
the runner that calls their functions:

- `link.lisp`: the store ([WASM3] 4.2.3) as arrays, index 0 none: functions, tables, memories and globals, each
  owned by the instance that defined it. An instance keeps one index space a kind as a run of `*WL-SPACE*`, so
  every index of its code resolves as its base plus the index. `WASM-REGISTER` names an instance for the imports;
  `WASM-INSTANTIATE` reads a module (`src/lib/wasmmod.lisp`), resolves each import by its module and field names
  among the registered instances' exports, matches its kind and its type, allocates the module's own items and
  its globals' values, and on any failure takes back everything it allocated, saying why in `*WL-WHY*` and
  `*WL-ARG*`. Then its active element segments write their tables and its active data segments their memories;
  one past its table's or memory's size fails the instantiation but takes nothing back, as [WASM3] 4.5.4 has it.
- A memory's bytes are a run of guest memory in the memories' region (`*WL-MEM-REGION*`, `*WL-MEM-REGION-END*`),
  its room reserved whole: its maximum, or `*WL-MEM-CAP*` pages (1024, 64 MiB) when it has none or a larger one.
  `WASM-MEM-GROW` grows it in place up to that room (#2223). Guest memory starts zero, so only the region's bytes
  a memory had before (below `*WL-MEM-HIGH*`) are zeroed again when given out, eight a write. A table's elements
  are a run of `*WL-ELEMS*`, its room `*WL-TABLE-CAP*` the same way.

- `run.lisp`: `WASM-CALL` runs a store function on one ISA state: each instruction fetched from the module's
  bytes (`WASM-FETCH`, `src/isa/wasm`) and run by `WASM-EXECUTE`. Blocks, frames and saved locals are arrays; a
  call into another instance writes the state's globals and table back to the store and loads the other's (its
  memory by its base); call_indirect compares types; tail calls reuse the frame; memory.grow and table.grow go
  through the store's rooms; `memory.init`, `data.drop`, `table.init` and `elem.drop` work on the instance's
  segments (a passive one kept by `link.lisp` with its bytes or references, an active or declarative one dropped
  at instantiation). Each call has `*WR-FUEL*` instructions. `WASM-CALL-EXPORT` calls an export by name,
  `WASM-RUN-START` the start function.
- `wasi.lisp`: a WASI preview 1 subset as a host module, made at compile time and instantiated and registered
  as `wasi_snapshot_preview1` (`WASI-INSTANTIATE`): `fd_write` (fd 1 and 2), `proc_exit`, `args_sizes_get`,
  `args_get` (the arguments `WASI-SET-ARGS` gives) and `clock_time_get` (the monotonic clock).

Not done yet: a validator before instantiation, block types with several values, exceptions, the rest of WASI
(`random_get`: the platform has no entropy source yet; files beyond fds 0 to 2; an environment), float
arguments for `--invoke`, and states.

| Test | |
|---|---|
| `wasm_modread` | the module reader on our own modules (`tests/isa/wasm/wmods.lisp`) and on broken copies |
| `wasm_link` | one module linked to another by name, and each failing import rolled back |
| `wasm_segs` | segments writing own and imported tables and memories, a trap after allocation, `WASM-MEM-GROW` |
| `wasm_wasi` | calls, blocks, calls between instances, the WASI functions, traps, the fuel |

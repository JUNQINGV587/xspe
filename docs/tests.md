# Tests

`ctest --test-dir build` runs everything. `tests/` mirrors `src/`:
`tests/isa/<isa>`, `tests/sys/ps3/{lv2,loader,auto}`, `tests/isel`,
`tests/rec`, `tests/present`, `tests/core`; `tests/lower` lowers the areas
to C, `tests/eval` and `tests/reader` check ctil itself. Each directory has
a `tests.cmake` that `tests/CMakeLists.txt` includes.

* **Golden tests** (`tests/golden.cmake`) run ctil and compare stdout with a
  `.out` file. Accept a new output with
  `cmake -DCTIL=build/tools/ctil/ctil -DMODE=--eval -DINPUT=f.lisp -DEXPECTED=f.out -DACCEPT=1 -P tests/golden.cmake`.
* **ECL tests** (`tests/eclcmp.cmake`, `lps3_ecl_test` in
  `tests/CMakeLists.txt`) load the same files in ctil and in ECL and require
  identical output. ECL is the reference Common Lisp: whenever they differ,
  ctil is wrong. These tests run only where `ecl` is installed.
* **Lowering tests** (`tests/lowcmp.cmake`, `lps3_lower_test`) run a
  description through ECL and through `ctil --emit`, compile the C with
  `-Wall -Wextra -Werror` against the unix resolute, run it, and require
  identical output. The test file ends with `#-ctil (main)` so that ECL runs
  the entry. The C prefix is the build's `LPS3_PREFIX` (`tests/prefix.cmake`
  passes it to ctil and the compiler).
* **Generated Lisp** (`src/isa/*/gen/`, and the cost models in `src/isa/*/cost/`,
  `cost_regen`, which also needs `-DLPS3_UCAS_DIR`) is checked against its generator when
  the inputs are available (`-DLPS3_REGEN=ON`, inputs from `cpmfile.json`;
  `CPM_SOURCE_CACHE` may point at an existing cache).
* **PS3 autotests** (`tests/sys/ps3/auto/`, label `auto`) boot the prebuilt programs
  of a [ps3autotests](https://github.com/AlexAltea/ps3autotests) checkout
  (`-DLPS3_AUTOTESTS=<dir>`, default `~/ps3autotests`, skipped when absent)
  in ECL through the loader and the HLE, and compare their TTY output or
  `/app_home/output.txt` with the `.expected` of a real PS3, as its
  `run-tests.py` does. `auto_fasl` compiles the description once for all of
  them. A run leaves `log.txt`, `tty.log`, the files written (`fs/`) and,
  on a mismatch, `got.txt` in `build/tests/auto/<name>/`; `LPS3_TRACE=1`
  logs every syscall. Known failures are listed, with the reason, in
  `tests/sys/ps3/auto/tests.cmake`.

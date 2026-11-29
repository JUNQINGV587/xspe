# Tests

`ctest --test-dir build` runs everything.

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
  the entry.
* **Generated Lisp** (`src/*/gen/`, and the cost models in `src/target/*/cost/`,
  `cost_regen`, which also needs `-DLPS3_UCAS_DIR`) is checked against its generator when
  the inputs are available (`-DLPS3_REGEN=ON`, inputs from `cpmfile.json`;
  `CPM_SOURCE_CACHE` may point at an existing cache).

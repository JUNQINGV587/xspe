/* ctil: where this build's tree has the Lisp files ctil loads first (the prelude, the symbols' file).
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Each path in a field of a fixed length, in a file of its own: the only bytes of the binary that say
 * where it was built, at the same place in the binaries of two trees built the same. The digest of the
 * binary leaves them out (digest.c, ctil_self_digest), so both are the same ctil to a cache; the files'
 * bytes are inputs as loads.
 */
#include "lisp.h"

typedef char ctil_prelude_path_fits[sizeof(CTIL_PRELUDE) <= CTIL_LISP_PATH_MAX ? 1 : -1];
typedef char ctil_clsyms_path_fits[sizeof(CTIL_CLSYMS) <= CTIL_LISP_PATH_MAX ? 1 : -1];
const char ctil_lisp_paths[2][CTIL_LISP_PATH_MAX] = {CTIL_PRELUDE, CTIL_CLSYMS};

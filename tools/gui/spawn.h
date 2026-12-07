/* SPDX-License-Identifier: GPL-3.0-or-later
   spawn.h: running a command on MS-DOS (DJGPP), which has no fork(): spawnvp(P_WAIT), to the command's end.
   Included after <sys/wait.h>. A wait status here is POSIX's usual one, the exit code shifted left 8 (DJGPP's own
   macros are replaced by these, as nothing else on DOS makes a status); elsewhere this header is empty. */
#ifndef GUI_SPAWN_H
#define GUI_SPAWN_H
#ifdef __DJGPP__

#undef WIFEXITED
#undef WEXITSTATUS
#undef WIFSIGNALED
#undef WTERMSIG
#define WIFEXITED(s) (((s) & 0x7f) == 0)
#define WEXITSTATUS(s) (((s) >> 8) & 0xff)
#define WIFSIGNALED(s) (((s) & 0x7f) != 0)
#define WTERMSIG(s) ((s) & 0x7f)

/* ARGV run in DIR (NULL or "": here) to its end, its standard output and error into the file OUT (NULL: this
   program's); its wait status, 127 << 8 when it could not run */
int dos_run(char *const argv[], const char *dir, const char *out);

#endif
#endif

<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# tools/gui: the kit builder

`tools/gui` builds a kit for people who do not want to use CMake. You choose
a console, read what it is made of, choose a mode and press **Build**. The
program builds `kit.<console>.<model>.<mode>` with the system's `cc`. The log
shows each command it runs and that command's output while the build runs.

It is one C99 program, built by the system's `cc` with plain Xlib. It does
not use Motif or any other toolkit. It draws in Motif's style itself. The
same program also runs on MS-DOS, on the VGA's 320x200 screen (see
[On MS-DOS](#on-ms-dos)).

```sh
cd tools/gui && make        # POSIX make; X11 from /usr/local, /usr/X11R6 or /opt/X11
./gui                       # the window
./gui --build ps3 hle       # the same build with no window
```

The program finds the source tree in this order:

1. `--src DIR`.
2. The working folder, or the first folder above it that has
   `CMakeLists.txt` and `src/sys`.
3. The tree the program was built in.

xspe does not compile itself yet, so the builder needs the sources: it reads
the tree when it runs, and it builds from that tree.

## The window

The window is a notebook with five tabs: Home (Welcome), Kits (the Kit
manager), Board, Explore (the Compiler Explorer) and Viewer. Tabs and
buttons have short names, the same in the large UI and the small one.
A pointer that rests on one for 0.7 s shows a tooltip that says more.
Tooltips also name the radio buttons and the parts of the Board.

### Welcome

- **Voyager 1**, turning slowly. The CPU draws it: the program builds a
  mesh of the bus, the dish, the booms and the antennas, and fills its
  triangles with a depth buffer and flat shading (`voyager.c`). It does not
  use GL. The picture is redrawn every 40 ms, but only while this tab is
  showing.
- A few words on xspe and kits, and the counts of the tree: consoles that
  build, skeletons, and kits already built.
- **Source tree** and **Build folder**. The build folder defaults to
  `SRC/build-kit/<console>.<mode>`, which `.gitignore` leaves out. Press
  Return in Source tree, or **Rescan**, to read the tree again.

### Kit manager

- **Console** is a Motif option menu: pressing it pops up the list of
  each folder of `src/sys` that has a `machine.cmake`, with the first
  heading of its `README.md`. A skeleton (a `machine.cmake` that stops
  with `FATAL_ERROR`) is shown in grey, and Build stays off for it.

Under it are three sub-tabs:

- **Config** (the configuration):
  - The mode: HLE (the game's SDK hooked), MLE (the kernel and services)
    or LLE (the hardware modelled, under the console's own firmware).
    Only the modes in the machine's `XSPE_MACHINE_MODES` can be chosen
    (docs/run.md).
  - The Vulkan limits: `spec` (the specification's minimums) or `device`
    (`vulkaninfo` on this machine, `cmake/vklimits.cmake`).
- **Info** (the description). Quick facts come first: the kit, the main
  CPU, the processors and the number of parts (how many of them this
  mode models). The text under them is read when the program runs, and
  computed again for each mode, because a machine's areas can depend on
  the mode (nx in lle adds the A32 guest and the devices). It shows:
  - the kit's name and the main CPU;
  - the guest ISAs with their models and their README headings, and whether
    each is recompiled onto the CPU host;
  - the GPU hosts;
  - the system areas, with the ones this mode leaves out marked;
  - the devices;
  - the build switches that are on;
  - the first comment of `machine.cmake`.

  None of this is written in the GUI. It comes from `machine.cmake`,
  `cmake/models.cmake` and `cmake/switch.cmake`, run in the GUI's own CMake
  reader, and from the README files.
- **Log**. The build's output as it comes in:
  - commands (`$ ...`) in blue, `-- ...` messages in green and errors in
    red;
  - `[n/total]` for each step;
  - at most 12 rows of a long line (the ctil command names about 300 files).

  The whole log is also written to `<build>/gui/log.txt`.
Under the sub-tabs' page are **Build**, **Stop** (it stops the build's
whole process group) and **Clear** (the log). Build shows the Log. Up and
Down choose a console, Return builds, and Page Up and Page Down scroll the
log.

### Board

A drawing of the machine's board, in black outlines on white
with no colour (`board.c`). It shows where the parts roughly sit, not
the whole machine. The parts come from the same reading as Info
(`mach.c`, `MachParts`):

- **The chip.** It holds the processors: the main CPU (`XSPE_MACHINE_CPU`,
  its outline doubled) and the guests' other models (`XSPE_<ISA>_MODELS`,
  or the guest's name).
- **The devices on the chip**, under the processors. They are the Lisp
  files of the machine's own device areas (`sys/<machine>/...`) and of
  the `dev/<x>` area that those files' first lines name. For the Switch
  that is `dev/tegra`, because `soc.lisp` says "the Switch's Tegra X1",
  so the chip is labelled TEGRA.
- **The memories** beside the chip: a file whose name has `ram` or
  `mem`, such as the N64's `rdram.lisp`. A machine with none gets one
  chip called RAM.
- **The controllers** in the board's other room: the other device areas.
  A machine with no device areas gets its own folder's Lisp files
  instead, without the run's files (main, loop, sched, show and the
  like).

A device this mode does not model (a device area outside LLE) is drawn
dashed. Only the outline of the board belongs to a machine. The Switch's
is an L with a notch and screw holes ([BOARDS]); every other machine's is
a rectangle.

Choosing a part opens its Lisp file in the Viewer: a device's own file,
a model's `isa/<guest>/model/<model>.lisp`, or the first Lisp file of a
controller's area. A part's tooltip names its file.

### Viewer

The Viewer shows a Lisp file of the console, highlighted: comments,
strings, keywords, numbers, and each def-form's head and name. **File** is
an option menu of the parts' files. A part chosen on the Board adds its
file to the list.

### Compiler Explorer

- **Kits built**. The program lists the kits it finds:
  - `kit.*` in `SRC/build-kit/*/`;
  - `kit` and `kit.*` in each `SRC/build*/` that CMake made.

  Each kit is shown with its machine and mode. These come from its name, or
  from the `CMakeCache.txt` beside it.
- **Guest assembly (in)**, at the top. An editor for the main CPU's assembly. It starts
  with a short loop in that CPU's usual syntax (PowerPC, A64, MIPS or
  x86-64).
- **Host assembly (out)**, under the guest's. **Translate** runs
  `KIT --explore FILE.s` and shows what the kit writes.

Both panes go through one small highlighter (`asmhl.c`). It colours
comments, labels, mnemonics, directives, registers, numbers and strings, and
a disassembly's addresses and bytes. It recognises them by the shape of the
words, so it works for every ISA.

The kit does the translating, so the GUI needs no objdump and no assembler
of its own. A kit built without the option says so in the out pane.

**What the kit is asked for.** No kit has `--explore` yet. Kits leave both
the guest assembler and the host disassembler out by default, and xspe does
not have a run-time version of either:

- The guest assemblers (`src/isa/*/asm.lisp`) are compile-time Common Lisp
  that the tests use.
- No x86-64 disassembler runs in a kit.

The GUI's side of the interface:

- `KIT --help` names `--explore` when the kit has it.
- `KIT --explore FILE.s` reads FILE in the main CPU's syntax and recompiles
  it as the kit would recompile a game's code. It writes the host code to
  stdout:
  - a `; ADDRESS: guest instruction` comment line for each guest
    instruction;
  - then the host instructions made from it, as
    `ADDRESS: BYTES  instruction`.
- On an error it exits with a non-zero status and writes `FILE:LINE:
  words`.

The pixels are drawn into memory (`draw.c`) and sent to the window with
`XPutImage`. The program waits with `select` on the X connection and on the
pipes of its children (the build and the explorer's kit). The build runs as
a child process, the program itself with `--build`, in its own process
group. The window keeps answering while the build runs.

The look follows Motif: a grey background, shadows 2 dots wide (light at the
top and left, dark at the bottom and right), etched frames with their titles
in the line, notebook tabs, diamond radio buttons, a sunken ring around the
default button, and scroll bars with arrows. The letters are X11's
misc-fixed fonts, 6x13 and 7x13B ([XMISCFIXED], public domain). They are
compiled into `font.h` by `fontgen.c` (`make fonts`), so the program does
not need the X server's fonts.

## Without a window

```
gui --build MACHINE [MODE] [--src DIR] [--out DIR] [--jobs N] [--vk-limits spec|device]
    [--configure-only] [-D NAME=VALUE]...
gui --list [--src DIR]                      the consoles and their modes
gui --describe MACHINE [MODE] [--src DIR]   the Components pane as text
gui --shot FILE.ppm [--tab welcome|kits|board|explore|view] [--angle RAD] [--machine M] [--mode M]
    [--kit PATH] [--translate] [--log FILE] [--size WxH] [--vga] [--popup] [--sub config|info|log] [--open FILE] [--tip X,Y]
gui -P SCRIPT | -E COMMAND...               the build's own `cmake -P` and `cmake -E`
```

`-D NAME=VALUE` sets a cache entry after the GUI's own entries, as `cmake -D`
would. For example, `-D XSPE_CTIL_WORKERS=1` runs ctil's searches in one
process.

`--shot` draws the window into a PPM file, with no display. It uses the same
drawing code as the window. It has these options:

- `--tab` chooses the tab.
- `--angle` turns the spacecraft.
- `--log` fills the log pane from a file.
- `--translate` presses Translate (on the kit given with `--kit`) and waits
  for the kit's answer.
- `--vga` draws the DOS screen instead: 320x200, 8x8 letters, and the 256
  colours the VGA shows.
- `--popup` opens the tab's option menu, `--sub` chooses the Kit
  manager's sub-tab, `--open FILE` shows a file under `src/` in the
  Viewer, and `--tip X,Y` shows the tooltip for that point. The letters are misc-fixed's 5x8 in 8x8 cells,
  as a stand-in for the BIOS font that DOS uses.

Convert the result with `pnmtopng`. `--configure-only` runs the CMake files
and prints what they decided: the Lisp files in their order, the kit's C
sources and the ctil command. You can compare that output with a real
`cmake` configure.

## On MS-DOS

The window has two back ends behind `plat.h`. Both draw the same picture
with the same code (`draw.c`); a back end only shows the picture and
reads the input.

- `xwin.c` is X11's: a window of any size, the picture sent with
  XPutImage.
- `vga.c` is MS-DOS's, for a DJGPP program under a DPMI host (CWSDPMI or
  HDPMI32). It uses these:
  - The screen: VGA mode 13h, 320x200 in 256 colours.
  - The letters: the font the VGA BIOS already has, found with int 10h
    AX=1130h. BH=03h gives the 8x8 one; 8x16 (BH=06h) would leave only
    12 rows on a 200-line screen.
  - The input: the mouse through the int 33h driver, the keys through
    int 16h.

  The facts are in [DOSVGA] and are not checked yet.

A screen smaller than 760x520 gets the small UI. That is DOS's 320x200,
or an X11 window made that small: the choice follows the size, not the
system. The small UI has the same tabs and the same layout as the large
one, with smaller metrics:

- There is one font, 8x8, with no bold: the BIOS font as it is.
- Shadows are 1 dot wide and scroll bars 9 dots; margins are a few dots.
- The words beside the mode and Vulkan radio buttons are left to their
  tooltips.
- The Compiler Explorer's kit is an option menu, as the console is. The
  guest's assembly and the host's run the page's full width, one above
  the other.
- The Welcome tab puts the spacecraft beside the words, and the two
  folders under them.

The look is still Motif's. The palette holds these colours:

- The GUI's own colours, exactly.
- A 6x6x6 cube.
- Greys.

Any other colour (the spacecraft's shading) goes to the nearest entry,
through a table of 32768 cells, 5 bits a channel.

```sh
make dos        # gui.exe, with i586-pc-msdosdjgpp-gcc (`make dos DJGPP=...` for another)
```

`make dos` builds `gui.exe`, but it is not tested:

- There is no DJGPP compiler on the machine this was written on.
  `vga.c` was only checked for syntax, against stand-in headers.
- DOS has no `fork()`, so on DOS each command runs to its end with
  `spawnvp(P_WAIT)` (`spawn.c`). Its output goes to a file, and the log
  reads it when the command ends. A build runs one job at a time.
  Translate runs the same way. Stop has nothing to stop, because the
  window waits while a command runs.

## How a kit is built without CMake

The build's decisions stay in the build's own CMake files. The GUI runs those
files and does not copy any of them.

1. **The compiler.** `$CC`, or else `cc` from the `PATH`. Its `--version`
   gives the compiler ID (Clang, AppleClang or GNU) and the version that the
   CMake files test.
2. **Configure.** `cmk.c` reads the CMake language ([CMAKE]) and runs the
   top `CMakeLists.txt`. It starts with the cache that a first
   `cmake -S SRC -B OUT` would have, plus these settings:
   - `XSPE_MACHINE`
   - `XSPE_MODE`
   - `XSPE_VK_LIMITS` (`spec` by default)
   - `XSPE_WITH_FFMPEG=OFF`
   - `XSPE_ENABLE_TESTING=OFF`

   The files run as they do under CMake:
   - `src/files.cmake` picks the machine's areas and switches and writes
     `gen/build.lisp`.
   - `cmake/vklimits.cmake`, `hostcpu.cmake` and `hostgpu.cmake` write the
     build's Vulkan limits, the host CPU (`-march=native` and its cost
     model) and the GPU model into `<build>/gen`. `hostcpu.cmake` builds and
     runs its probe with `cc`.
   - `cmake/ps3.cmake` and the other font files fetch the stand-in fonts into
     the package cache (with `curl` or `fetch`).
   - `tools/ctil/CMakeLists.txt` and `cmake/kit.cmake` declare the targets
     and their custom commands.

   `execute_process` runs the commands those files call, and the log shows
   each one.
3. **Build.** `build.c` builds the target `kit` and what it depends on, as
   Ninja would. It handles these node types:
   - each C source of ctil and of the kit, compiled to an object with `cc`
     (with the `-MD` dependency lists, and with `ccache` when the CMake files
     find it);
   - ctil, linked;
   - the isel plan searches (`cmake/isplans.cmake`, run by this program as
     `cmake -P`);
   - `ctil --emit kit.c` over the machine's Lisp files;
   - the icon header, then the kit, linked.

   Up to `--jobs` commands run at once (by default, one for each CPU). A step
   is done again only when one of these changed: its command, an input's
   modification time, or a header in its dependency list. The stamps are in
   `<build>/gui/stamps`. A build with nothing changed starts no command.
4. **The kit.** `<build>/kit.<console>.<model>.<mode>`, named as
   `cmake/kit.cmake` names it (docs/run.md).

The program also stands in for the `cmake` binary: `CMAKE_COMMAND` is the
program itself. The build's own commands call `cmake -E env`, `-E copy`,
`-E make_directory` and the other `-E` commands, and `cmake -P` for the
plan searches and the icon.

### What still needs CMake

- **FFmpeg.** `cmake/ffmpeg.cmake` builds FFmpeg's decoders from
  `cpmfile.json`'s pins through CPM. That is a separate configure and build
  of another project, and the GUI leaves it out: it sets
  `XSPE_WITH_FFMPEG=OFF`. A kit from the GUI has no MP3, ATRAC, AAC, H.264
  or JPEG decoders. A game that needs one refuses that codec by name.
- **The tests.** ctest and `XSPE_ENABLE_TESTING` are CMake's.
- **The generators** (`-DXSPE_REGEN=ON`, the `*_gen` targets). The window
  sets only the options listed in step 2, and the other options of
  `CMakeLists.txt` keep their defaults; `--build` takes them with `-D`.

The GUI's CMake reader can do what the build's files do. It is not a full
CMake: if a file uses a command the reader does not have, the run stops with
that command's name and its place, and the reader must be extended. Only the
target types the kit uses are built: executables, OBJECT and STATIC
libraries, and custom commands and targets.

## Files

| File | What it is |
|---|---|
| `gui.c` | The window and its tabs, the editor, the input, the program's options, and the children (the build, the explorer's kit) |
| `plat.h` | What a back end gives the window: the screen, the events, the time |
| `xwin.c` | The X11 back end |
| `vga.c` | The MS-DOS back end: DJGPP, DPMI, VGA mode 13h, int 33h, int 16h |
| `spawn.c`, `spawn.h` | MS-DOS's way to run a command: `spawnvp` to its end, its output to a file |
| `voyager.c`, `voyager.h` | Voyager 1 in 3D, drawn by the CPU |
| `board.c`, `board.h` | The Kit manager's drawing of a machine's board |
| `asmhl.c`, `asmhl.h` | The highlighters: assembly (the Compiler Explorer) and Lisp (the Viewer) |
| `draw.c`, `draw.h`, `font.h` | Drawing into memory: Motif's shadows, frames, radio buttons and arrows, the letters, the small mode, the VGA palette, PPM |
| `mach.c`, `mach.h` | The consoles and their components, read from the tree; the board's parts; the kit's name |
| `cmk.c`, `cmk.h` | The CMake reader and `-P`/`-E` ([CMAKE]); SHA-512 for `file(SHA512)` ([FIPS180]) |
| `rx.c`, `rx.h` | CMake's regular expressions, with CMake's matching: the first alternative that matches wins, not the longest as in POSIX |
| `tests/` | `make check`: `regex.cmake` run by the GUI against `regex.txt`, which is what cmake 3.31.12 prints |
| `build.c`, `build.h` | The configure, the build graph and its jobs |
| `modules/` | The one CMake module the build includes (`CheckCCompilerFlag`), written for the reader |
| `fontgen.c` | Makes `font.h` from the misc-fixed PCF files |
| `Makefile` | POSIX make |

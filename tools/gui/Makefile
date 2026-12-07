# SPDX-License-Identifier: GPL-3.0-or-later
# tools/gui: xspe's kit builder (README.md). POSIX make and the system's cc; X11 from its usual places.
#   make            the program, ./gui
#   make check      the tests (tests/: the regular expressions against cmake 3.31.12's answers)
#   make fonts      font.h again from the misc-fixed PCF files (fontgen.c says which)
#   make dos        gui.exe, the program for MS-DOS under a DPMI host, with DJGPP's cross compiler (vga.c)
CC = cc
CFLAGS = -std=c99 -O2 -g -Wall -Wextra -Wno-unused-parameter
X11INC = -I/usr/local/include -I/usr/X11R6/include -I/opt/X11/include
X11LIB = -L/usr/local/lib -L/usr/X11R6/lib -L/opt/X11/lib -lX11
OBJS = gui.o build.o cmk.o draw.o mach.o rx.o voyager.o asmhl.o board.o sexp.o lgraph.o isa.o xwin.o
SRCS = gui.c build.c cmk.c draw.c mach.c rx.c voyager.c asmhl.c board.c sexp.c lgraph.c isa.c
DOSSRCS = $(SRCS) vga.c spawn.c
DJGPP = i586-pc-msdosdjgpp-gcc
FONTDIR = /usr/local/share/fonts/misc

all: gui

gui: $(OBJS)
	$(CC) $(CFLAGS) -o gui $(OBJS) $(X11LIB) -lm

gui.o: gui.c port.h build.h cmk.h draw.h mach.h asmhl.h voyager.h plat.h board.h sexp.h lgraph.h isa.h
	$(CC) $(CFLAGS) -DGUI_SRC=\"`cd ../.. && pwd`\" -c gui.c
build.o: build.c port.h build.h cmk.h mach.h
	$(CC) $(CFLAGS) -DGUI_SRC=\"`cd ../.. && pwd`\" -c build.c
cmk.o: cmk.c port.h cmk.h rx.h
	$(CC) $(CFLAGS) -c cmk.c
draw.o: draw.c port.h draw.h font.h
	$(CC) $(CFLAGS) -c draw.c
rx.o: rx.c port.h rx.h
	$(CC) $(CFLAGS) -c rx.c
voyager.o: voyager.c port.h voyager.h draw.h
	$(CC) $(CFLAGS) -c voyager.c
asmhl.o: asmhl.c port.h asmhl.h
	$(CC) $(CFLAGS) -c asmhl.c
mach.o: mach.c port.h mach.h cmk.h
	$(CC) $(CFLAGS) -c mach.c
board.o: board.c port.h board.h draw.h mach.h
	$(CC) $(CFLAGS) -c board.c
sexp.o: sexp.c port.h sexp.h cmk.h
	$(CC) $(CFLAGS) -c sexp.c
isa.o: isa.c port.h isa.h sexp.h cmk.h
	$(CC) $(CFLAGS) -c isa.c
lgraph.o: lgraph.c port.h lgraph.h sexp.h draw.h cmk.h
	$(CC) $(CFLAGS) -c lgraph.c
xwin.o: xwin.c port.h plat.h draw.h
	$(CC) $(CFLAGS) $(X11INC) -c xwin.c

dos: gui.exe

gui.exe: $(DOSSRCS) spawn.h port.h plat.h build.h cmk.h draw.h font.h mach.h asmhl.h voyager.h rx.h board.h sexp.h lgraph.h isa.h
	$(DJGPP) $(CFLAGS) -march=i486 -o gui.exe $(DOSSRCS) -lm

fontgen: fontgen.c
	$(CC) $(CFLAGS) -o fontgen fontgen.c

fonts: fontgen
	gzip -dc $(FONTDIR)/7x13B-ISO8859-1.pcf.gz > fontgen.b.pcf
	gzip -dc $(FONTDIR)/6x13-ISO8859-1.pcf.gz > fontgen.r.pcf
	gzip -dc $(FONTDIR)/5x8-ISO8859-1.pcf.gz > fontgen.s.pcf
	./fontgen bold fontgen.b.pcf regular fontgen.r.pcf small fontgen.s.pcf > font.h
	rm -f fontgen.b.pcf fontgen.r.pcf fontgen.s.pcf

check: gui
	./gui -P tests/regex.cmake 2>&1 | diff - tests/regex.txt && echo 'regex: the same as cmake'
	@for m in nx ps3 n64; do \
		./gui --options $$m --out $${TMPDIR:-/tmp}/gui-check-$$m 2>/dev/null | sh tests/options/strip.sh | \
			diff tests/options/$$m.lh - || exit 1; \
	done; echo 'options: the same as cmake -LH for nx, ps3 and n64'

clean:
	rm -f gui gui.exe fontgen $(OBJS)

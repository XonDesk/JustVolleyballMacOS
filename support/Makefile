CC = x86_64-w64-mingw32-gcc
CFLAGS = -O2 -Wall -municode -mwindows

steamwebhelper.exe: steamwebhelper-wrapper.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f steamwebhelper.exe

.PHONY: clean

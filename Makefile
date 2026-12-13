CC      = clang
CFLAGS ?= -O2 -Wall -Wno-four-char-constants

build/virtual-display: src/virtual-display.m
	mkdir -p build
	$(CC) -fobjc-arc $(CFLAGS) -o $@ $< -framework Foundation -framework CoreGraphics -framework IOKit

clean:
	rm -rf build

.PHONY: clean

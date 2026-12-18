PREFIX  = riscv64-unknown-elf-
ARCH    = -march=rv32i -mabi=ilp32
PYTHON  = $(abspath ../.venv/bin/python)

PROG   ?= main
BUILD   = build/$(PROG)

.PHONY: build compile assemble link image clean help run

build:      image
compile:    $(BUILD)/prog.o
assemble:   $(BUILD)/start.o
link:       $(BUILD)/prog.elf
image:      $(BUILD)/prog.hex

$(BUILD)/prog.o: $(PROG).c
	mkdir -p $(BUILD)
	$(PREFIX)gcc $(ARCH) -O2 -c $(PROG).c -o $(BUILD)/prog.o

$(BUILD)/start.o: start.S
	mkdir -p $(BUILD)
	$(PREFIX)as $(ARCH) start.S -o $(BUILD)/start.o

$(BUILD)/prog.elf: $(BUILD)/start.o $(BUILD)/prog.o link.ld
	$(PREFIX)gcc $(ARCH) -nostdlib -Wl,--build-id=none -T link.ld $(BUILD)/start.o $(BUILD)/prog.o -lc -lgcc -o $(BUILD)/prog.elf

$(BUILD)/prog.hex: $(BUILD)/prog.elf
	$(PREFIX)objcopy -O verilog $(BUILD)/prog.elf $(BUILD)/prog.hex

clean:
	rm -rf build

run: build
	$(PYTHON) run.py $(BUILD)/prog.hex

help:
	@echo "make <target> [PROG=name]   name.c -> build/name/, default PROG=main"
	@echo "  build     all steps below (default)"
	@echo "  compile   name.c  -> prog.o"
	@echo "  assemble  start.S -> start.o"
	@echo "  link      *.o     -> prog.elf"
	@echo "  image     .elf    -> prog.hex"
	@echo "  run       build, then run on the core"
	@echo "  clean     remove build/ (all programs)"

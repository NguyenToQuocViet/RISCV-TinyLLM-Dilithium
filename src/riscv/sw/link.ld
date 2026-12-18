/*-----------------------------------------------------------------------------
 * File        : link.ld
 * Description : SW layout. .boot first at 0x0 (reset PC), code in ROM;
 *               every data section in RAM from 0x1_0000 (the data port
 *               serves the data region only); .bss bounds for start.S.
 * Author      : Viet Nguyen To Quoc
 * Date        : 2026-12-18
 *---------------------------------------------------------------------------*/

ENTRY(_start)                   /*ELF note + gc root, core itself starts at PC = 0*/

/*harvard: CODE = instr port, DATA = data port*/
MEMORY {
    CODE (rx) : ORIGIN = 0x00000000, LENGTH = 0x00010000
    DATA (rw) : ORIGIN = 0x00010000, LENGTH = 0x0000FFF0   /*end = STACK_TOP (start.S)*/
}

SECTIONS {
    .text : {
        KEEP(*(.boot))          /*must be first (address 0), never gc*/
        *(.text*)
    } > CODE

    /*rodata is read by lw -> must be in DATA*/
    .data : {
        *(.rodata*)
        *(.srodata*)
        *(.data*)
        *(.sdata*)
    } > DATA

    /*no bytes in hex, start.S clears [start, end) by sw -> align 4*/
    .bss : {
        . = ALIGN(4);
        __bss_start = .;
        *(.sbss*)
        *(.bss*)
        . = ALIGN(4);
        __bss_end = .;
    } > DATA
}

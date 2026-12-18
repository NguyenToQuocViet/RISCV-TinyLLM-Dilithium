/*-----------------------------------------------------------------------------
 * File        : link.ld
 * Description : SW layout. .boot first at 0x0 (reset PC), code in ROM;
 *               every data section in RAM from 0x1_0000 (the data port
 *               serves the data region only); .bss bounds for start.S.
 * Author      : Viet Nguyen To Quoc
 * Date        : 2026-12-18
 *---------------------------------------------------------------------------*/

ENTRY(_start)

SECTIONS {
    . = 0x0;
    .text : {
        *(.boot)
        *(.text*)
    }

    . = 0x00010000;
    .data : {
        *(.rodata*)
        *(.srodata*)
        *(.data*)
        *(.sdata*)
    }

    .bss : {
        . = ALIGN(4);
        __bss_start = .;
        *(.sbss*)
        *(.bss*)
        . = ALIGN(4);
        __bss_end = .;
    }
}

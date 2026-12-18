#------------------------------------------------------------------------------
# File        : start.S
# Description : SW start code: set sp, clear .bss, call main, store the return
#               value to TEST_STATUS (1 pass, 2 fail), then 8 NOPs and a
#               self-loop (core-verification section 6 padding rule).
# Author      : Viet Nguyen To Quoc
# Date        : 2026-12-18
#------------------------------------------------------------------------------

    .equ    TEST_STATUS, 0x0001FFFC
    .equ    STACK_TOP,   0x0001FFF0

    .section .boot, "ax"        #a = allocatable x = executable
    .globl _start
_start:
    li      sp, STACK_TOP       #set up stack pointer

    #clean up bss (sw)
    la      t0, __bss_start
    la      t1, __bss_end
BSS_LOOP:
    bgeu    t0, t1, BSS_EXIT
    sw      zero, 0(t0)
    addi    t0, t0, 4
    j       BSS_LOOP
BSS_EXIT:
    #execute main
    call    main
    li      t3, TEST_STATUS     #after call: t3 is caller-saved
    sw      a0, 0(t3)

    #for safety (illegal instruction trap), 3 in EX, ID, IF + 3 in Fetch Buffer
    .rept   8
    nop
    .endr

END_LOOP:
    j       END_LOOP

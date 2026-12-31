; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
screen_byte_buffered = $82
screen_full = $84
screen_paged = $88

.segment "CODE"
rom_gate kernal_screen_mode, kernal_screen_mode_rom, 12

kernal_screen:
    ldx screen_width
    ldy screen_height
    rts

.segment "BANNEX"
rom_gate screen84_enter_gate, screen84_enter, 11
kernal_screen_mode_rom:
    bcs @get
    cmp #$80
    beq @graphics
    cmp #screen_paged
    beq @graphics
    cmp #screen_full
    beq screen84_enter_gate
    cmp #12
    bcs @unsupported
    jsr console_screen_rom
    clc
    rts
@graphics:
    jmp console_graphics_rom
@get:
    lda screen_mode
    ldx screen_width
    ldy screen_height
    clc
@unsupported:
    rts

.segment "CODE"
kernal_plot:
    bcs @get
    cpx screen_height
    bcs @done
    cpy screen_width
    bcs @done
    stx screen_row
    sty screen_column
    rts
@get:
    ldx screen_row
    ldy screen_column
@done:
    rts

kernal_iobase:
    ldx #0
    ldy #$9f
    rts

.segment "SCREEN_MODE_JUMP"
    jmp native_screen_mode

.segment "SCREEN_JUMPS"
    jmp screen_or_irq816
    jmp native_plot
    jmp kernal_iobase

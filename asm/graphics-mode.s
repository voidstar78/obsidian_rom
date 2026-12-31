; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
; Enter the public 320x240, 8bpp bitmap at VRAM $00000.
.segment "BANNEX"
rom_gate graphics_enter_paged, screen88_enter, 6
console_graphics_rom:
    pha
    ; Layer 1 uses the graphics-mode text color over transparent blanks.
    lda #14
    sta console_attribute
    lda #3
    jsr graphics_screen_gate
    pla
    sta screen_mode
    cmp #screen_paged
    beq graphics_enter_paged
    stz $9f25
    lda #7
    sta $9f2d
    stz $9f2e
    stz $9f2f
    stz $9f30
    stz $9f31
    stz $9f32
    stz $9f33
    lda #1
    jsr graphics_fill_bitmap
    lda console_signal
    ora #$30
    sta $9f29
    clc
    rts

; Fill the entire 320x240 bitmap with palette index A.
graphics_fill_bitmap:
    stz $9f25
    stz $9f20
    stz $9f21
    ldx #$10
    stx $9f22
    ldx #0
    ldy #0
@clear:
    sta $9f23
    iny
    bne @clear
    dex
    bne @clear
    ldx #$2c
@clear_high:
    sta $9f23
    iny
    bne @clear_high
    dex
    bne @clear_high
    rts

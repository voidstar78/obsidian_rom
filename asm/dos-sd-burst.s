; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
rom_gate dos_sd_burst, dos_sd_burst_rom, 12

.segment "BANNEX"
sd_burst_option_count = 4

; Device-8 U0>B takes one option byte. Accept either a binary value
; or its ASCII digit form. sd.s consumes the resulting flags.
dos_sd_burst_rom:
    lda load_name_length
    cmp #5
    bne @invalid
    ldy #0
@prefix:
    jsr load_name_byte_rom
    cmp @name,y
    bne @invalid
    iny
    cpy #4
    bne @prefix
    jsr load_name_byte_rom
    cmp #sd_burst_option_count
    bcc @store
    sec
    sbc #'0'
    cmp #sd_burst_option_count
    bcs @invalid
@store:
    sta sd_burst_flags
    clc
    rts
@invalid:
    lda #4
    sec
    rts
@name: .byte "U0>B"

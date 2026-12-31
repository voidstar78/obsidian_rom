; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"
rom_gate help_panel, help_interactive, 5
help_overlay:
    jsr file_call_video_end
    bcs @done
    jmp help_panel
@done:
    rts

; The hidden report starts one cell to the left of its visible copy.
; Its sixteenth offset therefore places all values in screen column 18.
help_info_value_offset = 16
.macro help_info_label label
    .byte label
    .repeat help_info_value_offset-.strlen(label)
        .byte ' '
    .endrepeat
.endmacro

.segment "HELP_ROM"
rom_gate help_ym, system_ym_rom, 12
rom_gate help_read_firmware, system_i2c_read, 0
rom_gate help_expansion_cards, help_uart_report, 6

help_system_report:
    ldx #help_heading-system_text
    jsr system_print
    inc screen_row                 ; Hidden report row is already blank.
    ldx #help_cpu_label-system_text
    jsr system_print
    jsr help_status_cpu
    ldx #help_c02-system_text
    cmp #0
    beq :+
    ldx #help_c816-system_text
:
    jsr system_print

    ldx #help_fm_label-system_text
    jsr system_print
    jsr help_ym
    ldx #help_ym_unknown-system_text
    cmp #1
    bne :+
    ldx #help_ym2151-system_text
    bra @sound
:
    cmp #2
    bne @sound
    ldx #help_ym2164-system_text
@sound:
    jsr system_print

    ldx #help_ram_label-system_text
    jsr system_print
    jsr help_status_ram
    jsr help_number
    ldx #help_kib-system_text
    jsr system_print
    ldx #help_loram_label-system_text
    jsr system_print
    jsr help_capacity
    jsr help_number
    ldx #help_bytes-system_text
    jsr system_print
    jsr help_smc_version

    ldx #help_vera_label-system_text
    jsr system_print
    php
    sei
    lda $9f25
    pha
    and #1
    ora #$7e
    sta $9f25
    ldx $9f2a
    ldy $9f2b
    lda $9f2c
    sta system_limit
    lda $9f29
    sta system_register
    pla
    sta $9f25
    plp
    lda system_register
    cmp #$56
    bne @unknown_vera
    txa
    jsr help_version_part
    tya
    jsr help_version_part
    lda system_limit
    jsr help_version_end
    jmp help_expansion_cards
@unknown_vera:
    jsr help_version_unknown
    jmp help_expansion_cards

help_smc_version:
    ldx #help_smc_label-system_text
    jsr system_print
    ; Read all bytes before printing, in case a register does not respond.
    ldx #$30
@read:
    txa
    tay
    phx
    lda #$84
    jsr help_read_firmware
    plx
    bcs help_version_unknown
    sta system_limit-$30,x
    inx
    cpx #$33
    bne @read
    lda system_limit
    jsr help_version_part
    lda system_limit+1
    jsr help_version_part
    lda system_limit+2
help_version_end:
    jsr help_version_number
    lda #13
    jsr help_putc
    clc
    rts

help_version_unknown:
    ldx #help_unknown-system_text
    jmp system_print

help_version_part:
    jsr help_version_number
    lda #'.'
    jmp help_putc
help_version_number:
    phy
    sta num_value
    stz num_value+1
    jsr help_number
    ply
    rts

system_print:
    lda system_text,x
    beq @done
    jsr help_putc
    inx
    bra system_print
@done:
    clc
    rts

system_text:
help_heading:
    .byte "X16 SANCTUM BASIC V", SANCTUM_BASIC_VERSION, 13
    .byte "OBSIDIAN ROM VER R", OBSIDIAN_ROM_REVISION, 13, 0
help_cpu_label: help_info_label "CPU:"
    .byte 0
help_c02: .byte "65C02",13,0
help_c816: .byte "65C816",13,0
help_fm_label: help_info_label "FM:"
    .byte 0
help_ym2151: .byte "YM2151",13,0
help_ym2164: .byte "YM2164",13,0
help_ym_unknown: .byte "YM UNKNOWN",13,0
help_ram_label: help_info_label "BANKED RAM:"
    .byte 0
help_loram_label: help_info_label "LORAM:"
    .byte 0
help_kib: .byte " KB",13,0
help_bytes: .byte " BYTES",13,0
help_smc_label: help_info_label "SMC:"
    .byte 0
help_vera_label: help_info_label "VERA:"
    .byte 0
help_unknown: .byte "UNKNOWN",13,0
.assert *-system_text <= 256, error, "HELP text table exceeds index"

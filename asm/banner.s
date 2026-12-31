; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; User-supplied Sanctum logo and independent startup display.
.define SANCTUM_BASIC_VERSION "0.2"
sanctum_release = 50
.define OBSIDIAN_ROM_REVISION .sprintf("%d", sanctum_release)
banner_logo_width = 8
banner_logo_height = 8

.segment "CODE"
rom_gate basic_banner, sanctum_banner, 12

.segment "BANNEX"
rom_gate banner_putc, basic_print_character, 0
rom_gate banner_print_text_byte, console_putc, 0
rom_gate banner_print_unsigned, num_print_unsigned, 0

sanctum_banner:
    jsr input_spaces_gate
    cmp #1
    bcc :+
    rts
:
    lda console_attribute
    pha
    jsr screen_clear_gate
    ldx #0
@logo:
    lda sanctum_g1_petscii,x
    cmp #13
    bne @emit
    lda #' '
    jsr banner_putc
    lda #13
@emit:
    jsr banner_putc
    inx
    cpx #sanctum_g1_length
    bne @logo
    pla
    sta console_attribute
    ldy #1
    jsr banner_position
    ldx #banner_title-banner_text
    jsr banner_print
    ; A full title row is independent of the next banner row.
    stz editor_links+1

    ldy #3
    jsr banner_position
    jsr system_ram_kib_rom
    jsr banner_print_unsigned
    ldx #banner_ram_short-banner_text
    lda basic_mem_banks
    cmp #64
    bne :+
    ldx #banner_ram-banner_text
:
    jsr banner_print
    ldx #banner_rev-banner_text
    jsr banner_print

    ldy #5
    jsr banner_position
    jsr system_loram_capacity_rom
    jsr banner_print_unsigned
    ldx #banner_free-banner_text
    jsr banner_print
    lda #banner_logo_height
    sta screen_row
    stz screen_column
    clc
@done:
    rts

banner_position:
    sty screen_row
    lda #banner_logo_width
    sta screen_column
    rts

banner_print:
    lda banner_text,x
    beq @done
    jsr banner_print_text_byte
    inx
    bra banner_print
@done:
    rts

banner_text:
banner_title: .asciiz "**** X16 SANCTUM BASIC V", SANCTUM_BASIC_VERSION, " ****"
banner_title_end:
banner_ram: .asciiz "KB RAM"
banner_ram_short: .asciiz " KB"
banner_rev: .asciiz " - OBSIDIAN ROM VER R", OBSIDIAN_ROM_REVISION
banner_rev_end:
; Stored build-family marker immediately after the printed revision.
obsidian_marker: .byte "O"
banner_free: .asciiz " LORAM BYTES FREE"
banner_text_end:

.assert banner_logo_width + (banner_title_end-banner_title-1) <= 40, error, "Banner title exceeds 40 columns"
.assert banner_logo_width + 3+6+(banner_rev_end-banner_rev-1) <= 40, error, "Banner RAM row exceeds 40 columns"
.assert banner_text_end-banner_text <= 256, error, "Banner text table exceeds index"

.include "Sanctum-G1-PETSCII.inc"

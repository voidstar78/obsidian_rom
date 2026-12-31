; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
rom_gate print_chr_item, print_chr_item_rom, 4

basic_print_items:
    jsr basic_spaces
    cmp #0
    jeq @newline
@item:
    cmp #','
    jeq @comma
    cmp #';'
    jeq @separator
    cmp #34
    beq @string
    cmp #'C'
    bne @general
    jsr print_chr_item
    bcc @character
    cpy #0
    jne @bad
@general:
    jsr basic_string_expression_check
    bcs @number
    jsr basic_string_print
    jcs @bad
    bra @end_string
@character:
    jsr basic_print_character
    bra @end_string
@number:
    phx
    jsr print_mbf_gate
    bcs @legacy
    pla
    ldy #0
@mbf_byte:
    lda md_buffer,y
    beq @number_done
    jsr basic_print_character
    iny
    bra @mbf_byte
@legacy:
    plx
    lda num_error
    cmp #error_overflow
    beq @bad
    cmp #error_division_by_zero
    beq @bad
    jsr video_expression
    bcs @bad
    phx
    jsr num_print
    plx
@number_done:
    bit seq_emitting
    bmi :+
    bvs @end_item
:
    lda #' '
    jsr basic_print_character
    bra @end_item
@string:
    inx
@string_byte:
    lda basic_line,x
    beq @bad
    cmp #34
    beq @closing
    jsr basic_print_character
    inx
    bra @string_byte
@closing:
    inx
@end_string:
    jsr basic_spaces
    cmp #'+'
    bne @delimiter
    inx
    jsr basic_string_print
    bcc @end_string
    bra @bad
@end_item:
    jsr basic_spaces
@delimiter:
    cmp #0
    beq @newline
    cmp #','
    beq @comma
    cmp #';'
    jne @item                 ; Adjacent PRINT operands imply no separator.
@separator:
    inx
    jsr basic_spaces
    cmp #0
    jne @item
    clc
    rts
@comma:
    jsr basic_print_zone
    bra @separator
@newline:
    lda #13
    jsr basic_print_character
    clc
    rts
@bad:
    sec
    rts

; Move to the next ten-column print zone or the start of a new row.
basic_print_zone:
    lda screen_column
@modulo:
    cmp #10
    bcc @distance
    sbc #10
    bra @modulo
@distance:
    sta print_zone_offset
    lda #10
    sec
    sbc print_zone_offset
    sta print_zone_offset
    clc
    adc screen_column
    cmp screen_width
    bcs @row
@space:
    lda #' '
    jsr console_putc
    dec print_zone_offset
    bne @space
    rts
@row:
    jmp console_end_statement

print_zone_offset = console_state+$21


; Keep ordinary output and file bytes on the short paths.
basic_print_character:
    bit seq_emitting
    bvs @plain
    bit console_verbatim
    bmi @literal
    bit #$60
    jeq console_control
@plain:
    jmp console_putc
@literal:
    stz console_verbatim
    jmp console_put_glyph_raw

.segment "BANNEX"

console_control_rom:
    cmp #11
    bne :+
    phx
    phy
    jsr keymap_swap
    ply
    plx
    rts
:
    cmp #$80
    beq @verbatim
    cmp #13
    jeq control_return
    cmp #$93
    beq @clear
    cmp #$0e
    beq @lower
    cmp #$8e
    beq @upper
    cmp #$0f
    beq @iso
    cmp #$8f
    beq @petscii
    phx
    ldx #15
@color:
    cmp basic_print_colors,x
    beq @set
    dex
    bpl @color
    plx
    rts
@set:
    lda console_attribute
    and #$f0
    sta console_attribute
    txa
    ora console_attribute
    sta console_attribute
    plx
    rts
@verbatim:
    sta console_verbatim
    rts
@lower:
    lda #1
    bra @font
@upper:
    lda #0
@font:
    phx
    phy
    jsr control_font
    ply
    plx
    rts
@petscii:
    lda #0
    bra @encoding
@iso:
    lda #2
@encoding:
    cmp console_face
    beq @same
    jsr @font
    bra @clear
@clear:
    phx
    phy
    jsr control_clear
    ply
    plx
@same:
    rts

basic_print_colors:
    .byte $90,$05,$1c,$9f,$9c,$1e,$1f,$9e,$81,$95,$96,$97,$98,$99,$9a,$9b


.segment "BASIC_CORE"
rom_gate print_chr_value, string_numeric_value, 0

; Emit a standalone CHR$ item directly after evaluating its normal
; argument. Unmatched C names remain ordinary expressions.
print_chr_item_rom:
    jsr string_numeric_keyword
    bcs @unmatched
    stz num_depth
    jsr print_chr_value
    bcs @bad
    lda num_wide
    ora num_value+1
    bne @range
    lda num_value
    clc
    rts
@range:
    lda #error_illegal_quantity
    sta num_error
@bad:
    ldy #1
    sec
    rts
@unmatched:
    ldy #0
    sec
    rts

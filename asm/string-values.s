; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"
rom_gate string_function_join, string_function_join_rom, 12
rom_gate val_copy_operand, val_copy_operand_rom, 12

.segment "BANNEX"
rom_gate string_parse_function_operand, string_function_operand, 4
rom_gate string_capture_operand, string_save_operand, 4
rom_gate string_join_operands, string_concat, 0

string_function_join_rom:
    jsr string_capture_operand
    bcs @done
    jsr string_join_operands
    bcs @done
    lda string_source
    sta string_pointer
    lda string_source+1
    sta string_pointer+1
    lda string_source_bank
    sta string_payload_bank
    lda string_first_length
@done:
    rts

; Copy the string view to system RAM and remove PETSCII spaces.
; A returns the cleaned length, X remains the end of the operand.
val_copy_operand_rom:
    jsr string_parse_function_operand
    bcs @done
    sta decimal_end
    phx
    lda $00
    pha
    lda string_payload_bank
    sta $00
    ldx #0
    ldy #0
@copy:
    cpy decimal_end
    beq @parse
    lda (string_pointer),y
    iny
    cmp #' '
    beq @copy
    sta val_buffer,x
    inx
    bra @copy
@parse:
    pla
    sta $00
    txa
    plx
    clc
@done:
    rts


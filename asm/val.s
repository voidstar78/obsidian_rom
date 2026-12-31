; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"

val_negative = $b63a
val_exponent_negative = $b63b
val_exponent = $b63c
val_exponent_digit = $b63d
; VAL, RENUMBER, SAVE chain snapshots and EDIT filenames use this page
; in separate operations.
val_buffer = $ae00
statement_string_buffer = $b500  ; system RAM bank 0


string_val:
    jsr val_copy_operand
    bcs @done
    phx
    jsr val_parse_legacy
    plx
    clc
@done:
    rts

val_parse_legacy:
    sta decimal_end
    lda #<val_buffer
    sta decimal_pointer
    lda #>val_buffer
    sta decimal_pointer+1
    ldx #0
    stz val_negative
    jsr num_decimal_byte_rom
@sign:
    cmp #'-'
    bne @plus
    inc val_negative
    bra @skip_sign
@plus:
    cmp #'+'
    bne @decimal
@skip_sign:
    inx
@decimal:
    jsr num_decimal_byte_rom
    cmp #'$'
    beq @hex
    cmp #'%'
    beq @binary
    jsr num_decimal_rom
    bcs @restore
    jsr val_scale_exponent
    bra @signed
@hex:
    lda #4
    bra @radix
@binary:
    lda #1
@radix:
    jsr extension_call_num_radix
    bcc @signed
    stz num_value
    stz num_value+1
    bra @restore
@signed:
    lda val_negative
    beq @restore
    jsr extension_call_num_negate_value
@restore:
    clc
    rts

val_scale_exponent:
    jsr num_decimal_byte_rom
    and #$df
    cmp #'E'
    bne @done
    stz val_exponent
    stz val_exponent_negative
    inx
    jsr num_decimal_byte_rom
    cmp #'-'
    bne @plus
    inc val_exponent_negative
    bra @skip_sign
@plus:
    cmp #'+'
    bne @digit
@skip_sign:
    inx
@digit:
    jsr num_decimal_byte_rom
    sec
    sbc #'0'
    cmp #10
    bcs @scale
    sta val_exponent_digit
    lda val_exponent
    asl a
    asl a
    adc val_exponent
    asl a
    adc val_exponent_digit
    cmp #16
    bcc @store
    lda #16
@store:
    sta val_exponent
    inx
    bra @digit
@scale:
    lda val_exponent
    beq @done
@next:
    lda num_fraction
    sta num_left_fraction
    lda num_fraction+1
    sta num_left_fraction+1
    lda num_value
    sta num_left
    lda num_value+1
    sta num_left+1
    stz num_fraction
    stz num_fraction+1
    stz num_value+1
    lda #10
    sta num_value
    lda val_exponent_negative
    beq @multiply
    jsr extension_call_math_divide
    bra @remaining
@multiply:
    jsr math_multiply_keyword_rom
@remaining:
    dec val_exponent
    bne @next
@done:
    rts

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
num_print:
    lda num_wide
    bmi @negative
    lda #' '
    jsr console_putc
    bra @unsigned
@negative:
    lda #'-'
    jsr console_putc
    jsr wide_negate
@unsigned:
    jsr wide_print_unsigned
    lda num_fraction
    ora num_fraction+1
    beq @done
    lda #'.'
    jsr console_putc
    lda #5
    sta math_format_count
@fraction:
    stz num_value
    asl num_fraction
    rol num_fraction+1
    rol num_value
    lda num_fraction
    sta num_twice
    lda num_fraction+1
    sta num_twice+1
    lda num_value
    sta num_sign
    asl num_fraction
    rol num_fraction+1
    rol num_value
    asl num_fraction
    rol num_fraction+1
    rol num_value
    clc
    lda num_fraction
    adc num_twice
    sta num_fraction
    lda num_fraction+1
    adc num_twice+1
    sta num_fraction+1
    lda num_value
    adc num_sign
    ora #'0'
    jsr console_putc
    lda num_fraction
    ora num_fraction+1
    beq @done
    dec math_format_count
    bne @fraction
@done:
    rts

.segment "CODE"
num_print_unsigned:
    stz num_started
    ldy #0
@place:
    stz num_digit
@subtract:
    sec
    lda num_value
    sbc num_print_low,y
    tax
    lda num_value+1
    sbc num_print_high,y
    bcc @digit
    sta num_value+1
    stx num_value
    inc num_digit
    bra @subtract
@digit:
    lda num_digit
    bne @emit
    lda num_started
    bne @zero
    cpy #4
    bne @next
@zero:
    lda #0
@emit:
    inc num_started
    ora #'0'
    jsr console_putc
@next:
    iny
    cpy #5
    bne @place
    rts

num_print_low: .byte <10000, <1000, <100, <10, 1
num_print_high: .byte >10000, >1000, >100, >10, 0

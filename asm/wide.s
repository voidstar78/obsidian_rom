; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

num_wide = $bf44
num_left_wide = $bf45
wide_twice = $bf46
wide_shift = $bf47
wide_product = $bf49
wide_multiplier = $bf4c

; Adapt routines and literal encodings that still return signed Q16.16.
.segment "BASIC_CORE"
wide_function_keyword_rom:
    cpy #math_sqr_offset
    beq @packed
    cpy #math_sin_offset
    beq @packed
    cpy #math_cos_offset
    beq @packed
    cpy #math_atn_offset
    beq @packed
    cpy #math_tan_offset
    beq @packed
    cpy #math_log_offset
    beq @packed
    cpy #math_exp_offset
    beq @packed
    jsr math_call_function
    jmp keyword_call_wide_narrow
@packed:
    jmp dp_math_from_legacy
.segment "CODE"
wide_narrow:
    php
    lda #0
    bit num_value+1
    bpl :+
    dec a
:
    sta num_wide
    plp
    rts

.segment "BASIC_CORE"
wide_negate_keyword_rom:
    jsr keyword_call_num_negate_value
    lda num_fraction
    ora num_fraction+1
    ora num_value
    ora num_value+1
    bne @complement
    sec
    lda #0
    sbc num_wide
    bra @save
@complement:
    lda num_wide
    eor #$ff
@save:
    sta num_wide
    clc
    rts

.segment "CODE"
.segment "BASIC_CORE"
wide_decimal_digit_rom:
    asl num_value
    rol num_value+1
    rol num_wide
    lda num_value
    sta num_twice
    lda num_value+1
    sta num_twice+1
    lda num_wide
    sta wide_twice
    ldy #2
@shift:
    asl num_value
    rol num_value+1
    rol num_wide
    dey
    bne @shift
    clc
    lda num_value
    adc num_twice
    sta num_value
    lda num_value+1
    adc num_twice+1
    sta num_value+1
    lda num_wide
    adc wide_twice
    sta num_wide
    clc
    lda num_value
    adc num_digit
    sta num_value
    bcc @done
    inc num_value+1
    bne @done
    inc num_wide
@done:
    rts

; Integer products keep the third, signed integer byte. The existing
; fractional kernel accepts narrow operands and already computes a
; full-width magnitude, including the new output byte.
.segment "BASIC_CORE"
wide_multiply_ext_rom:
    lda num_fraction
    ora num_fraction+1
    ora num_left_fraction
    ora num_left_fraction+1
    bne @fraction
    lda num_value
    sta wide_multiplier
    lda num_value+1
    sta wide_multiplier+1
    lda num_wide
    sta wide_multiplier+2
    stz num_value
    stz num_value+1
    stz num_wide
@bit:
    lda wide_multiplier
    ora wide_multiplier+1
    ora wide_multiplier+2
    beq @done
    lsr wide_multiplier+2
    ror wide_multiplier+1
    ror wide_multiplier
    bcc @advance
    clc
    lda num_value
    adc num_left
    sta num_value
    lda num_value+1
    adc num_left+1
    sta num_value+1
    lda num_wide
    adc num_left_wide
    sta num_wide
@advance:
    asl num_left
    rol num_left+1
    rol num_left_wide
    bra @bit
@done:
    clc
    rts
@fraction:
    ; A pure unsigned fraction scaled by an unsigned integer byte needs
    ; only a 24-bit product. In Q16.16 all product bits are retained.
    lda num_fraction
    ora num_fraction+1
    ora num_value+1
    ora num_wide
    ora num_left
    ora num_left+1
    ora num_left_wide
    beq wide_scale_fraction_byte
    jsr extension_call_wide_require_narrow
    bcs @done_error
    jsr math_multiply_fractional_keyword_rom
    lda math_product+6
    sta num_wide
    bit math_sign
    bpl @done
    ; The low four bytes have already been negated by math_signed_result.
    jmp extension_call_wide_negate_high
@done_error:
    rts

wide_scale_fraction_byte:
    lda num_value
    sta wide_multiplier
    stz num_fraction
    stz num_fraction+1
    stz num_value
@bit:
    lsr wide_multiplier
    bcc @next
    clc
    lda num_fraction
    adc num_left_fraction
    sta num_fraction
    lda num_fraction+1
    adc num_left_fraction+1
    sta num_fraction+1
    lda num_value
    adc num_left_wide
    sta num_value
@next:
    lda wide_multiplier
    beq @done
    asl num_left_fraction
    rol num_left_fraction+1
    rol num_left_wide
    bra @bit
@done:
    clc
    rts

.segment "BASIC_CORE"
wide_negate_high_rom:
    lda num_value
    ora num_value+1
    ora num_fraction
    ora num_fraction+1
    bne @complement
    lda #0
    sec
    sbc num_wide
    bra @save
@complement:
    lda num_wide
    eor #$ff
@save:
    sta num_wide
    clc
    rts

.segment "BASIC_CORE"
wide_divide_keyword_rom:
    jsr keyword_call_wide_require_narrow
    bcs wide_divide_float_rom
    jsr keyword_call_math_divide
    jmp keyword_call_wide_narrow


.segment "BASIC_CORE"
; Convert the dividend first, then divide ARG by the divisor in FAC.
wide_divide_float_rom:
    phx
    stz num_error
    lda num_value
    pha
    lda num_value+1
    pha
    lda num_fraction
    pha
    lda num_fraction+1
    pha
    lda num_wide
    pha
    lda num_left
    sta num_value
    lda num_left+1
    sta num_value+1
    lda num_left_fraction
    sta num_fraction
    lda num_left_fraction+1
    sta num_fraction+1
    lda num_left_wide
    sta num_wide
    jsr mb_from_legacy
    jsr mb_fac_to_arg
    pla
    sta num_wide
    pla
    sta num_fraction+1
    pla
    sta num_fraction
    pla
    sta num_value+1
    pla
    sta num_value
    jsr mb_from_legacy
    jsr mb_div_arg
    bcc @convert
    inc num_error
    bra @done
@convert:
    jsr mb_to_legacy
@done:
    plx
    rts

.segment "CODE"
wide_print_unsigned:
    stz num_started
    ldy #0
@place:
    stz num_digit
@subtract:
    sec
    lda num_value
    sbc wide_print_lo,y
    tax
    lda num_value+1
    sbc wide_print_mid,y
    sta wide_shift
    lda num_wide
    sbc wide_print_hi,y
    bcc @digit
    sta num_wide
    lda wide_shift
    sta num_value+1
    stx num_value
    inc num_digit
    bra @subtract
@digit:
    lda num_digit
    bne @emit
    lda num_started
    bne @zero
    cpy #6
    bne @next
@zero:
    lda #0
@emit:
    inc num_started
    ora #'0'
    jsr console_putc
@next:
    iny
    cpy #7
    bne @place
    rts

wide_print_lo: .lobytes 1000000,100000,10000,1000,100,10,1
wide_print_mid: .hibytes 1000000,100000,10000,1000,100,10,1
wide_print_hi: .byte 15,1,0,0,0,0,0

.segment "CODE"

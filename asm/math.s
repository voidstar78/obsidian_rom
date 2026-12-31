; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"

math_decimal_start = $b702
math_rng = $b703
math_function_vector = $a9
math_parse_start = $b705
math_sign = $b706

; Bank 0 interpreter workspace, after BASLOAD's short filename buffer.
; Little-endian working words are ordered fraction low through integer high.
math_a = $bf20
math_b = $bf28
math_product = $bf30
math_remainder = $bf38
math_bits = $bf3d
math_function_id = $bf3e
math_format_count = $bf3f

math_match_function_keyword_rom:
    stx math_parse_start
    ldy #0
@try:
    ldx math_parse_start
    lda math_names,y
    cmp basic_line,x
    bne @next
    lda math_names+1,y
    cmp basic_line+1,x
    bne @next
    lda math_names+2,y
    cmp basic_line+2,x
    bne @next
    lda basic_line+3,x
    cpy #math_vpeek_offset
    bne @peek
    cmp #'E'
    bne @next
    lda basic_line+4,x
    cmp #'K'
    bne @next
    lda basic_line+5,x
    bra @open
@peek:
    cpy #math_peek_offset
    bne @open
    cmp #'K'
    bne @next
    lda basic_line+4,x
@open:
    cmp #'('
    beq @found
@next:
    iny
    iny
    iny
    cpy #math_names_end-math_names
    bcc @try
    sec
    rts
@found:
    clc
    rts

math_call_function:
    cpy #math_len_offset
    jeq string_len
    cpy #math_val_offset
    jeq string_val
    cpy #math_asc_offset
    jeq string_asc
    cpy #math_vpeek_offset
    jeq math_vpeek
    phy
    jsr keyword_call_num_enter_depth
    bcs math_function_error
    cpy #math_peek_offset
    bne :+
    inx
:
    txa
    clc
    adc #4
    tax
    jsr keyword_call_num_expression
    dec num_depth
    bcs math_function_error
    jsr bank4_basic_spaces
    cmp #')'
    bne math_function_error
    inx
    ply
    lda math_targets_low,y
    sta math_function_vector
    lda math_targets_high,y
    sta math_function_vector+1
    phx
    jsr math_invoke
    plx
    rts
math_invoke:
    jmp (math_function_vector)
math_function_error:
    ply
    sec
    rts

math_names:
    .byte "INT","RND","ABS","SGN"
math_sqr_offset = *-math_names
    .byte "SQR"
math_sin_offset = *-math_names
    .byte "SIN"
math_cos_offset = *-math_names
    .byte "COS"
math_tan_offset = *-math_names
    .byte "TAN"
math_exp_offset = *-math_names
    .byte "EXP"
math_log_offset = *-math_names
    .byte "LOG"
math_atn_offset = *-math_names
    .byte "ATN"
math_peek_offset = *-math_names
    .byte "PEE"
math_len_offset = *-math_names
    .byte "LEN"
math_val_offset = *-math_names
    .byte "VAL"
math_asc_offset = *-math_names
    .byte "ASC"
math_vpeek_offset = *-math_names
    .byte "VPE"
math_names_end:
math_targets_low:
    .byte <math_int_keyword_rom,0,0,<math_rand,0,0,<math_abs_keyword_rom,0,0,<math_sgn,0,0,<math_sqr,0,0,<mb_sin_legacy,0,0,<mb_cos_legacy,0,0,<mb_tan_legacy,0,0,<mb_exp_legacy,0,0,<mb_log_legacy,0,0,<mb_atn_legacy,0,0,<keyword_call_math_peek
math_targets_high:
    .byte >math_int_keyword_rom,0,0,>math_rand,0,0,>math_abs_keyword_rom,0,0,>math_sgn,0,0,>math_sqr,0,0,>mb_sin_legacy,0,0,>mb_cos_legacy,0,0,>mb_tan_legacy,0,0,>mb_exp_legacy,0,0,>mb_log_legacy,0,0,>mb_atn_legacy,0,0,>keyword_call_math_peek

math_int_keyword_rom:
    stz num_fraction
    stz num_fraction+1
    clc
    rts

math_rand:
    lda num_wide
    bmi @seed
    ora num_value
    ora num_value+1
    ora num_fraction
    ora num_fraction+1
    beq @clock
    bra @next
@seed:
    lda num_value
    eor num_fraction
    ora #1
    sta math_rng
    lda num_value+1
    eor num_fraction+1
    sta math_rng+1
@next:
    jsr math_rng_step
    lda math_rng
    sta num_fraction
    lda math_rng+1
    sta num_fraction+1
    bra @result
@clock:
    jsr math_rng_clock
@result:
    stz num_value
    stz num_value+1
    stz num_wide
    clc
    rts

; VSYNC jiffies and the current VERA scanline give both frame and
; subframe variation. A zero argument leaves the seeded sequence alone.
math_rng_clock:
    lda $9f28
    eor basic_jiffy
    sta num_fraction
    ; Multiply the mixed low byte by 73 modulo 256 for the high byte.
    asl a
    asl a
    asl a
    clc
    adc num_fraction
    asl a
    asl a
    asl a
    clc
    adc num_fraction
    eor basic_jiffy+1
    eor basic_jiffy_high
    sta num_fraction+1
    rts

math_rng_step:
    ; Step a maximal-period 16-bit Galois LFSR.
    lsr math_rng+1
    ror math_rng
    bcc @emit
    lda math_rng+1
    eor #$b4
    sta math_rng+1
@emit:
    rts

math_abs_keyword_rom:
    lda num_value+1
    bmi @negate
    clc
    rts
@negate:
    jmp keyword_call_num_negate_value

math_sgn:
    lda num_value+1
    bmi @negative
    ora num_value
    ora num_fraction
    ora num_fraction+1
    beq @zero
    lda #1
    bra @positive
@zero:
    lda #0
@positive:
    stz num_value+1
    bra @write
@negative:
    lda #$ff
    sta num_value+1
@write:
    sta num_value
    jmp math_int_keyword_rom

math_multiply_keyword_rom:
    lda num_fraction
    ora num_fraction+1
    ora num_left_fraction
    ora num_left_fraction+1
    bne math_multiply_fractional_keyword_rom
    jmp keyword_call_num_multiply
math_multiply_fractional_keyword_rom:
    phx
    jsr keyword_call_math_operands
    ldx #7
@clear:
    stz math_product,x
    dex
    bpl @clear
    lda #32
    sta math_bits
@bit:
    lsr math_b+3
    ror math_b+2
    ror math_b+1
    ror math_b
    bcc @shift
    clc
    ldx #0
    ldy #8
@add:
    lda math_product,x
    adc math_a,x
    sta math_product,x
    inx
    dey
    bne @add
@shift:
    asl math_a
    rol math_a+1
    rol math_a+2
    rol math_a+3
    rol math_a+4
    rol math_a+5
    rol math_a+6
    rol math_a+7
    dec math_bits
    bne @bit
    lda math_product+2
    sta num_fraction
    lda math_product+3
    sta num_fraction+1
    lda math_product+4
    sta num_value
    lda math_product+5
    sta num_value+1
    ; Restore the index before placing a far-call frame on the stack.
    plx
    jmp keyword_call_math_apply_sign

.segment "CODE"
math_divide:
    lda num_value
    ora num_value+1
    ora num_fraction
    ora num_fraction+1
    bne @nonzero
    inc num_error
    sec
    rts
@nonzero:
    phx
    jsr math_operands
    ldx #4
@clear:
    stz math_remainder,x
    dex
    bpl @clear
    ldx #3
@align:
    lda math_a,x
    sta math_a+2,x
    dex
    bpl @align
    stz math_a
    stz math_a+1
    ; A supplies the numerator bits before the extra 16 precision bits.
    lda #48
    sta math_bits
@bit:
    asl math_a
    rol math_a+1
    rol math_a+2
    rol math_a+3
    rol math_a+4
    rol math_a+5
    rol math_remainder
    rol math_remainder+1
    rol math_remainder+2
    rol math_remainder+3
    rol math_remainder+4
    lda math_remainder+4
    bne @subtract
    ldx #3
@compare:
    lda math_remainder,x
    cmp math_b,x
    bcc @next
    bne @subtract
    dex
    bpl @compare
@subtract:
    sec
    ldx #0
    ldy #4
@sub_byte:
    lda math_remainder,x
    sbc math_b,x
    sta math_remainder,x
    inx
    dey
    bne @sub_byte
    lda math_remainder+4
    sbc #0
    sta math_remainder+4
    inc math_a
@next:
    dec math_bits
    bne @bit
    lda math_a
    sta num_fraction
    lda math_a+1
    sta num_fraction+1
    lda math_a+2
    sta num_value
    lda math_a+3
    sta num_value+1
    plx
math_apply_sign:
    lda math_sign
    bmi @negative
    clc
    rts
@negative:
    jmp num_negate_value

math_operands:
    lda num_value+1
    eor num_left+1
    sta math_sign
    lda num_fraction
    sta math_b
    lda num_fraction+1
    sta math_b+1
    lda num_value
    sta math_b+2
    lda num_value+1
    sta math_b+3
    bpl @left
    ldx #4
    ldy #0
    sec
@negate_b:
    lda #0
    sbc math_b,y
    sta math_b,y
    iny
    dex
    bne @negate_b
@left:
    lda num_left_fraction
    sta math_a
    lda num_left_fraction+1
    sta math_a+1
    lda num_left
    sta math_a+2
    lda num_left+1
    sta math_a+3
    bpl @extend
    ldx #4
    ldy #0
    sec
@negate_a:
    lda #0
    sbc math_a,y
    sta math_a,y
    iny
    dex
    bne @negate_a
@extend:
    stz math_a+4
    stz math_a+5
    stz math_a+6
    stz math_a+7
    rts


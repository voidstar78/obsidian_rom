; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Argument reduction and polynomial evaluation on the existing MBF FAC.
.segment "BASIC_CORE"
rom_gate mb_sin, trig_sin_rom, 12
rom_gate mb_cos, trig_cos_rom, 12
rom_gate mb_atn, trig_atn_rom, 12
rom_gate mb_tan, trig_tan_rom, 12

.segment "BANNEX"
rom_gate trig_order, mb_order, 4
rom_gate trig_add, mb_add_arg, 4
rom_gate trig_subtract, mb_sub_arg, 4
rom_gate trig_multiply, mb_mul_arg, 4
rom_gate trig_divide, mb_div_arg, 4
rom_gate trig_round, mb_round, 4

trig_input = trans_work
trig_square = trig_input+7
trig_numerator = trig_square+7
trig_flags = trig_numerator+7
trig_quadrant = trig_flags+1
trig_index = trig_quadrant+1
trig_count = trig_index+1
trig_tan_angle = trans_work+32
trig_tan_num = trig_tan_angle+7
trig_tan_sign = trig_tan_num+7
.assert trig_tan_sign < save_scratch, error, "TAN work overlaps SAVE"

.macro trig_move source, destination
    ldx #6
:
    lda source,x
    sta destination,x
    dex
    bpl :-
.endmacro

.macro trig_load_arg constant
    trig_move constant, mb_arg
.endmacro

; The comparator returns its ordering in A without a flags contract.
trig_compare:
    jsr trig_order
    cmp #0
    rts

trig_sin_rom:
    lda mb_fac+mb_sign_byte
    sta trig_flags
    stz trig_quadrant
    bra trig_sin_cos
trig_cos_rom:
    stz trig_flags
    lda #1
    sta trig_quadrant
trig_sin_cos:
    jsr trig_reduce
    lda trig_quadrant
    and #2
    beq :+
    lda #$80
    eor trig_flags
    sta trig_flags
:
    jsr trig_fold
    jmp trig_evaluate

; Remove full periods, then count quarter turns. Leave FAC in [0, pi/2).
trig_reduce:
    stz mb_fac+mb_sign_byte
@period:
    lda mb_fac
    cmp #$83
    bcc @quadrant
    trig_load_arg trig_two_pi
    lda mb_fac
    sta mb_arg
    jsr trig_compare
    bpl @subtract_period
    dec mb_arg
    lda mb_arg
    cmp #$83
    bcc @quadrant
@subtract_period:
    jsr trig_reverse_subtract
    bra @period
@quadrant:
    trig_load_arg trig_half_pi
    jsr trig_compare
    bmi @done
    jsr trig_reverse_subtract
    inc trig_quadrant
    bra @quadrant
@done:
    rts

; Switch sine and cosine when reflecting the argument around pi/4.
trig_fold:
    trig_load_arg trig_quarter_pi
    jsr trig_compare
    bmi @done
    trig_load_arg trig_half_pi
    jsr trig_subtract
    inc trig_quadrant
@done:
    rts

trig_evaluate:
    lda trig_quadrant
    and #1
    bne @cosine
    lda mb_fac
    cmp #$71
    bcc trig_apply_sign
    lda #trig_sine_coefficients-trig_coefficients
    ldy #(trig_cosine_coefficients-trig_sine_coefficients)/7-1
    jsr trig_polynomial
    bra @odd
@cosine:
    lda mb_fac
    cmp #$71
    bcc @one
    lda #trig_cosine_coefficients-trig_coefficients
    ldy #(trig_atan_coefficients-trig_cosine_coefficients)/7-1
    jsr trig_polynomial
    bra trig_apply_sign
@one:
    trig_move trig_one, mb_fac
    bra trig_apply_sign
@odd:
    jsr trig_multiply_input
trig_apply_sign:
    lda mb_fac
    beq :+
    lda mb_fac+mb_sign_byte
    eor trig_flags
    and #$80
    sta mb_fac+mb_sign_byte
:
    clc
    rts

; Both components use one reduction. Evaluate positive magnitudes in
; the first octant, then apply the tangent sign from the original angle.
trig_tan_rom:
    lda mb_fac+mb_sign_byte
    sta trig_tan_sign
    stz trig_quadrant
    jsr trig_reduce
    lda trig_quadrant
    and #1
    beq :+
    lda #$80
    eor trig_tan_sign
    sta trig_tan_sign
:
    jsr trig_fold
    trig_move mb_fac, trig_tan_angle
    stz trig_flags
    jsr trig_evaluate
    jsr trig_round
    trig_move mb_fac, trig_tan_num

    trig_move trig_tan_angle, mb_fac
    inc trig_quadrant
    jsr trig_evaluate
    jsr trig_round
    trig_move trig_tan_num, mb_arg
    jsr trig_divide
    bcs @pole
    lda trig_tan_sign
    sta trig_flags
    jmp trig_apply_sign
@pole:
    lda #error_division_by_zero
    sta num_error
    sec
    rts

trig_atn_rom:
    lda mb_fac
    cmp #$71
    jcc trig_apply_sign_small
    lda mb_fac+mb_sign_byte
    sta trig_flags
    stz mb_fac+mb_sign_byte
    trig_load_arg trig_one
    jsr trig_compare
    bmi @transform
    beq @transform
    inc trig_flags
    jsr trig_round
    jsr trig_divide
@transform:
    trig_load_arg trig_atan_cutoff
    jsr trig_compare
    bmi @series
    lda #2
    tsb trig_flags
    trig_move mb_fac, trig_numerator
    trig_load_arg trig_one
    jsr trig_reverse_subtract
    trig_move mb_fac, trig_square
    trig_move trig_numerator, mb_fac
    trig_load_arg trig_one
    jsr trig_add
    jsr trig_round
    trig_move trig_square, mb_arg
    jsr trig_divide
@series:
    lda mb_fac
    cmp #$71
    bcc @offsets
    lda #trig_atan_coefficients-trig_coefficients
    ldy #(trig_coefficients_end-trig_atan_coefficients)/7-1
    jsr trig_polynomial
    jsr trig_multiply_input
@offsets:
    lda trig_flags
    and #2
    beq @reciprocal
    trig_load_arg trig_quarter_pi
    jsr trig_add
@reciprocal:
    lda trig_flags
    and #1
    jeq trig_apply_sign
    trig_load_arg trig_half_pi
    jsr trig_subtract
    jmp trig_apply_sign
trig_apply_sign_small:
    clc
    rts

; FAC - ARG, as opposed to the engine's ARG - FAC entry.
trig_reverse_subtract:
    lda mb_arg+mb_sign_byte
    eor #$80
    sta mb_arg+mb_sign_byte
    jmp trig_add

; Horner evaluation of P(x*x) using normalized coefficients.
trig_polynomial:
    sta trig_index
    sty trig_count
    jsr trig_round
    trig_move mb_fac, trig_input
    trig_move mb_fac, mb_arg
    jsr trig_multiply
    jsr trig_round
    trig_move mb_fac, trig_square
    jsr trig_next_coefficient
    trig_move mb_arg, mb_fac
@term:
    trig_move trig_square, mb_arg
    jsr trig_round
    jsr trig_multiply
    jsr trig_next_coefficient
    jsr trig_add
    dec trig_count
    bne @term
    rts

trig_next_coefficient:
    ldx trig_index
    ldy #0
@byte:
    lda trig_coefficients,x
    sta mb_arg,y
    inx
    iny
    cpy #7
    bne @byte
    stx trig_index
    rts

trig_multiply_input:
    jsr trig_round
    trig_move trig_input, mb_arg
    jmp trig_multiply

.include "trig-coefficients.inc"

.segment "BASIC_CORE"
mb_sin_legacy:
    jsr mb_from_legacy
    jsr mb_sin
    jmp mb_to_legacy
mb_cos_legacy:
    jsr mb_from_legacy
    jsr mb_cos
    jmp mb_to_legacy
mb_atn_legacy:
    jsr mb_from_legacy
    jsr mb_atn
    jmp mb_to_legacy
mb_tan_legacy:
    jsr mb_from_legacy
    jsr mb_tan
    bcs :+
    jmp mb_to_legacy
:
    rts

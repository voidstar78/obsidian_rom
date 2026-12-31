; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"
rom_gate mb_log, log_rom, 12
rom_gate mb_exp, exp_rom, 12

.segment "BANNEX"
rom_gate log_exp_float, mb_float, 4

log_exp_input = trans_work
log_exp_term = log_exp_input+7
log_exp_residue = log_exp_term+7
log_exp_scale = log_exp_residue+7
log_exp_sign = log_exp_scale+1
log_exp_mask = log_exp_sign+1
log_exp_index = log_exp_mask+1
log_exp_count = log_exp_index+1
log_exp_shift = log_exp_count+1

; Split x into m * 2^k with m between 1/sqrt(2) and sqrt(2).
log_rom:
    lda mb_fac
    jeq @domain
    bit mb_fac+mb_sign_byte
    jmi @domain
    sec
    sbc #$81
    sta log_exp_scale
    lda #$81
    sta mb_fac
    trig_load_arg log_exp_sqrt_two
    jsr trig_compare
    bmi @centered
    dec mb_fac
    inc log_exp_scale
@centered:
    ; Subtract before rounding, preserving the cancellation guard bits.
    trig_move mb_fac, log_exp_input
    trig_load_arg trig_one
    jsr trig_reverse_subtract
    jsr trig_round
    trig_move mb_fac, log_exp_residue
    trig_move log_exp_input, mb_fac
    trig_load_arg trig_one
    jsr trig_add
    jsr trig_round
    trig_move log_exp_residue, mb_arg
    jsr trig_divide
    lda mb_fac
    cmp #$71
    bcs @series
    ; At this magnitude, LOG(m) rounds as 2*z.
    cmp #0
    beq @scale
    inc mb_fac
    bra @scale
@series:
    jsr trig_round
    trig_move mb_fac, log_exp_residue
    trig_move mb_fac, mb_arg
    jsr trig_multiply
    lda #log_coefficients-log_exp_coefficients
    ldy #(exp_coefficients-log_coefficients)/7-1
    jsr log_exp_polynomial
    jsr trig_round
    trig_move log_exp_residue, mb_arg
    jsr trig_multiply
@scale:
    lda log_exp_scale
    beq @done
    trig_move mb_fac, log_exp_residue
    trig_move log_exp_ln_two, mb_fac
    jsr trig_round
    trig_move mb_fac, log_exp_input
    lda log_exp_scale
    jsr log_exp_float
    trig_move log_exp_input, mb_arg
    jsr trig_multiply
    trig_move log_exp_residue, mb_arg
    jsr trig_add
@done:
    clc
    rts
@domain:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

; Find the nearest multiple of ln(2) using at most eight subtractions.
; Evaluate exp(r) on [-ln(2)/2, ln(2)/2], then apply the binary exponent.
exp_rom:
    lda mb_fac
    cmp #$60
    jcc @one
    lda mb_fac+mb_sign_byte
    sta log_exp_sign
    stz mb_fac+mb_sign_byte
    lda mb_fac
    cmp #$88
    jcs @out_of_range
    stz log_exp_scale
    lda #$80
    sta log_exp_mask
    lda #$87
    sta log_exp_shift
@reduce:
    trig_load_arg log_exp_ln_two
    lda log_exp_shift
    sta mb_arg
    jsr trig_compare
    bmi @next
    jsr trig_reverse_subtract
    lda log_exp_scale
    ora log_exp_mask
    sta log_exp_scale
@next:
    dec log_exp_shift
    lsr log_exp_mask
    bne @reduce
    trig_load_arg log_exp_ln_two
    dec mb_arg
    jsr trig_compare
    bmi @sign
    inc mb_arg
    jsr trig_reverse_subtract
    inc log_exp_scale
@sign:
    lda mb_fac
    beq @unit_residual
    lda mb_fac+mb_sign_byte
    eor log_exp_sign
    sta mb_fac+mb_sign_byte
    lda #exp_coefficients-log_exp_coefficients
    ldy #(log_exp_coefficients_end-exp_coefficients)/7-1
    jsr log_exp_polynomial
    bra @scale
@unit_residual:
    trig_move trig_one, mb_fac
@scale:
    bit log_exp_sign
    bmi @negative
    lda mb_fac
    clc
    adc log_exp_scale
    bcs @overflow
    sta mb_fac
    clc
    rts
@negative:
    lda mb_fac
    sec
    sbc log_exp_scale
    bcc @underflow
    beq @underflow
    sta mb_fac
    clc
    rts
@out_of_range:
    bit log_exp_sign
    bmi @underflow
@overflow:
    lda #error_overflow
    sta num_error
    sec
    rts
@underflow:
    lda #0
    jsr log_exp_float
    clc
    rts
@one:
    trig_move trig_one, mb_fac
    clc
    rts

; Evaluate coefficients in descending degree. The input remains in FAC
; precision throughout, including the argument after cancellation.
log_exp_polynomial:
    sta log_exp_index
    sty log_exp_count
    jsr trig_round
    trig_move mb_fac, log_exp_term
    jsr log_exp_next_coefficient
    trig_move mb_arg, mb_fac
@term:
    jsr trig_round
    trig_move log_exp_term, mb_arg
    jsr trig_multiply
    jsr log_exp_next_coefficient
    jsr trig_add
    dec log_exp_count
    bne @term
    rts

log_exp_next_coefficient:
    ldx log_exp_index
    ldy #0
@byte:
    lda log_exp_coefficients,x
    sta mb_arg,y
    inx
    iny
    cpy #7
    bne @byte
    stx log_exp_index
    rts

.include "log-exp-coefficients.inc"

.segment "BASIC_CORE"
mb_log_legacy:
    jsr mb_from_legacy
    jsr mb_log
    bra log_exp_legacy_result
mb_exp_legacy:
    jsr mb_from_legacy
    jsr mb_exp
log_exp_legacy_result:
    bcs :+
    jmp mb_to_legacy
:
    rts

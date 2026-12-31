; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"

; Short integral powers use squaring. Other positive-base powers use
; the packed logarithm and exponential.
; Keep power evaluation separate from an enclosing string concatenation.
power_base = save_buffer+$10
power_exponent = power_base+7
power_result = power_exponent+7
power_count = power_result+7

.macro power_move source, target
    ldx #6
:
    lda source,x
    sta target,x
    dex
    bpl :-
.endmacro

mb_power_arg:
    lda mb_fac
    bne @base
    lda #1
    jsr mb_float
    clc
    rts
@base:
    lda mb_arg
    bne @kind
    bit mb_fac+mb_sign_byte
    jmi power_domain
    jmp power_zero
@kind:
    lda mb_fac
    cmp #$82
    bne @general
    lda mb_fac+1
    cmp #$80
    bne @general
    lda mb_fac+2
    ora mb_fac+3
    ora mb_fac+4
    ora mb_fac+mb_sign_byte
    ora mb_fac+mb_guard
    bne @general
    jsr mb_arg_to_fac
    jmp mb_mul_arg
@general:
    power_move mb_fac, power_exponent
    power_move mb_arg, power_base
    ; Short exact integral exponents avoid logarithmic rounding.
    lda mb_fac
    cmp #$89
    jcs @fractional
    ; Check the full mantissa before the integer conversion.
    jsr mb_floor_fac
    ldx #6
@integral_check:
    lda mb_fac,x
    cmp power_exponent,x
    jne @fractional
    dex
    bpl @integral_check
    jsr mb_to_legacy
    lda num_value+1
    beq @positive
    lda num_value
    eor #$ff
    inc a
    jeq @fractional
    sta power_count
    lda #1
    jsr mb_float
    jsr mb_fac_to_arg
    power_move power_base, mb_fac
    jsr mb_div_arg
    jcs power_domain
    power_move mb_fac, power_base
    bra @integer
@positive:
    lda num_value
    beq @fractional
    sta power_count
@integer:
    lda #1
    jsr mb_float
    power_move mb_fac, power_result
@bit:
    lsr power_count
    bcc @square
    power_move power_result, mb_fac
    power_move power_base, mb_arg
    jsr mb_mul_arg
    bcs power_domain
    power_move mb_fac, power_result
@square:
    lda power_count
    beq @complete
    power_move power_base, mb_fac
    jsr mb_fac_to_arg
    jsr mb_mul_arg
    bcs power_domain
    power_move mb_fac, power_base
    bra @bit
@complete:
    power_move power_result, mb_fac
    clc
    rts

@fractional:
    bit power_base+mb_sign_byte
    bmi power_domain
    power_move power_base, mb_fac
    jsr mb_log
    bcs @done
    jsr mb_round
    power_move power_exponent, mb_arg
    jsr mb_mul_arg
    bcs power_overflow
    jmp mb_exp
@done:
    rts

power_overflow:
    lda #error_overflow
    sta num_error
    sec
    rts

power_zero:
    jsr mb_zero
    clc
    rts
power_domain:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

; Floor uses mantissa bits directly, including the sign and discarded
; fraction. Integer magnitudes outside the fixed lane still work.
mb_floor_fac:
    lda mb_fac
    beq @done
    cmp #$81
    bcs @mask
    bit mb_fac+mb_sign_byte
    bpl power_zero
    lda #$ff
    jsr mb_float
    clc
    rts
@mask:
    sec
    sbc #$80
    cmp #40
    bcs @done
    ldx #1
@byte:
    cmp #8
    bcc @partial
    sbc #8
    inx
    cpx #5
    bne @byte
    ; The last mantissa byte is the guard, past the separate sign byte.
    inx
@partial:
    stz power_count
    tay
    lda floor_masks,y
    and mb_fac,x
    cmp mb_fac,x
    php
    sta mb_fac,x
    inx
    cpx #5
    bne @tail
    inx
@tail:
    cpx #7
    beq @check
    lda mb_fac,x
    ora power_count
    sta power_count
    stz mb_fac,x
    inx
    cpx #5
    bne @tail
    inx
    bra @tail
@check:
    plp
    bne @discarded
    lda power_count
    beq @done
@discarded:
    bit mb_fac+mb_sign_byte
    bpl @done
    jsr mb_fac_to_arg
    lda #$ff
    jsr mb_float
    jmp mb_add_arg
@done:
    clc
    rts
floor_masks: .byte $00,$80,$c0,$e0,$f0,$f8,$fc,$fe

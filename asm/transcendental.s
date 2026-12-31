; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

trans_work = $bf80

.segment "BASIC_CORE"
; Compatibility for numeric consumers that still use Q24.16.
math_sqr:
    jsr mb_from_legacy
    jsr mb_sqr
    bcs :+
    jmp mb_to_legacy
:
    rts

; For packed value M * 2^(E-160), the normalized output mantissa is
; sqrt(M << (31 + ((E-129) & 1))). Its biased exponent is ceil(E/2)+64.
; Retain the accumulator guard byte while consuming two input bits at a time.
sqr_bits = trans_work
sqr_remainder = sqr_bits+6
sqr_root = sqr_remainder+5
sqr_trial = sqr_root+4

mb_sqr:
    lda a:mb_fac
    bne :+
    clc
    rts
:
    bit a:mb_fac+mb_sign_byte
    jmi @domain
    ldx #14
@clear:
    stz sqr_bits,x
    dex
    bpl @clear
    .repeat 4, byte
        lda a:mb_fac+1+byte
        sta sqr_bits+5-byte
    .endrepeat
    lda a:mb_fac+mb_guard
    sta sqr_bits+1
    stz a:mb_fac+mb_guard
    lda a:mb_fac
    lsr
    php
    adc #64
    sta a:mb_fac
    plp
    bcc @pair_setup
    ; Odd E corresponds to an even unbiased exponent and a 31-bit shift.
    lsr sqr_bits+5
    .repeat 5, byte
        ror sqr_bits+4-byte
    .endrepeat
@pair_setup:
    ldy #32
@pair:
    ldx #2
@input:
    asl sqr_bits
    .repeat 5, byte
        rol sqr_bits+1+byte
    .endrepeat
    .repeat 5, byte
        rol sqr_remainder+byte
    .endrepeat
    dex
    bne @input

    asl sqr_root
    .repeat 3, byte
        rol sqr_root+1+byte
    .endrepeat
    sec
    .repeat 4, byte
        lda sqr_root+byte
        rol
        sta sqr_trial+byte
    .endrepeat
    lda #0
    rol
    sta sqr_trial+4

    ldx #4
@compare:
    lda sqr_remainder,x
    cmp sqr_trial,x
    bcc @next
    bne @subtract
    dex
    bpl @compare
@subtract:
    sec
    .repeat 5, byte
        lda sqr_remainder+byte
        sbc sqr_trial+byte
        sta sqr_remainder+byte
    .endrepeat
    inc sqr_root
@next:
    dey
    jne @pair

    ; A midpoint square is r*r + r + 1/4, so integer remainders round
    ; up precisely when remainder exceeds the integer root.
    lda sqr_remainder+4
    bne @round_up
    ldx #3
@compare_round:
    lda sqr_remainder,x
    cmp sqr_root,x
    bcc @finish
    bne @round_up
    dex
    bpl @compare_round
    bra @finish
@round_up:
    ldx #0
@increment:
    inc sqr_root,x
    bne @finish
    inx
    cpx #4
    bne @increment
    inc a:mb_fac
    lda #$80
    sta sqr_root+3
@finish:
    .repeat 4, byte
        lda sqr_root+3-byte
        sta a:mb_fac+1+byte
    .endrepeat
    clc
    rts
@domain:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

.segment "CODE"
rom_gate num_extended_factor, num_extended_factor_rom, 11

.segment "LIST_UI"
num_extended_factor_rom:
    cmp #$ff                 ; Tokenized pi, including editor input.
    beq @pi
    cmp #$7e                 ; Accept the printable PETSCII form as well.
    beq @pi
    sec
    rts
@pi:
    inx
    stz num_wide
    lda #<205887
    sta num_fraction
    lda #>205887
    sta num_fraction+1
    lda #3
    sta num_value
    stz num_value+1
    clc
    rts

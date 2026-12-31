; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Microsoft BASIC-M6502 is the reference for the packed representation,
; normalization and guard-byte rounding. See THIRD-PARTY-NOTICES.TXT.
; R49 publishes entry addresses and register operands, not FAC addresses.
.segment "MATH_API"
mb_ayint_entry:
    jmp mb_ayint_native
mb_givayf_entry:
    jmp mb_givayf
    jmp mb_fout
    jmp mb_val
mb_getadr_entry:
    jmp mb_getadr_native
mb_floatc_entry:
    jmp mb_floatc_native
    jmp mb_sub_mem
    jmp mb_sub_arg
    jmp mb_add_mem
    jmp mb_add_arg
    jmp mb_mul_mem
    jmp mb_mul_arg
    jmp mb_div_mem
    jmp mb_div_arg
    jmp mb_log_native
mb_int_entry:
    jmp mb_int_native
    jmp mb_sqr_native
    jmp mb_negate
mb_fpwr_entry:
    jmp mb_fpwr_native
mb_fpwrt_entry:
    jmp mb_fpwrt_native
    jmp mb_exp_native
    jmp mb_cos_native
    jmp mb_sin_native
    jmp mb_tan_native
    jmp mb_atn_native
    jmp mb_round
    jmp mb_abs
    jmp mb_sign
mb_fcomp_entry:
    jmp mb_fcomp_native
.res $03, $ff
.assert mb_fcomp_entry = $fe54, lderror, "FCOMP address"
    jmp mb_unpack_arg
    jmp mb_unpack_arg
    jmp mb_unpack_fac
    jmp mb_unpack_fac
    jmp mb_pack
    jmp mb_arg_to_fac
    jmp mb_rounded_fac_to_arg
    jmp mb_add_half
    jmp mb_zero
    jmp mb_normal
    jmp mb_negate
.res $06, $ff
    jmp mb_fac_to_arg
    jmp mb_sgn
    jmp mb_float
.res $03, $ff ; FLOATS
mb_qint_entry:
    jmp mb_qint_native

.segment "BASIC_CORE"
mb_int_native:
    ldx #16
    bra mb_native_dispatch
mb_sqr_native:
    ldx #0
    bra mb_native_dispatch
mb_cos_native:
    ldx #2
    bra mb_native_dispatch
mb_sin_native:
    ldx #4
    bra mb_native_dispatch
mb_atn_native:
    ldx #6
    bra mb_native_dispatch
mb_log_native:
    ldx #10
    bra mb_native_dispatch
mb_exp_native:
    ldx #12
    bra mb_native_dispatch
mb_tan_native:
    ldx #8
    bra mb_native_dispatch
mb_fpwr_native:
    ; Read the packed exponent at A/Y using the caller's RAM mapping.
    ; Both entries then use ARG as base and FACC as exponent.
    php
    sei
    cld
    jsr mb_unpack_fac
    ldx #14
    bra mb_native_bank
mb_fpwrt_native:
    ldx #14
mb_native_dispatch:
    php
    sei
    cld
mb_native_bank:
    lda $00
    pha
    stz $00
    jsr mb_native_call
    pla
    sta $00
    bcs @domain
    plp
    clc
    rts
@domain:
    plp
    sec
    rts
mb_native_call:
    jmp (mb_native_targets,x)
mb_native_targets:
    .word mb_sqr, mb_cos, mb_sin, mb_atn, mb_tan, mb_log, mb_exp, mb_power_arg
    .word mb_floor_fac

; Convert signed A:Y (high:low) directly to the normalized FAC format.
mb_givayf:
    php
    cld
    sta a:mb_fac+1
    sty a:mb_fac+2
    stz a:mb_fac+3
    stz a:mb_fac+4
    stz a:mb_fac+mb_sign_byte
    stz a:mb_fac+mb_guard
    cmp #0
    bpl @normalize
    lda #$80
    sta a:mb_fac+mb_sign_byte
    sec
    lda #0
    sbc a:mb_fac+2
    sta a:mb_fac+2
    lda #0
    sbc a:mb_fac+1
    sta a:mb_fac+1
@normalize:
    lda #$90
    sta a:mb_fac
    jsr mb_normal
    plp
    clc
    rts

; The documented result is in the two low mantissa bytes. Also return
; A:Y so Obsidian callers do not need to depend on FAC's zero-page address.
mb_ayint_native:
    php
    sei
    cld
    lda $00
    pha
    stz $00
    jsr mb_floor_fac
    jsr mb_to_legacy
    bcs @range
    ldx num_value+1
    lda #0
    cpx #$80
    bcc @check
    lda #$ff
@check:
    cmp num_wide
    bne @range
    sta a:mb_fac+1
    sta a:mb_fac+2
    ldy num_value
    stx a:mb_fac+3
    sty a:mb_fac+4
    stz a:mb_fac+mb_guard
    pla
    sta $00
    plp
    txa
    clc
    rts
@range:
    lda #error_illegal_quantity
    sta num_error
    pla
    sta $00
    plp
    sec
    rts

; GETADR returns an unsigned address in A/Y (high/low).
; Fractions below 65536 truncate. Negative values and overflow are errors.
mb_getadr_native:
    lda a:mb_fac
    cmp #$81
    bcc @below_one
    cmp #$91
    bcs @range
    bit a:mb_fac+mb_sign_byte
    bmi @range
    tax
    lda a:mb_fac+2
    sta a:mb_product
    lda a:mb_fac+1
    cpx #$90
    beq @result
@shift:
    lsr
    ror a:mb_product
    inx
    cpx #$90
    bne @shift
@result:
    ldy a:mb_product
    clc
    rts
@below_one:
    cmp #0
    beq @zero
    bit a:mb_fac+mb_sign_byte
    bmi @range
@zero:
    ldy #0
    tya
    clc
    rts
@range:
    sec
    rts

; FLOATC takes the high two FAC mantissa bytes in high/low order,
; the exponent in X ($90 for a word), and carry set for unsigned input.
mb_floatc_native:
    ; Native callers supply the high mantissa word through the public
    ; FACHO bytes. Keep the interpreter's internal FAC layout private.
    lda $c4
    sta a:mb_fac+1
    lda $c5
    sta a:mb_fac+2
    stx a:mb_fac
    stz a:mb_fac+3
    stz a:mb_fac+4
    stz a:mb_fac+mb_sign_byte
    stz a:mb_fac+mb_guard
    jsr mb_normal
    clc
    rts

.assert mb_qint_entry = $fe8d, lderror, "QINT entry address changed"
.assert mb_getadr_entry = $fe0c, lderror, "GETADR entry address changed"
.assert mb_floatc_entry = $fe0f, lderror, "FLOATC entry address changed"
.assert mb_ayint_entry = $fe00, lderror, "AYINT entry address changed"
.assert mb_givayf_entry = $fe03, lderror, "GIVAYF entry address changed"
.assert mb_int_entry = $fe2d, lderror, "INT entry address changed"

.assert mb_fpwr_entry = $fe36, lderror, "FPWR entry address changed"
.assert mb_fpwrt_entry = $fe39, lderror, "FPWRT entry address changed"

.segment "BASIC_CORE"
mb_fac = $d4
mb_arg = $db
mb_ptr = $e7
mb_product = $ea
mb_exp_lo = $f2
mb_exp_hi = $f3
mb_iteration = $f4
mb_sign_byte = 5
mb_guard = 6

; Read a packed number through A/Y into the selected accumulator.
mb_unpack_fac:
    ldx #mb_fac
    bra mb_unpack
mb_unpack_arg:
    ldx #mb_arg
mb_unpack:
    sta mb_ptr
    sty mb_ptr+1
    ldy #0
@byte:
    lda (mb_ptr),y
    sta $00,x
    inx
    iny
    cpy #5
    bne @byte
    ; X points five bytes past the exponent; ZP indices wrap.
    lda $fc,x
    and #$80
    sta $00,x
    lda $fc,x
    ora #$80
    sta $fc,x
    stz $01,x
    lda $fb,x
    rts

mb_pack:
    stx mb_ptr
    sty mb_ptr+1
    jsr mb_round
    ldy #0
    lda mb_fac
    sta (mb_ptr),y
    beq @zero
    iny
    lda mb_fac+1
    and #$7f
    ora mb_fac+mb_sign_byte
    sta (mb_ptr),y
    iny
@byte:
    lda mb_fac,y
    sta (mb_ptr),y
    iny
    cpy #5
    bne @byte
    rts
@zero:
    iny
    sta (mb_ptr),y
    cpy #4
    bne @zero
    rts

mb_rounded_fac_to_arg:
    jsr mb_round
mb_fac_to_arg:
    ldx #6
@byte:
    lda mb_fac,x
    sta mb_arg,x
    dex
    bpl @byte
    rts
mb_arg_to_fac:
    ldx #6
@byte:
    lda mb_arg,x
    sta mb_fac,x
    dex
    bpl @byte
    rts

mb_zero:
    lda #0
    ldx #6
@byte:
    sta mb_fac,x
    dex
    bpl @byte
    rts
mb_abs:
    stz mb_fac+mb_sign_byte
    rts
mb_negate:
    lda mb_fac
    beq :+
    lda mb_fac+mb_sign_byte
    eor #$80
    sta mb_fac+mb_sign_byte
:
    rts
mb_sign:
    lda mb_fac
    beq :+
    lda mb_fac+mb_sign_byte
    bmi @negative
    lda #1
:
    rts
@negative:
    lda #$ff
    rts
mb_sgn:
    jsr mb_sign
mb_float:
    cmp #0
    beq mb_zero
    pha
    jsr mb_zero
    pla
    bpl :+
    ldx #$80
    stx mb_fac+mb_sign_byte
    eor #$ff
    inc a
:
    sta mb_fac+1
    lda #$88
    sta mb_fac
    jmp mb_normal

mb_normal:
    lda mb_fac+1
    bmi @done
    ora mb_fac+2
    ora mb_fac+3
    ora mb_fac+4
    ora mb_fac+mb_guard
    beq mb_zero
@byte_shift:
    lda mb_fac+1
    bmi @done
    bne @shift
    lda mb_fac
    sec
    sbc #8
    bcc mb_zero
    beq mb_zero
    sta mb_fac
    lda mb_fac+2
    sta mb_fac+1
    lda mb_fac+3
    sta mb_fac+2
    lda mb_fac+4
    sta mb_fac+3
    lda mb_fac+mb_guard
    sta mb_fac+4
    stz mb_fac+mb_guard
    bra @byte_shift
@shift:
    dec mb_fac
    beq mb_zero
    asl mb_fac+mb_guard
    rol mb_fac+4
    rol mb_fac+3
    rol mb_fac+2
    rol mb_fac+1
    bpl @shift
@done:
    rts
mb_round:
    lda mb_fac
    beq @done
    lda mb_fac+mb_guard
    stz mb_fac+mb_guard
    bpl @done
    inc mb_fac+4
    bne @done
    inc mb_fac+3
    bne @done
    inc mb_fac+2
    bne @done
    inc mb_fac+1
    bne @done
    sec
    jmp mb_shift_carry
@done:
    clc
    rts

mb_add_half:
    lda #<mb_half
    ldy #>mb_half
    bra mb_add_mem
mb_half:
    .byte $80,0,0,0,0
mb_sub_mem:
    jsr mb_unpack_arg
mb_sub_arg:
    jsr mb_negate
    bra mb_add_arg
mb_add_mem:
    jsr mb_unpack_arg
mb_add_arg:
    lda mb_fac
    bne :+
    clc
    jmp mb_arg_to_fac
:
    lda mb_arg
    beq @done
    cmp mb_fac
    bcc @aligned_order
    ; Make FAC the operand with the larger exponent.
    ldx #6
@exchange:
    lda mb_fac,x
    ldy mb_arg,x
    sty mb_fac,x
    sta mb_arg,x
    dex
    bpl @exchange
@aligned_order:
    lda mb_fac
    sec
    sbc mb_arg
    ; The 32-bit mantissa and its eight guard bits all take part in alignment.
    cmp #40
    bcs @done
    tax
@align_bytes:
    cpx #8
    bcc @align_bits
    lda mb_arg+4
    sta mb_arg+mb_guard
    lda mb_arg+3
    sta mb_arg+4
    lda mb_arg+2
    sta mb_arg+3
    lda mb_arg+1
    sta mb_arg+2
    stz mb_arg+1
    txa
    sec
    sbc #8
    tax
    bra @align_bytes
@align_bits:
    cpx #0
    beq @combine
@align:
    lsr mb_arg+1
    ror mb_arg+2
    ror mb_arg+3
    ror mb_arg+4
    ror mb_arg+mb_guard
    dex
    bne @align
@combine:
    lda mb_fac+mb_sign_byte
    eor mb_arg+mb_sign_byte
    bmi @subtract
    clc
    lda mb_fac+mb_guard
    adc mb_arg+mb_guard
    sta mb_fac+mb_guard
    ldx #4
@add:
    lda mb_fac,x
    adc mb_arg,x
    sta mb_fac,x
    dex
    bne @add
    bcs mb_shift_carry
@done:
    clc
    rts
@subtract:
    sec
    lda mb_fac+mb_guard
    sbc mb_arg+mb_guard
    sta mb_fac+mb_guard
    ldx #4
@sub:
    lda mb_fac,x
    sbc mb_arg,x
    sta mb_fac,x
    dex
    bne @sub
    bcs @normalize
    jsr mb_negate
    sec
    lda #0
    sbc mb_fac+mb_guard
    sta mb_fac+mb_guard
    ldx #4
@complement:
    lda #0
    sbc mb_fac,x
    sta mb_fac,x
    dex
    bne @complement
@normalize:
    jsr mb_normal
    clc
    rts

mb_shift_carry:
    inc mb_fac
    beq @overflow
    ror mb_fac+1
    ror mb_fac+2
    ror mb_fac+3
    ror mb_fac+4
    ror mb_fac+mb_guard
    clc
    rts
@overflow:
    ; Preserve the nonzero exponent and expose overflow in carry.
    dec mb_fac
    sec
    rts

mb_mul_mem:
    jsr mb_unpack_arg
mb_mul_arg:
    lda mb_fac
    jeq @zero
    lda mb_arg
    jeq @zero
    clc
    adc mb_fac
    sta mb_exp_lo
    lda #0
    adc #0
    sta mb_exp_hi
    sec
    lda mb_exp_lo
    sbc #128
    sta mb_exp_lo
    bcs :+
    dec mb_exp_hi
:
    jsr mb_combine_sign
    ; Skip whole low zero bytes of the multiplier. Right justify the
    ; surviving bytes exactly as after those shifts of a zero accumulator.
    ldx #7
@clear:
    stz mb_product,x
    dex
    bpl @clear
    ldx #3
@trim:
    lda mb_arg+1,x
    bne @size
    dex
    bne @trim
@size:
    txa
    inc a
    asl
    asl
    asl
    sta mb_iteration
    ldy #3
@copy:
    lda mb_arg+1,x
    sta mb_product+4,y
    dey
    dex
    bpl @copy
@bit:
    lda mb_product+7
    lsr a
    bcc @shift
    clc
    .repeat 4, i
        lda mb_product+3-i
        adc mb_fac+4-i
        sta mb_product+3-i
    .endrepeat
@shift:
    .repeat 8, i
        ror mb_product+i
    .endrepeat
    dec mb_iteration
    bne @bit
    bit mb_product
    jmi mb_product_result
    jsr mb_decrement_exp
    ; One extra product bit must enter the guard byte on normalization.
    asl mb_product+5
    rol mb_product+4
    rol mb_product+3
    rol mb_product+2
    rol mb_product+1
    rol mb_product
    jmp mb_product_result
@zero:
    clc
    jmp mb_zero

mb_div_mem:
    jsr mb_unpack_arg
mb_div_arg:
    lda mb_fac
    bne :+
    sec
    rts
:
    lda mb_arg
    bne :+
    clc
    jmp mb_zero
:
    sec
    sbc mb_fac
    sta mb_exp_lo
    lda #0
    sbc #0
    sta mb_exp_hi
    clc
    lda mb_exp_lo
    adc #129
    sta mb_exp_lo
    bcc :+
    inc mb_exp_hi
:
    jsr mb_combine_sign
    ; A normalized divisor with no mantissa tail is a power of two.
    ; The general divider consumes 32 mantissa bits and ignores guards.
    lda mb_fac+2
    ora mb_fac+3
    ora mb_fac+4
    bne @general
    lda mb_fac+1
    cmp #$80
    bne @short
    ldx #3
@exact:
    lda mb_arg+1,x
    sta mb_product,x
    dex
    bpl @exact
    stz mb_product+4
    jmp mb_product_result

    ; Eight significant divisor bits. A holds the partial remainder,
    ; carry its ninth bit. Shift the numerator tail out of the same
    ; 40-bit register that receives the quotient (including guard).
@short:
    .repeat 3,i
        lda mb_arg+2+i
        sta mb_product+i
    .endrepeat
    stz mb_product+3
    stz mb_product+4
    ldx #40
    lda mb_arg+1
    cmp mb_fac+1
    bcs @take
    ; Drop the leading zero without consuming a quotient bit.
    inx
    dec mb_exp_lo
    ldy mb_exp_lo
    iny
    bne @shift
    dec mb_exp_hi
    bra @shift
@compare_byte:
    cmp mb_fac+1
    bcc @shift
@take:
    sbc mb_fac+1
    sec
@shift:
    .repeat 5,i
        rol mb_product+4-i
    .endrepeat
    rol a
    dex
    beq @short_done
    bcs @take
    bra @compare_byte
@short_done:
    jmp mb_product_result
@general:
    ldx #4
@clear:
    stz mb_product,x
    dex
    bpl @clear
    lda #40
    sta mb_iteration
    clc
@bit:
    bcs @subtract
    ldx #0
@compare:
    lda mb_arg+1,x
    cmp mb_fac+1,x
    bcc @quotient
    bne @subtract
    inx
    cpx #4
    bne @compare
@subtract:
    sec
    .repeat 4,i
        lda mb_arg+4-i
        sbc mb_fac+4-i
        sta mb_arg+4-i
    .endrepeat
    sec
@quotient:
    bcs @record
    lda mb_iteration
    cmp #40
    bne @zero_bit
    ; Skip the leading zero and preserve all 40 quotient bits.
    jsr mb_decrement_exp
    bra @next_bit
@zero_bit:
    clc
@record:
    rol mb_product+4
    rol mb_product+3
    rol mb_product+2
    rol mb_product+1
    rol mb_product
    dec mb_iteration
    beq mb_product_result
@next_bit:
    asl mb_arg+4
    rol mb_arg+3
    rol mb_arg+2
    rol mb_arg+1
    bra @bit

mb_combine_sign:
    lda mb_fac+mb_sign_byte
    eor mb_arg+mb_sign_byte
    sta mb_fac+mb_sign_byte
    rts
mb_decrement_exp:
    lda mb_exp_lo
    bne :+
    dec mb_exp_hi
:
    dec mb_exp_lo
    rts
mb_product_result:
    lda mb_exp_hi
    bmi @underflow
    bne @overflow
    lda mb_exp_lo
    beq @underflow
    sta mb_fac
    ldx #3
@mantissa:
    lda mb_product,x
    sta mb_fac+1,x
    dex
    bpl @mantissa
    lda mb_product+4
    sta mb_fac+mb_guard
    clc
    rts
@underflow:
    clc
    jmp mb_zero
@overflow:
    sec
    rts

; Convert FACC in place to a signed big-endian doubleword. The binary
; point is moved by an arithmetic shift so negative fractions floor.
mb_qint_native:
    php
    cld
    lda mb_fac
    beq @zero
    cmp #$81
    bcc @sign_fill
    ; R49 returns sign fill for magnitudes of 2^31 and above.
    cmp #$a0
    bcs @sign_fill
    lda #$a0
    sec
    sbc mb_fac
    tay
    bit mb_fac+mb_sign_byte
    bpl @shift
    ldx #4
    lda #0
    cmp mb_fac+mb_guard
@negate:
    lda #0
    sbc mb_fac,x
    sta mb_fac,x
    dex
    bne @negate
@shift:
    lda mb_fac+mb_sign_byte
    asl
    ror mb_fac+1
    ror mb_fac+2
    ror mb_fac+3
    ror mb_fac+4
    dey
    bne @shift
    bra @done
@sign_fill:
    lda mb_fac+mb_sign_byte
    asl
    lda #0
    sbc #0
    eor #$ff
    jsr @fill
@done:
    stz mb_fac+mb_guard
    plp
    clc
    rts
@zero:
    jsr @fill
    stz mb_fac+mb_guard
    plp
    sec
    rts
@fill:
    sta mb_fac+1
    sta mb_fac+2
    sta mb_fac+3
    sta mb_fac+4
    rts


.segment "BASIC_FCOMP"
; FCOMP compares FACC to a packed number at A/Y. Return -1, 0 or +1.
mb_fcomp_native:
    jsr mb_unpack_arg
    jmp mb_order

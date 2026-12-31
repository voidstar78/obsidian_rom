; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Decimal conversion follows Microsoft BASIC-M6502's FIN/FOUT strategy.
.segment "BASIC_CORE"
md_source = $f5
md_length = $f7
md_cursor = $f8
md_scale = $f9
md_exp = $fa
md_sign = $fb
md_flags = $fc
md_digit = $fd
md_dot = $fe
md_depth = $ff
md_buffer = $b600
md_digits = $b610

; Documented VAL_1: A length; X and Y are low and high source bytes.
mb_val:
    jsr mb_val_unrounded
    jmp mb_round
mb_val_unrounded:
    stx md_source
    sty md_source+1
    sta md_length
    stz md_cursor
    stz md_scale
    stz md_sign
    stz md_flags
    jsr mb_zero
    stz mb_arg
    stz mb_arg+1
    jsr md_get
    cmp #'-'
    bne :+
    inc md_sign
    bra @sign
:
    cmp #'+'
    bne @digit
@sign:
    inc md_cursor
@digit:
    jsr md_get
    cmp #'.'
    beq @point
    cmp #'E'
    beq @exponent
    jsr md_as_digit
    jcs @apply
    sta md_digit
    lda md_flags
    and #1
    beq :+
    dec md_scale
:
    ; Accumulate exact decimal prefixes in the idle ARG word. Keep
    ; scale handling unchanged. At 1000..9999 normalize once before
    ; processing another digit with the usual rounded operations.
    lda mb_fac
    bne @full
    lda mb_arg+1
    cmp #>1000
    bcc @small
    bne @flush
    lda mb_arg
    cmp #<1000
    bcs @flush
@small:
    asl mb_arg
    rol mb_arg+1
    lda mb_arg
    ldy mb_arg+1
    .repeat 2
        asl mb_arg
        rol mb_arg+1
    .endrepeat
    clc
    adc mb_arg
    sta mb_arg
    tya
    adc mb_arg+1
    sta mb_arg+1
    clc
    lda mb_arg
    adc md_digit
    sta mb_arg
    bcc @advance
    inc mb_arg+1
    bra @advance
@flush:
    lda mb_arg+1
    sta mb_fac+1
    lda mb_arg
    sta mb_fac+2
    lda #$90
    sta mb_fac
    jsr mb_normal
@full:
    jsr md_times_ten
    lda md_digit
    jsr mb_rounded_fac_to_arg_digit
@advance:
    inc md_cursor
    bra @digit
@point:
    lda md_flags
    and #1
    bne @apply
    inc md_flags
    inc md_cursor
    bra @digit
@exponent:
    stz md_exp
    inc md_cursor
    jsr md_get
    cmp #'-'
    bne :+
    lda #$80
    tsb md_flags
    bra @exp_sign
:
    cmp #'+'
    bne @exp_next
@exp_sign:
    inc md_cursor
@exp_next:
    jsr md_get
    jsr md_as_digit
    bcs @exp_done
    sta md_digit
    lda md_exp
    cmp #10
    bcs @limit
    asl
    asl
    clc
    adc md_exp
    asl
    clc
    adc md_digit
    bra @exp_store
@limit:
    lda #99
@exp_store:
    sta md_exp
    inc md_cursor
    bra @exp_next
@exp_done:
    lda md_exp
    bit md_flags
    bpl :+
    eor #$ff
    inc a
:
    clc
    adc md_scale
    sta md_scale
@apply:
    lda mb_fac
    bne @scale
    lda mb_arg+1
    sta mb_fac+1
    lda mb_arg
    sta mb_fac+2
    lda #$90
    sta mb_fac
    jsr mb_normal
@scale:
    lda md_scale
    beq @signed
    bmi @down
    jsr md_times_ten
    dec md_scale
    bra @scale
@down:
    jsr md_over_ten
    inc md_scale
    bra @scale
@signed:
    lda md_sign
    beq @done
    jsr mb_negate
@done:
    clc
    rts

md_get:
    ldy md_cursor
    cpy md_length
    bcs @end
    lda (md_source),y
    cmp #' '
    bne @done
    inc md_cursor
    bra md_get
@end:
    lda #0
@done:
    rts

md_as_digit:
    sec
    sbc #'0'
    cmp #10
    rts

mb_rounded_fac_to_arg_digit:
    pha
    jsr mb_rounded_fac_to_arg
    pla
    jsr mb_float
    jmp mb_add_arg
md_times_ten:
    ; Microsoft MUL10 rounds the source, forms 4*x+x, then doubles it.
    jsr mb_rounded_fac_to_arg
    lda mb_fac
    beq @done
    cmp #$fc
    bcs @overflow
    inc mb_arg
    inc mb_arg
    jsr mb_add_arg
    inc mb_fac
@done:
    clc
    rts
@overflow:
    sec
    rts
md_over_ten:
    jsr mb_rounded_fac_to_arg
    lda #<md_ten
    ldy #>md_ten
    jsr mb_unpack_fac
    jmp mb_div_arg
md_ten:
    .byte $84,$20,0,0,0
md_billion:
    .byte $9e,$6e,$6b,$28,0
; These thresholds are the MIT FOUT cutoffs.
md_low:
    .byte $9b,$3e,$bc,$1f,$fd
md_high:
    .byte $9e,$6e,$6b,$27,$fd

; Compare a positive FAC with a positive packed constant addressed by A/Y.
md_compare:
    jsr mb_unpack_arg
    ldx #0
@byte:
    lda mb_fac,x
    cmp mb_arg,x
    bne @done
    inx
    cpx #5
    bne @byte
@done:
    rts

mb_fout:
    lda #' '
    bit mb_fac+mb_sign_byte
    bpl :+
    lda #'-'
:
    sta md_buffer
    jsr mb_abs
    lda mb_fac
    bne @scale
    lda #'0'
    sta md_buffer+1
    stz md_buffer+2
    jmp md_result
@scale:
    stz md_scale
    cmp #$81
    bcs @upper
    lda #<md_billion
    ldy #>md_billion
    jsr mb_mul_mem
    lda #$f7
    sta md_scale
@upper:
    lda #<md_high
    ldy #>md_high
    jsr md_compare
    bcc @lower
    beq @integer
    jsr md_over_ten
    inc md_scale
    bra @upper
@lower:
    lda #<md_low
    ldy #>md_low
    jsr md_compare
    bcs @round
    jsr md_times_ten
    dec md_scale
    bra @lower
@round:
    jsr mb_add_half
@integer:
    lda #$a0
    sec
    sbc mb_fac
    tax
    beq @digits
@shift:
    lsr mb_fac+1
    ror mb_fac+2
    ror mb_fac+3
    ror mb_fac+4
    dex
    bne @shift
@digits:
    stz md_digit
    ldy #0
@place:
    ldx #'0'
@subtract:
    sec
    lda mb_fac+4
    sbc md_powers+3,y
    sta a:mb_prod_byte0
    lda mb_fac+3
    sbc md_powers+2,y
    sta a:mb_prod_byte1
    lda mb_fac+2
    sbc md_powers+1,y
    sta a:mb_prod_byte2
    lda mb_fac+1
    sbc md_powers,y
    bcc @save
    sta mb_fac+1
    lda a:mb_prod_byte2
    sta mb_fac+2
    lda a:mb_prod_byte1
    sta mb_fac+3
    lda a:mb_prod_byte0
    sta mb_fac+4
    inx
    bra @subtract
@save:
    phx
    ldx md_digit
    pla
    sta md_digits,x
    inc md_digit
    iny
    iny
    iny
    iny
    cpy #36
    bne @place

    stz md_flags
    lda md_scale
    clc
    adc #9
    sta md_dot
    cmp #$ff
    beq @layout
    cmp #10
    bcc @layout
    inc md_flags
    lda #1
    sta md_dot
@layout:
    ldx #1
    ldy #0
    lda md_dot
    cmp #$ff
    beq @leading_zero
    cmp #0
    bne @emit
    bra @point
@leading_zero:
    lda #'.'
    sta md_buffer,x
    inx
    lda #'0'
    sta md_buffer,x
    inx
    bra @emit
@point:
    lda #'.'
    sta md_buffer,x
    inx
@emit:
    lda md_digits,y
    sta md_buffer,x
    inx
    iny
    cpy #9
    beq @trim
    cpy md_dot
    bne @emit
    bra @point
@trim:
    lda md_dot
    cmp #9
    beq @terminate
@trim_zero:
    lda md_buffer-1,x
    cmp #'0'
    bne @trim_point
    dex
    bra @trim_zero
@trim_point:
    cmp #'.'
    bne @suffix
    dex
@suffix:
    lda md_flags
    beq @terminate
    lda #'E'
    sta md_buffer,x
    inx
    lda md_scale
    clc
    adc #8
    bpl @positive
    eor #$ff
    inc a
    ldy #'-'
    bra @exp_digits
@positive:
    ldy #'+'
@exp_digits:
    pha
    tya
    sta md_buffer,x
    pla
    inx
    ldy #'0'
    sec
@tens:
    sbc #10
    bcc @ones
    iny
    bra @tens
@ones:
    pha
    tya
    sta md_buffer,x
    pla
    inx
    adc #'0'+10
    sta md_buffer,x
    inx
@terminate:
    stz md_buffer,x
md_result:
    lda #<md_buffer
    ldy #>md_buffer
    rts

mb_prod_byte0 = mb_product
mb_prod_byte1 = mb_product+1
mb_prod_byte2 = mb_product+2

.macro md_big number
    .byte (number >> 24) & $ff,(number >> 16) & $ff,(number >> 8) & $ff,number & $ff
.endmacro
md_powers:
    md_big 100000000
    md_big 10000000
    md_big 1000000
    md_big 100000
    md_big 10000
    md_big 1000
    md_big 100
    md_big 10
    md_big 1

; X indexes the BASIC source. A statement containing SQR can also use
; numeric atoms from the legacy evaluator.
dp_position = $b60f

.macro dp_push
    ldx #0
:
    lda mb_fac,x
    pha
    inx
    cpx #7
    bne :-
.endmacro
.macro dp_pull
    ; DEX/BPL preserves the recursive parse result in carry.
    ldx #6
:
    pla
    sta mb_arg,x
    dex
    bpl :-
.endmacro

print_mbf_rom:
    stx dp_position
    stz md_depth
    jsr dp_numeric_expression
    bcs @done
    jsr dp_peek
    cmp #0
    beq @format
    cmp #','
    beq @format
    cmp #';'
    bne @failed
@format:
    ldx dp_position
    phx
    jsr mb_fout
    plx
    clc
@done:
    rts
@failed:
    sec
    rts

dp_numeric_expression:
    bit basic_packed_mode
    bmi @mixed
    jmp dp_sum
@mixed:
    lda if_expression
    pha
    lda #1
    sta if_expression
    jsr mb_if_or
    pla
    sta if_expression
    rts

rom_gate dp_call_legacy_atom, num_factor, 0

dp_variable_or_legacy:
    phx
    jsr decimal_variable
    plx
    bcc dp_legacy_atom_done
    inc md_depth
dp_mixed_atom:
    bit basic_packed_mode
    bmi :+
    lda fn_busy
    beq @failed
:
    lda md_depth
    pha
    lda num_depth
    pha
    jsr dp_call_legacy_atom
    pla
    sta num_depth
    pla
    sta md_depth
    bcs @failed
    stx dp_position
    jsr mb_from_legacy
    jmp decimal_factor_success
@failed:
    jmp decimal_factor_failed
dp_legacy_atom_done:
    rts

; A legacy statement consumer still receives Q24.16. Parse and calculate
; the math function in FAC and only convert its result at that boundary.
dp_expression_from_legacy:
    lda #0
    bra dp_parse_from_legacy
dp_math_from_legacy:
    lda #1
dp_parse_from_legacy:
    tay
    jsr keyword_call_num_enter_depth
    bcs @done
    lda num_depth
    pha
    lda dp_position
    pha
    lda md_depth
    pha
    stx dp_position
    stz md_depth
    cpy #0
    beq @expression
    jsr dp_factor
    bra @restore
@expression:
    jsr dp_numeric_expression
@restore:
    ldx dp_position
    pla
    sta md_depth
    pla
    sta dp_position
    pla
    sta num_depth
    dec num_depth
    bcs @done
    phx
    jsr mb_to_legacy
    plx
@done:
    rts

dp_peek:
    ldx dp_position
    bit basic_packed_mode
    bvs @resident
    lda basic_line,x
    bra @space
@resident:
    txa
    tay
    lda (basic_pointer),y
    cmp #$AA
    bcc @space
    cmp #$AF
    bcs @space
    tay
    lda dp_token_operators-$AA,y
@space:
    cmp #' '
    bne @done
    inc dp_position
    bra dp_peek
@done:
    rts

dp_token_operators: .byte "+-*/^"
rom_gate dp_resident_factor, operand_packed_factor, 11

dp_sum:
    jsr dp_term
    bcs @done
    bra @check           ; lower level already peeked past whitespace
@next:
    jsr dp_peek
@check:
    cmp #'+'
    beq @operation
    cmp #'-'
    bne @return
@operation:
    jsr mb_round
    bcc @digit
@overflow:
    jmp dp_math_overflow
@parse:
    dp_push
    jsr dp_peek
    pha
    inc dp_position
    jsr dp_term
    pla
    tay
    dp_pull
    bcs @done
    cpy #'-'
    beq @minus
@add:
    jsr mb_add_arg
    bcc @next
    bra @overflow
@minus:
    jsr mb_sub_arg
    bcc @next
    bra @overflow
@return:
    clc
@done:
    rts

@digit:
    bit basic_packed_mode
    bvs @parse
    ; A terminal nonzero digit is an exact, complete term. Leave the
    ; rounded left operand in FAC and put the signed digit in ARG.
    ; Defer spaces, exponents, powers and products to the full parser.
    ldx dp_position
    lda basic_line+1,x
    beq @parse
    ldy basic_line+2,x
    beq @bounded
    cpy #')'
    bne @parse
@bounded:
    ldy md_depth
    cpy #8
    bcs @parse
    sec
    sbc #'1'
    cmp #9
    bcs @letter
    tay
    lda dp_small_exponents+1,y
    sta mb_arg
    lda dp_small_mantissas+1,y
    sta mb_arg+1
    ldx #4
:
    stz mb_arg+2,x
    dex
    bpl :-
    bra @sign
@letter:
    ; For a terminal scalar, load ARG directly without spilling FAC.
    ; Fall back on first reference so normal allocation rules still apply.
    sbc #'A'-'1'
    cmp #26
    bcs @parse
    ldy fn_busy
    bne @parse
    tay
    open_variable_index
    lda scalar_high,y
    bne @load
    close_variable_index
    jmp @parse
@load:
    ldx scalar_low,y
    tay
    close_variable_index
    txa
    jsr mb_unpack_arg
@sign:
    jsr dp_peek
    cmp #'-'
    bne :+
    lda mb_arg
    beq :+
    lda #$80
    eor mb_arg+mb_sign_byte
    sta mb_arg+mb_sign_byte
:
    inx
    inx
    stx dp_position
    jmp @add

dp_term:
    jsr dp_power
    bcs @done
    bra @check           ; lower level already peeked past whitespace
@next:
    jsr dp_peek
@check:
    cmp #'*'
    beq @operation
    cmp #'/'
    bne @return
@operation:
    jsr mb_round
    bcs dp_math_overflow
    dp_push
    jsr dp_peek
    pha
    inc dp_position
    jsr dp_power
    pla
    tay
    dp_pull
    bcs @done
    cpy #'/'
    beq @divide
    jsr mb_mul_arg
    bcc @next
    bra dp_math_overflow
@divide:
    lda mb_fac
    beq dp_math_divzero
    jsr mb_div_arg
    bcc @next
    bra dp_math_overflow
@return:
    clc
@done:
    rts

dp_math_divzero:
    lda #error_division_by_zero
    bra dp_math_error
dp_math_overflow:
    lda #error_overflow
dp_math_error:
    sta num_error
    sec
    rts

dp_power:
    jsr dp_factor
    bcs @done
@next:
    jsr dp_peek
    cmp #'^'
    bne @return
    jsr mb_round
    bcs dp_math_overflow
    dp_push
    inc dp_position
    jsr dp_factor
    dp_pull
    bcs @done
    jsr mb_power_arg
    bcc @next
@done:
    rts
@return:
    clc
    rts

dp_factor:
    inc md_depth
    lda md_depth
    cmp #9
    jcs decimal_factor_failed
    jsr dp_peek
    bit basic_packed_mode
    jvs dp_resident_factor
    ; Existing single-letter scalar followed by an unambiguous
    ; delimiter. Leave arrays, suffixes and active FN bindings alone.
    cmp #'A'
    bcc @general
    cmp #'Z'+1
    bcs @general
    ldy fn_busy
    bne @general
    ldy basic_line+1,x
    beq @plain
    cpy #')'
    bcc @general
    cpy #'0'
    bcs @general
@plain:
    sec
    sbc #'A'
    tay
    open_variable_index
    lda scalar_high,y
    beq @missing
    ldx scalar_low,y
    tay
    close_variable_index
    txa
    jsr mb_unpack_fac
    inc dp_position
    jmp decimal_factor_success
@missing:
    close_variable_index
    lda basic_line,x
@general:
    cmp #'0'
    bcc :+
    cmp #'9'+1
    jcc @literal
:
    cmp #'('
    jeq @parens
    cmp #'-'
    jeq @unary
    cmp #'+'
    jeq @unary
    cmp #'$'
    jeq dp_hex
    cmp #'%'
    jeq dp_mixed_atom
    cmp #'S'
    beq @packed_function
    cmp #'C'
    beq @packed_function
    cmp #'T'
    beq @packed_function
    cmp #'L'
    beq @packed_function
    cmp #'E'
    beq @packed_function
    cmp #'A'
    jne @try_fn
@packed_function:
    ; All packed function names have three letters and an opening
    ; parenthesis. Avoid scanning the table for ordinary variables.
    lda basic_line+3,x
    cmp #'('
    jne @variable
    phx
    jsr math_match_function_keyword_rom
    plx
    jcs @variable
    cpy #6                ; ABS
    beq @matched
    cpy #math_sqr_offset
    jcc @variable
    cpy #math_peek_offset
    jcs @variable
@matched:
    tya
@math_argument:
    pha
    txa
    clc
    adc #4
    sta dp_position
    jsr mb_if_or
    bcs @math_argument_error
    jsr dp_peek
    cmp #')'
    bne @math_argument_error
    inc dp_position
    pla
    cmp #math_sin_offset
    beq @sine
    cmp #math_cos_offset
    beq @cosine
    cmp #math_atn_offset
    beq @arctangent
    cmp #math_tan_offset
    beq @tangent
    cmp #math_log_offset
    beq @logarithm
    cmp #math_exp_offset
    beq @exponential
    cmp #math_sqr_offset
    bne @absolute
    jsr mb_sqr
    jcs decimal_factor_failed
    jmp decimal_factor_success
@math_argument_error:
    pla
    jmp decimal_factor_failed
@absolute:
    jsr mb_abs
    jmp decimal_factor_success
@sine:
    jsr mb_sin
    jmp decimal_factor_success
@cosine:
    jsr mb_cos
    jmp decimal_factor_success
@logarithm:
    jsr mb_log
    bra @checked
@exponential:
    jsr mb_exp
    bra @checked
@tangent:
    jsr mb_tan
@checked:
    jcs decimal_factor_failed
    jmp decimal_factor_success
@arctangent:
    jsr mb_atn
    jmp decimal_factor_success
@try_fn:
    cmp #'F'
    bne @try_int
    lda basic_line+1,x
    cmp #'N'
    bne @variable
    jsr dp_fn
    jcs decimal_factor_failed
    jmp decimal_factor_success
@try_int:
    cmp #'I'
    bne @try_val
    lda basic_line+1,x
    cmp #'N'
    bne @int_variable
    lda basic_line+2,x
    cmp #'T'
    bne @int_variable
    lda basic_line+3,x
    cmp #'('
    bne @int_variable
    txa
    clc
    adc #4
    sta dp_position
    jsr dp_sum
    jcs decimal_factor_failed
    jsr dp_peek
    cmp #')'
    jne decimal_factor_failed
    inc dp_position
    jsr mb_floor_fac
    jcs decimal_factor_failed
    jmp decimal_factor_success
@int_variable:
    jmp dp_variable_or_legacy
@try_val:
    cmp #'V'
    bne :+
    lda basic_line+1,x
    cmp #'A'
    bne @variable
    lda basic_line+2,x
    cmp #'L'
    beq @val
    bra @variable
:
    cmp #'A'
    bcc :+
    cmp #'Z'+1
    jcc dp_variable_or_legacy
:
    cmp #'.'
    jne decimal_factor_failed
    bra @literal
@variable:
    jmp dp_variable_or_legacy
@literal:
    jsr dp_exact_small_literal
    jcc decimal_factor_success
    lda #$ff
    sec
    sbc dp_position
    ldx dp_position
    ldy #>basic_line
    jsr mb_val_unrounded
    lda md_cursor
    clc
    adc dp_position
    sta dp_position
    jmp decimal_factor_success
@parens:
    inc dp_position
    lda if_expression
    beq @arithmetic_group
    jsr mb_if_or
    bra @group_end
@arithmetic_group:
    jsr dp_sum
@group_end:
    bcs decimal_factor_failed
    jsr dp_peek
    cmp #')'
    bne decimal_factor_failed
    inc dp_position
    jmp decimal_factor_success
@unary:
    pha
    inc dp_position
    jsr dp_power
    pla
    bcs decimal_factor_failed
    cmp #'-'
    bne decimal_factor_success
    jsr mb_negate
    jmp decimal_factor_success
@val:
    lda basic_line+3,x
    cmp #'('
    bne decimal_factor_failed
    lda basic_line+4,x
    cmp #'"'
    beq @string
    bit basic_packed_mode
    bpl decimal_factor_failed
@string:
    lda num_depth
    pha
    lda md_depth
    pha
    jsr val_copy_operand
    tay
    pla
    sta md_depth
    pla
    sta num_depth
    bcs decimal_factor_failed
    stx dp_position
    cpy #0
    beq @decimal_val
    lda val_buffer
    cmp #'+'
    beq @signed_radix
    cmp #'-'
    bne @radix_check
@signed_radix:
    lda val_buffer+1
@radix_check:
    cmp #'$'
    beq @radix
    cmp #'%'
    bne @decimal_val
@radix:
    tya
    jsr val_parse_legacy
    jsr mb_from_legacy
    bra decimal_factor_success
@decimal_val:
    tya
    ldx #<val_buffer
    ldy #>val_buffer
    jsr mb_val
decimal_factor_success:
    dec md_depth
    clc
    rts
decimal_factor_failed:
    dec md_depth
    sec
    rts

; Exact common literals can bypass FIN. Look past spaces before committing
; because FIN accepts spaces inside numbers. Digits, a point or E after
; the candidate require the full converter.
dp_exact_small_literal:
    lda basic_line,x
    cmp #'.'
    beq @point
    sec
    sbc #'0'
    cmp #10
    bcs @fallback
    tay
    bne @integer
    lda basic_line+1,x
    cmp #'.'
    bne @integer
    inx
@point:
    lda basic_line+1,x
    cmp #'5'
    bne @fallback
    ldy #10
    inx
@integer:
    inx
    jsr bank4_basic_spaces
    cmp #'.'
    beq @fallback
    cmp #'E'
    beq @fallback
    sec
    sbc #'0'
    cmp #10
    bcc @fallback
    stx dp_position
    ldx #4
:
    stz mb_fac+2,x
    dex
    bpl :-
    lda dp_small_exponents,y
    sta mb_fac
    lda dp_small_mantissas,y
    sta mb_fac+1
    clc
    rts
@fallback:
    sec
    rts

dp_small_exponents:
    .byte 0,$81,$82,$82,$83,$83,$83,$83,$84,$84,$80
dp_small_mantissas:
    .byte 0,$80,$80,$c0,$80,$a0,$c0,$e0,$80,$90,$80

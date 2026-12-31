; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Ordinary variable records use the public five-byte packed format.
; The compatibility conversions serve existing fixed-point consumers.
.segment "BASIC_CORE"
.segment "CODE"
rom_gate wide_hex, wide_hex_rom, 4
rom_gate wide_binary, wide_binary_rom, 4
rom_gate num_radix, num_radix_rom, 4
.segment "BASIC_CORE"

.segment "CODE"
.macro restore_assignment_target
    pla
    sta var_integer
    pla
    sta var_pointer+1
    pla
    sta var_pointer
.endmacro

; Integer assignments and unsupported packed expressions continue here.
variable_assignment_rhs:
    lda var_pointer
    pha
    lda var_pointer+1
    pha
    lda var_integer
    pha
    jsr num_statement_value
    restore_assignment_target
    bcs @invalid
    jmp var_write
@invalid:
    rts

.segment "BASIC_CORE"
; The packed evaluator now resolves variables within this ROM bank.
decimal_var_reference:
    stz num_depth
    lda #1
    sta value_name_context
    jsr var_reference_ext_rom
    stz value_name_context
    rts

.segment "BASIC_CORE"
decimal_variable:
    jsr fn_read_formal
    jcc decimal_factor_success
    lda fn_busy
    beq :+
    phx
    jsr math_match_function_keyword_rom
    bcs @fn_no_math
    cpy #math_peek_offset
    bcs @fn_no_math
    pla
    jmp fn_math_factor
@fn_no_math:
    plx
:
    ; Built-in functions and system variables remain with the legacy
    ; evaluator. Admit one- and two-character names and array suffixes.
    phx
    inx
    jsr decimal_name_boundary
    plx
    bcs @resolve
    lda basic_line+1,x
    cmp #'0'
    bcc @resolve
    cmp #'9'+1
    bcc @second
    cmp #'A'
    bcc @resolve
    cmp #'Z'+1
    bcs @resolve
@second:
    phx
    inx
    inx
    jsr decimal_name_boundary
    plx
    bcs @system
    lda basic_line+2,x
    cmp #'0'
    bcc @system
    cmp #'9'+1
    jcc decimal_factor_failed
    cmp #'A'
    bcc @system
    cmp #'Z'+1
    jcc decimal_factor_failed
@system:
    lda basic_line,x
    cmp #'T'
    beq @time
    cmp #'S'
    beq @status
    cmp #'M'
    beq @mouse
    bra @resolve
@time:
    lda basic_line+1,x
    cmp #'I'
    jeq dp_ti
    bra @resolve
@status:
    lda basic_line+1,x
    cmp #'T'
    jeq decimal_factor_failed
    bra @resolve
@mouse:
    lda basic_line+1,x
    cmp #'X'
    jeq decimal_factor_failed
    cmp #'Y'
    jeq decimal_factor_failed
    cmp #'B'
    jeq decimal_factor_failed
@resolve:
    jsr decimal_var_reference
    jcs decimal_factor_failed
    lda basic_line,x
    cmp #'$'
    jeq decimal_factor_failed
    stx dp_position
    bit var_integer
    bmi @integer
    jsr mb_read_slot
    jmp decimal_factor_success
@integer:
    ldy #0
    lda (var_pointer),y
    sta num_value+1
    iny
    lda (var_pointer),y
    sta num_value
    stz num_fraction
    stz num_fraction+1
    lda num_value+1
    bpl :+
    lda #$ff
    bra :++
:
    lda #0
:
    sta num_wide
    jsr mb_from_legacy
    jmp decimal_factor_success

mb_assignment:
    stx dp_position
    jsr bank4_basic_spaces
    cmp #'R'
    bne @normal
    jsr mb_try_rnd_assignment
    bcc @done
@normal:
    stz md_depth
    jsr dp_numeric_expression
    bcs @done
    jsr dp_peek
    cmp #1
@done:
    rts

; Only advance the RNG after matching a complete assignment.
; Other seed and expression forms use the general parser.
mb_try_rnd_assignment:
    lda basic_line+1,x
    cmp #'N'
    bne @miss
    lda basic_line+2,x
    cmp #'D'
    bne @miss
    inx
    inx
    inx
    jsr bank4_basic_spaces
    cmp #'('
    bne @miss
    inx
    jsr bank4_basic_spaces
    cmp #'0'
    beq @argument
    cmp #'.'
    bne @miss
@argument:
    inx
    jsr bank4_basic_spaces
    cmp #')'
    bne @miss
    inx
    jsr bank4_basic_spaces
    cmp #0
    bne @miss
    jsr math_rng_clock
    jsr mb_zero
    ; For state / 65536, start with a two-byte mantissa at exponent 128.
    lda #$80
    sta mb_fac
    lda num_fraction+1
    sta mb_fac+1
    lda num_fraction
    sta mb_fac+2
    jsr mb_normal
    clc
    rts
@miss:
    sec
    rts

mb_read_data:
    bit data_type
    bmi @fallback
    lda data_end
    sec
    sbc data_begin
    pha
    clc
    lda basic_pointer
    adc data_begin
    tax
    lda basic_pointer+1
    adc #0
    tay
    pla
    jsr mb_val
    lda md_cursor
    cmp md_length
    bne @fallback
    lda data_target
    sta var_pointer
    lda data_target+1
    sta var_pointer+1
    jmp mb_write_slot
@fallback:
    sec
    rts

mb_read_slot:
    lda var_pointer
    ldy var_pointer+1
    jmp mb_unpack_fac
mb_legacy_to_slot:
    phx
    jsr mb_from_legacy
    bra mb_write_slot_saved_x
mb_write_slot:
    phx
mb_write_slot_saved_x:
    ldx var_pointer
    ldy var_pointer+1
    jsr mb_pack
    plx
    clc
    rts

mb_from_legacy:
    lda #$98
    sta mb_fac
    stz mb_fac+mb_sign_byte
    lda num_wide
    sta mb_fac+1
    lda num_value+1
    sta mb_fac+2
    lda num_value
    sta mb_fac+3
    lda num_fraction+1
    sta mb_fac+4
    lda num_fraction
    sta mb_fac+mb_guard
    lda mb_fac+1
    bpl @normalize
    lda #$80
    sta mb_fac+mb_sign_byte
    sec
    lda #0
    sbc mb_fac+mb_guard
    sta mb_fac+mb_guard
    ldx #4
@negative:
    lda #0
    sbc mb_fac,x
    sta mb_fac,x
    dex
    bne @negative
@normalize:
    jmp mb_normal

mb_slot_to_legacy:
    phx
    jsr mb_read_slot
    jsr mb_to_legacy
    plx
    rts

mb_to_legacy:
    stz mb_product
    ldx #4
@mantissa:
    lda mb_fac,x
    sta mb_product,x
    dex
    bne @mantissa
    lda mb_fac
    cmp #105
    jcc @zero
    cmp #$99
    jcs @range
    sec
    sbc #$90
    beq @signed
    bmi @right
    tax
@left:
    asl mb_product+4
    rol mb_product+3
    rol mb_product+2
    rol mb_product+1
    rol mb_product
    dex
    bne @left
    bra @signed
@right:
    tax
@byte_shift:
    cpx #0
    beq @signed
    cpx #$f9
    bcs @remaining
    lda mb_product+3
    sta mb_product+4
    lda mb_product+2
    sta mb_product+3
    lda mb_product+1
    sta mb_product+2
    lda mb_product
    sta mb_product+1
    stz mb_product
    txa
    clc
    adc #8
    tax
    bra @byte_shift
@remaining:
    cpx #0
    beq @signed
@shift:
    lsr mb_product
    ror mb_product+1
    ror mb_product+2
    ror mb_product+3
    ror mb_product+4
    inx
    bne @shift
@signed:
    bit mb_fac+mb_sign_byte
    bmi @negative
    lda mb_product
    bmi @range
    bra @write
@negative:
    sec
    ldx #4
@complement:
    lda #0
    sbc mb_product,x
    sta mb_product,x
    dex
    bpl @complement
    lda mb_product
    bmi @write
    ora mb_product+1
    ora mb_product+2
    ora mb_product+3
    ora mb_product+4
    bne @range
@write:
    lda mb_product
    sta num_wide
    lda mb_product+1
    sta num_value+1
    lda mb_product+2
    sta num_value
    lda mb_product+3
    sta num_fraction+1
    lda mb_product+4
    sta num_fraction
    clc
    rts
@zero:
    stz num_wide
    stz num_value
    stz num_value+1
    stz num_fraction
    stz num_fraction+1
    clc
    rts
@range:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

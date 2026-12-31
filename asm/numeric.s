; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

num_value = numeric_state+$00
num_left = numeric_state+$02
num_result = numeric_state+$04
num_twice = numeric_state+$06
num_digit = numeric_state+$08
num_started = numeric_state+$09
num_operation = numeric_state+$0a
num_sign = numeric_state+$0b
num_error = numeric_state+$0c
num_depth = numeric_state+$0d
num_fraction = numeric_state+$0e
num_left_fraction = $b700

; Save one recursive operand and restore it even if the RHS fails.
.macro num_push_left
    lda num_wide
    pha
    lda num_fraction+1
    pha
    lda num_fraction
    pha
    lda num_value+1
    pha
    lda num_value
    pha
.endmacro
.macro num_pull_left
    pla
    sta num_left
    pla
    sta num_left+1
    pla
    sta num_left_fraction
    pla
    sta num_left_fraction+1
    pla
    sta num_left_wide
.endmacro

.segment "CODE"
num_clear_variables:
    open_variable_index
    lda #0
    ldy #0
@clear:
    sta scalar_high,y
    sta var_name1,y
    sta var_array_page,y
    iny
    bne @clear
    close_variable_index
    jsr string_arrays_clear
    ; ST belongs to the I/O session and survives RUN, CLR and edits.
    jsr storage_reset
    rts

.segment "CODE"
num_statement_value:
    stz num_depth
    jsr num_expression
    bcs @done
    jsr basic_spaces
    cmp #1                 ; C clear only on NUL.
@done:
    rts

; sum := term { ("+"|"-") term }
num_sum:
    jsr num_term
    jcs @done
@next:
    jsr basic_spaces
    cmp #'+'
    beq @operand
    cmp #'-'
    jne @success
@operand:
    tay
    num_push_left
    phy
    inx
    jsr num_term
    ply
    num_pull_left
    bcs @done
    cpy #'-'
    beq @subtract
    clc
    lda num_left_fraction
    adc num_fraction
    sta num_fraction
    lda num_left_fraction+1
    adc num_fraction+1
    sta num_fraction+1
    lda num_left
    adc num_value
    sta num_value
    lda num_left+1
    adc num_value+1
    sta num_value+1
    lda num_left_wide
    adc num_wide
    sta num_wide
    bra @next
@subtract:
    sec
    lda num_left_fraction
    sbc num_fraction
    sta num_fraction
    lda num_left_fraction+1
    sbc num_fraction+1
    sta num_fraction+1
    lda num_left
    sbc num_value
    sta num_value
    lda num_left+1
    sbc num_value+1
    sta num_value+1
    lda num_left_wide
    sbc num_wide
    sta num_wide
    jmp @next
@success:
    clc
@done:
    rts

; term := factor { ("*"|"/") factor }
num_term:
    jsr num_factor
    bcs @done
@next:
    jsr basic_spaces
    cmp #'*'
    beq @operand
    cmp #'/'
    bne @success
@operand:
    tay
    num_push_left
    phy
    inx
    jsr num_factor
    ply
    num_pull_left
    bcs @done
    cpy #'/'
    beq @divide
    jsr wide_multiply
    bcc @next
    bra @done
@divide:
    jsr wide_divide
    bcc @next
    bra @done
@success:
    clc
@done:
    rts

.segment "CODE"
; factor := decimal | single letter | "(" expression ")" | unary +/-
num_factor:
    jsr basic_spaces
    cmp #'('
    jeq @group
    cmp #'+'
    jeq @positive
    cmp #'-'
    jeq @negative
    cmp #'$'
    jeq wide_hex
    cmp #'%'
    jeq wide_binary
    cmp #'A'
    jcc @decimal
    cmp #'Z'+1
    jcs num_extended_factor
    ; I2CPEEK is the exception to the two-letter function prefix.
    cmp #'I'
    bne :+
    lda basic_line+1,x
    cmp #'2'
    bne :+
    jmp basic_i2c_peek
:
    ; Other function and system names begin with two letters. For a simple
    ; variable, skip the function probes in BASIC ROM.
    lda basic_line+1,x
    cmp #'A'
    bcc @direct
    cmp #'Z'+1
    bcc @two
@direct:
    jmp read_value_variable
@two:
    ; Two-letter names cannot start a longer function when followed
    ; by punctuation. Keep system variables and mouse reads on the
    ; existing path. var_name still checks reserved pairs and suffixes.
    lda basic_line+2,x
    cmp #'A'
    bcs @probe
    lda basic_line,x
    cmp #'M'
    bne @system_check
@probe:
    jsr storage_function
    jcc wide_narrow
    jne @invalid
    jsr keyword_function
    jcc @return
    jne @invalid
    jsr math_match_function
    jcc wide_function
    lda basic_line,x
    cmp #'M'
    bne @system_check
    jsr math_mwheel
    jcc wide_narrow
    jsr basic_mouse_value
    jcc wide_narrow
    lda basic_line,x
@system_check:
    cmp #'S'
    bne @time
    lda basic_line+1,x
    cmp #'T'
    bne @variable
    lda basic_io_status
    sta num_value
    stz num_value+1
    bpl @system
    dec num_value+1
    bra @system
@time:
    cmp #'T'
    bne @variable
    lda basic_line+1,x
    cmp #'I'
    bne @variable
    lda basic_jiffy
    sta num_value
    lda basic_jiffy+1
    sta num_value+1
@system:
    stz num_fraction
    stz num_fraction+1
    inx
    inx
    clc
    jmp wide_narrow
@variable:
    jmp read_value_variable
@group:
    jsr num_enter_depth
    jcs @return
    inx
    jsr num_expression
    dec num_depth
    jcs @return
    jsr basic_spaces
    cmp #')'
    jne @invalid
    inx
    jmp @valid
@positive:
    inx
    jmp num_factor
@negative:
    jsr num_enter_depth
    jcs @return
    inx
    jsr num_factor
    dec num_depth
    jcs @return
    jmp wide_negate
@decimal:
    jmp num_line_decimal

@valid:
    clc
@return:
    rts
@invalid:
    sec
    rts

num_enter_depth:
    lda num_depth
    cmp #16
    bcs @limit
    inc num_depth
@limit:
    rts

num_negate_value:
    sec
    lda #0
    sbc num_fraction
    sta num_fraction
    lda #0
    sbc num_fraction+1
    sta num_fraction+1
    lda #0
    sbc num_value
    sta num_value
    lda #0
    sbc num_value+1
    sta num_value+1
    clc
    rts

; Convert the decimal tail from right to left: (fraction + digit) / 10.
; The low 16 bits of a two's-complement product use the same unsigned shifts.
num_multiply:
    stz num_result
    stz num_result+1
    ldy #16
@bit:
    lsr num_value+1
    ror num_value
    bcc @shift
    clc
    lda num_result
    adc num_left
    sta num_result
    lda num_result+1
    adc num_left+1
    sta num_result+1
@shift:
    asl num_left
    rol num_left+1
    dey
    bne @bit
    lda num_result
    sta num_value
    lda num_result+1
    sta num_value+1
    rts

; Signed restoring division. Magnitudes are 0..32768.

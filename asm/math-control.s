; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Packed FOR frames and numeric IF comparisons.
.segment "CODE"
rom_gate basic_for, mb_for, 4
rom_gate mb_if_gate, mb_if_condition, 4

if_numeric_condition:
    phx
    jsr mb_if_gate
    bcs @legacy
    pla
    rts
@legacy:
    plx
    jmp num_expression

.segment "BASIC_CORE"
.segment "CODE"
rom_gate basic_next_loop, mb_next, 4

.segment "BASIC_CORE"

.segment "CODE"
control_boundary:
    lda basic_line,x
    jmp basic_name_boundary

.segment "BASIC_CORE"
mb_for:
    lda loop_depth
    cmp #loop_max*loop_stride
    jcs control_error
    jsr loop_spaces
    jsr var_name
    jcs control_error
    bit var_key1
    jmi control_error
    jsr pin_numeric_slot
    sty loop_variable
    jsr loop_spaces
    cmp #'='
    jne control_error
    inx
    lda #1
    jsr control_value
    jcs control_error
    phx
    ldx #<loop_initial
    ldy #>loop_initial
    jsr mb_pack
    plx
    jsr loop_spaces
    cmp #'T'
    jne control_error
    inx
    lda basic_line,x
    cmp #'O'
    jne control_error
    inx
    lda #2
    jsr control_value
    jcs control_error
    lda #frame_limit
    jsr pack_loop_field
    jsr loop_spaces
    cmp #0
    beq @default_step
    ldy #0
@step_word:
    lda basic_line,x
    cmp mb_step_word,y
    jne control_error
    inx
    iny
    cpy #4
    bne @step_word
    lda #0
    jsr control_value
    jcs control_error
    jsr loop_spaces
    cmp #0
    jne control_error
    bra @step
@default_step:
    lda #1
    jsr mb_float
@step:
    lda #frame_step
    jsr pack_loop_field
    ldy loop_variable
    jsr scalar_address_fast
    bcs control_error
    lda #<loop_initial
    ldy #>loop_initial
    jsr mb_unpack_fac
    jsr mb_write_slot
    ldy loop_depth
    lda loop_variable
    sta loop_stack,y
    lda basic_candidate
    sta loop_stack+frame_line,y
    lda basic_candidate+1
    sta loop_stack+frame_line+1,y
    lda basic_separator
    clc
    adc basic_more
    sta loop_stack+frame_resume,y
    tya
    clc
    adc #loop_stride
    sta loop_depth
    clc
    rts

pack_loop_field:
    phx
    clc
    adc loop_depth
    tax
    ldy #>loop_stack
    jsr mb_pack
    plx
    rts

control_value:
    sta loop_delimiter
    phx
    stx dp_position
    stz md_depth
    jsr dp_sum
    bcs @legacy
    jsr dp_peek
    cmp #0
    beq @success
    cmp #'T'
    beq @success
    cmp #'S'
    bne @legacy
@success:
    pla
    stz loop_delimiter
    clc
    rts
@legacy:
    plx
    stz num_depth
    jsr keyword_call_num_expression
    stz loop_delimiter
    bcs @done
    phx
    jsr mb_from_legacy
    plx
    clc
@done:
    rts

control_error:
    sec
    rts
mb_step_word: .byte "STEP"

loop_spaces:
    lda basic_line,x
    cmp #' '
    bne @done
    inx
    bra loop_spaces
@done:
    rts

next_missing:
    lda #24
    sta num_error
    sec
    rts
mb_next:
    lda loop_depth
    beq next_missing
    sec
    sbc #loop_stride
    sta loop_slot
    jsr loop_spaces
    cmp #0
    beq @advance
    jsr var_name
    bcs control_error
    tya
    pha
    jsr loop_spaces
    tay
    pla
    cpy #0
    beq :+
    cpy #','
    bne control_error
:
    ldy loop_slot
@find:
    cmp loop_stack,y
    beq @found
    pha
    tya
    sec
    sbc #loop_stride
    tay
    pla
    bcc next_missing
    bra @find
@found:
    sty loop_slot
    tya
    clc
    adc #loop_stride
    sta loop_depth
@advance:
    ldy loop_slot
    lda loop_stack,y
    tay
    open_variable_index
    lda scalar_low,y
    sta var_pointer
    lda scalar_high,y
    sta var_pointer+1
    close_variable_index
    lda var_pointer+1
    bne :+
    jsr scalar_address_fast
    bcs control_error
:
    phx                         ; Resume a subscript loop list at its comma.
    ; The live slot is authoritative even when the body assigns to I.
    jsr loop_unit
    bcs @general
    ldy loop_slot
    cmp #0
    beq @repeat
    eor loop_stack+frame_step+1,y
    bmi @repeat
    bra @finished
@general:
    jsr mb_read_slot
    lda loop_slot
    clc
    adc #frame_step
    ldy #>loop_stack
    jsr mb_add_mem
    jsr mb_write_slot
    lda loop_slot
    clc
    adc #frame_limit
    ldy #>loop_stack
    jsr mb_unpack_arg
    jsr mb_order
    ldy loop_slot
    ; A zero increment terminates only when the current value equals the limit.
    pha
    lda loop_stack+frame_step,y
    beq @zero_step
    pla
    cmp #0
    beq @repeat
    eor loop_stack+frame_step+1,y
    bmi @repeat
    bra @finished
@zero_step:
    pla
    bne @repeat
@finished:
    sty loop_depth
    plx
    lda basic_line,x
    cmp #','
    bne :+
    inx
    jsr loop_spaces
    cmp #0
    jeq control_error
    jmp mb_next
:
    clc
    rts
@repeat:
    plx
    lda loop_stack+frame_resume,y
    sta basic_resume
    lda basic_running
    beq @done
    lda loop_stack+frame_line,y
    sta basic_number
    lda loop_stack+frame_line+1,y
    sta basic_number+1
    inc basic_jump
@done:
    clc
    rts

; Compare FAC with ARG without subtracting nearly equal operands.
; Return -1, 0 or +1 in A.
mb_order:
    lda mb_fac
    bne @fac_nonzero
    lda mb_arg
    beq @equal
    lda mb_arg+mb_sign_byte
    bmi @greater
    bra @less
@fac_nonzero:
    lda mb_arg
    beq @sign
    lda mb_fac+mb_sign_byte
    eor mb_arg+mb_sign_byte
    bmi @sign
    ldx #0
@magnitude:
    lda mb_fac,x
    cmp mb_arg,x
    bne @ordered
    inx
    cpx #5
    bne @magnitude
    lda mb_fac+mb_guard
    cmp mb_arg+mb_guard
    beq @equal
@ordered:
    lda #1
    bcs :+
    lda #$ff
:
    bit mb_fac+mb_sign_byte
    bpl @return
    eor #$ff
    inc a
@return:
    rts
@sign:
    lda mb_fac+mb_sign_byte
    bmi @less
@greater:
    lda #1
    rts
@less:
    lda #$ff
    rts
@equal:
    lda #0
    rts

mb_if_condition:
    stx dp_position
    stz md_depth
    jsr mb_if_or
    bcs @failed
    jsr dp_peek
    cmp #'T'
    beq @done
    cmp #'G'
    beq @done
@failed:
    sec
    rts
@done:
    lda mb_fac
    sta num_value
    stz num_value+1
    stz num_wide
    stz num_fraction
    stz num_fraction+1
    clc
    rts

mb_if_relation:
    jsr dp_sum
    bcs @done
    ; dp_sum leaves the next nonspace character in A.
    jsr mb_relation_bit
    beq @single
    inc dp_position
    pha
    jsr dp_peek
    jsr mb_relation_bit
    beq @mask
    inc dp_position
    sta md_flags
    pla
    bit md_flags
    bne @invalid
    ora md_flags
    pha
@mask:
    ply
    dp_push
    phy
    jsr dp_sum
    ply
    dp_pull
    bcs @done
    phy
    jsr mb_order
    ply
    cmp #0
    beq @equal
    ; The parser leaves the right operand in FAC and the left in ARG.
    bmi @greater
    lda #1
    bra @test
@greater:
    lda #4
    bra @test
@equal:
    lda #2
@test:
    sty md_flags
    and md_flags
    beq @false
    ; A true comparison is the exact MBF value -1.
    jsr mb_zero
    lda #$81
    sta mb_fac
    lda #$80
    sta mb_fac+1
    sta mb_fac+mb_sign_byte
    bra @single
@false:
    jsr mb_zero
@single:
    clc
@done:
    rts
@invalid:
    sec
    rts

mb_relation_bit:
    cmp #'<'
    beq @less
    cmp #'='
    beq @equal
    cmp #'>'
    beq @greater
    lda #0
    rts
@less:
    lda #1
    rts
@equal:
    lda #2
    rts
@greater:
    lda #4
    rts

; Relations stay in FAC until a Boolean bitwise operator actually needs
; a signed 16-bit operand. This preserves small nonzero values in IF.
.macro mb_logic_save
    lda num_value
    pha
    lda num_value+1
    pha
.endmacro
mb_if_or:
    jsr mb_if_and
    bcs @done
@operator:
    jsr dp_peek
    cmp #'O'
    bne @return
    lda basic_line+1,x
    cmp #'R'
    bne @return
    inc dp_position
    inc dp_position
    jsr mb_logic_value
    bcs @done
    mb_logic_save
    jsr mb_if_and
    bcs mb_logic_fail
    jsr mb_logic_value
    bcs mb_logic_fail
    pla
    ora num_value+1
    sta num_value+1
    pla
    ora num_value
    sta num_value
    jsr mb_logic_float
    bra @operator
@return:
    clc
@done:
    rts

mb_if_and:
    jsr mb_if_not
    bcs @done
@operator:
    jsr dp_peek
    cmp #'A'
    bne @return
    lda basic_line+1,x
    cmp #'N'
    bne @return
    lda basic_line+2,x
    cmp #'D'
    bne @return
    inc dp_position
    inc dp_position
    inc dp_position
    jsr mb_logic_value
    bcs @done
    mb_logic_save
    jsr mb_if_not
    bcs mb_logic_fail
    jsr mb_logic_value
    bcs mb_logic_fail
    pla
    and num_value+1
    sta num_value+1
    pla
    and num_value
    sta num_value
    jsr mb_logic_float
    bra @operator
@return:
    clc
@done:
    rts

mb_logic_fail:
    pla
    pla
    sec
    rts

mb_if_not:
    jsr dp_peek
    cmp #'N'
    bne @relation
    lda basic_line+1,x
    cmp #'O'
    bne @relation
    lda basic_line+2,x
    cmp #'T'
    bne @relation
    lda md_depth
    cmp #8
    bcs @done
    inc md_depth
    inc dp_position
    inc dp_position
    inc dp_position
    jsr mb_if_not
    dec md_depth
    bcs @done
    jsr mb_logic_value
    bcs @done
    lda num_value
    eor #$ff
    sta num_value
    lda num_value+1
    eor #$ff
    sta num_value+1
    jmp mb_logic_float
@relation:
    jmp mb_if_relation
@done:
    rts

mb_logic_value:
    jsr mb_to_legacy
    bcs @out
    lda num_value+1
    bpl :+
    lda #$ff
    bra @match
:
    lda #0
@match:
    cmp num_wide
    bne @invalid
    clc
@out:
    rts
@invalid:
    sec
    rts

mb_logic_float:
    stz num_fraction
    stz num_fraction+1
    lda num_value+1
    bpl :+
    lda #$ff
    bra @ready
:
    lda #0
@ready:
    sta num_wide
    jsr mb_from_legacy
    clc
    rts

; Update an exact packed positive integer with STEP +1 or -1.
; Return C set before writing on any miss. Otherwise return signed order.
loop_unit:
    ldx loop_slot
    lda loop_stack+frame_step,x
    cmp #$81
    bne @miss
    lda loop_stack+frame_step+1,x
    and #$7f
    ora loop_stack+frame_step+2,x
    ora loop_stack+frame_step+3,x
    ora loop_stack+frame_step+4,x
    bne @miss
    lda loop_stack+frame_limit+1,x
    bmi @miss
    lda (var_pointer)
    sec
    sbc #$81
    cmp #16
    bcs @miss
    tax
    ldy #4
    lda (var_pointer),y
    dey
    ora (var_pointer),y
    bne @miss
    ; Check both fractional bits and sign before changing the mantissa.
    dey
    lda (var_pointer),y
    sta mb_fac+2
    and loop_mask_lo,x
    bne @miss
    dey
    lda (var_pointer),y
    sta mb_fac+1
    and loop_mask_hi,x
    bne @miss
    ldy loop_slot
    lda loop_stack+frame_step+1,y
    bmi @down
    clc
    lda mb_fac+2
    adc loop_delta_lo,x
    sta mb_fac+2
    lda mb_fac+1
    adc loop_delta_hi,x
    bpl @store
    ; Exactly the next power of two.
    lda (var_pointer)
    inc a
    sta (var_pointer)
    lda #0
    bra @store
@miss:
    sec
    rts
@down:
    cpx #0
    beq @miss                 ; Let normal arithmetic produce zero.
    sec
    lda mb_fac+2
    sbc loop_delta_lo,x
    sta mb_fac+2
    lda mb_fac+1
    sbc loop_delta_hi,x
    bcs @store
    asl mb_fac+2
    rol
    and #$7f
    pha
    lda (var_pointer)
    dec a
    sta (var_pointer)
    pla
@store:
    ldy #1
    sta (var_pointer),y
    iny
    lda mb_fac+2
    sta (var_pointer),y
    ; Positive packed values are ordered lexicographically.
    ldx loop_slot
    ldy #0
@compare:
    lda (var_pointer),y
    cmp loop_stack+frame_limit,x
    bne @different
    inx
    iny
    cpy #5
    bne @compare
    lda #0
    clc
    rts
@different:
    lda #1
    bcs :+
    lda #$ff
:
    clc
    rts
loop_delta_lo:
.repeat 16,I
    .byte <($8000 >> I)
.endrepeat
loop_delta_hi:
.repeat 16,I
    .byte >($8000 >> I)
.endrepeat
loop_mask_lo:
.repeat 16,I
    .byte <(($8000 >> I)-1)
.endrepeat
loop_mask_hi:
.repeat 16,I
    .byte $80 | >(($8000 >> I)-1)
.endrepeat

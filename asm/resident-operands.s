; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Exact integer operands read directly from a resident token stream.
; Use the normal interpreter for statements outside this bounded lane.
; All lookups and arithmetic are speculative until the whole statement
; is recognized. Do not allocate, write a value or perform I/O on a miss.
.segment "LIST_UI"
rom_gate operand_poll, basic_poll_statement, 0
rom_gate operand_break, basic_before_statement_break, 0
rom_gate operand_position_sprite, sprite_write_position, 0
rom_gate operand_next_loop, mb_next, 4

; The text adapter borrows the same page. It is idle during a token attempt.
operand_value = val_buffer
operand_left = operand_value+2
operand_target = operand_left+2
operand_depth = operand_target+2
operand_name = operand_depth+1
operand_sign = operand_name+1
operand_shift = operand_sign+1
operand_product = operand_shift+1
operand_digit = operand_product+2
operand_index = operand_digit+1
operand_xy = operand_index+1
operand_raw_start = operand_xy+4
operand_text_start = operand_raw_start+1
operand_text_delta = operand_text_start+1
operand_end = operand_text_delta+1
operand_resume_length = operand_end+1
operand_next_name = operand_resume_length+1
operand_relation_mask = operand_next_name+1
operand_condition = operand_relation_mask+1
operand_rhs_start = operand_condition+1
operand_storage = operand_rhs_start+1
operand_literal = operand_storage+1
operand_literal_dot = operand_literal+1
operand_if_active = operand_literal_dot+1

.macro operand_push_left
    lda operand_value
    pha
    lda operand_value+1
    pha
.endmacro

.macro operand_pull_left
    pla
    sta operand_left+1
    pla
    sta operand_left
.endmacro

resident_operand_statement:
    lda $00
    jne operand_miss
    stz operand_depth
    ldx #0
    lda basic_resume
    beq operand_at_statement
    jsr operand_for_resume
    jcs operand_miss
    jmi operand_success
operand_at_statement:
    stx operand_raw_start
    lda basic_resume
    sta operand_text_start
    stz operand_text_delta
    stz operand_if_active
    jsr operand_spaces
    cmp #$82                  ; NEXT
    jeq operand_next_statement
    cmp #$8B                  ; IF
    jeq operand_if_statement
    cmp #$CE
    jeq operand_extended_statement
operand_assignment:
    cmp #$88                  ; LET
    bne :+
    ; LET occupies three bytes in the text view.
    inc operand_text_delta
    inc operand_text_delta
    inx
    jsr operand_spaces
:
    jsr operand_reference
    jcs operand_miss
    cmp #$B2                  ; =
    jne operand_miss
    lda var_pointer
    pha
    lda var_pointer+1
    pha
    inx
    jsr operand_rhs
    pla
    sta operand_target+1
    pla
    sta operand_target
    jcs operand_miss
    lda operand_if_active
    beq @poll
    ldx operand_end
    jsr operand_peek
    jne operand_miss
@poll:
    jsr operand_prepare
    jcs operand_stop
    lda operand_if_active
    beq @assign
    lda operand_condition
    jeq operand_success
@assign:
    lda operand_target
    sta var_pointer
    lda operand_target+1
    sta var_pointer+1
    lda operand_storage
    beq @integer
    ldx var_pointer
    ldy var_pointer+1
    jsr operand_pack_float
    bra operand_continue
@integer:
    jsr operand_store
    bra operand_continue
operand_success:
    stz basic_resume
    lda #1
    clc
    rts
operand_continue:
    ldx operand_end
    jsr operand_peek
    beq operand_success
    txa
    sec
    sbc operand_raw_start
    ; The recognized grammar uses one-byte literals and operators. Only
    ; its leading keyword adds bytes to the corresponding text offset.
    sec
    adc operand_text_start
    clc
    adc operand_text_delta
    sta basic_resume
    inx
    jmp operand_at_statement
operand_finish:
    jsr operand_spaces
    beq @done
    cmp #':'
    bne @bad
@done:
    stx operand_end
    clc
    rts
@bad:
    sec
    rts
operand_miss:
    lda #0
    clc
    rts
operand_stop:
    ldx operand_text_start
    jmp operand_break

operand_prepare:
    jsr operand_poll
    bcs @done
    stz basic_more
    stz basic_skip
    stz basic_packed_mode
    stz num_depth
    stz num_error
@done:
    rts

operand_extended_statement:
    inx
    jsr operand_peek
    cmp #$BD                  ; CE BD = MOVSPR
    jne operand_miss
    lda #4
    sta operand_text_delta
    inx
    jsr operand_sum
    jcs operand_miss
    lda operand_value+1
    jne operand_miss
    lda operand_value
    cmp #128
    jcs operand_miss
    sta operand_index
    ldy #0
@coordinate:
    phy
    jsr operand_spaces
    cmp #','
    bne @fail
    inx
    jsr operand_coordinate
    bcs @fail
    ply
    lda operand_value
    sta operand_xy,y
    iny
    lda operand_value+1
    and #3
    sta operand_xy,y
    iny
    cpy #4
    bne @coordinate
    jsr operand_finish
    jcs operand_miss
    jsr operand_prepare
    jcs operand_stop
    lda operand_index
    sta sprite_index
    ldx #3
@commit:
    lda operand_xy,x
    sta sprite_xy,x
    dex
    bpl @commit
    jsr operand_position_sprite
    jmp operand_continue
@fail:
    ply
    jmp operand_miss

operand_next_statement:
    inx
    jsr operand_spaces
    beq @argument
    cmp #'A'
    jcc operand_miss
    cmp #'Z'+1
    jcs operand_miss
    pha
    inx
    jsr operand_spaces
    beq :+
    pla
    jmp operand_miss
:
    pla
@argument:
    sta operand_next_name
    jsr operand_prepare
    jcs operand_stop
    lda operand_next_name
    sta basic_line
    stz basic_line+1
    ; NEXT may install a new resume position in the loop frame.
    stz basic_resume
    ldx #0
    jsr operand_next_loop
    lda #1
    rts

; Native IF covers exact numeric comparisons and a whole-line numeric
; branch. Other THEN actions and ELSE keep the usual control semantics.
operand_if_statement:
    inx
    jsr operand_integer_expression
    jcs operand_miss
    jsr operand_spaces
    jsr operand_relation_bit
    beq @truth
    sta operand_relation_mask
    inx
    jsr operand_spaces
    jsr operand_relation_bit
    beq @right
    bit operand_relation_mask
    jne operand_miss
    ora operand_relation_mask
    sta operand_relation_mask
    inx
@right:
    operand_push_left
    jsr operand_sum
    operand_pull_left
    jcs operand_miss
    sec
    lda operand_left
    sbc operand_value
    sta operand_product
    lda operand_left+1
    sbc operand_value+1
    bvs @overflow_order
    bmi @less
    ora operand_product
    beq @equal
@greater:
    lda #4
    bra @relation
@overflow_order:
    bpl @less
    bra @greater
@less:
    lda #1
    bra @relation
@equal:
    lda #2
@relation:
    and operand_relation_mask
    bra @condition
@truth:
    lda operand_value
    ora operand_value+1
@condition:
    sta operand_condition
    jsr operand_spaces
    cmp #$A7                  ; THEN
    beq @then
    cmp #$89
    jne operand_miss
    bra @goto
@then:
    lda #1
    sta operand_if_active
    inx
    jsr operand_spaces
    cmp #$89
    beq @goto
    cmp #'0'
    bcc @assignment
    cmp #'9'+1
    bcc @target
@assignment:
    jmp operand_assignment
@goto:
    inx
    jsr operand_spaces
@target:
    cmp #'0'
    jcc operand_miss
    cmp #'9'+1
    jcs operand_miss
    jsr operand_decimal
    jcs operand_miss
    jsr operand_spaces
    jne operand_miss
    jsr operand_prepare
    jcs operand_stop
    lda operand_condition
    jeq operand_success
    lda operand_value
    sta basic_number
    lda operand_value+1
    sta basic_number+1
    inc basic_jump
    jmp operand_success

operand_relation_bit:
    cmp #$B1
    beq @greater
    cmp #$B2
    beq @equal
    cmp #$B3
    beq @less
    lda #0
    rts
@greater:
    lda #4
    rts
@equal:
    lda #2
    rts
@less:
    lda #1
    rts

rom_gate operand_dp_sum, dp_sum, 4
rom_gate operand_dp_power, dp_power, 4
rom_gate operand_dp_peek, dp_peek, 4
rom_gate operand_unpack_float, mb_unpack_fac, 4
rom_gate operand_pack_float, mb_pack, 4
rom_gate operand_parse_float, mb_val_unrounded, 4
rom_gate operand_negate_float, mb_negate, 4
rom_gate operand_abs_float, mb_abs, 4
rom_gate operand_sgn_float, mb_sgn, 4
rom_gate operand_int_float, mb_floor_fac, 4
rom_gate operand_sqr_float, mb_sqr, 4

; Preserve the exact integer fast lane. For other arithmetic, use the
; same FAC evaluator and rounding as the text path, with a raw cursor.
operand_rhs:
    stx operand_rhs_start
    stz operand_storage
    jsr operand_integer_expression
    bcs @packed
    jsr operand_finish
    bcc @done
@packed:
    ldx operand_rhs_start
    jsr operand_spaces
    cmp #$80
    bcc :+
    cmp #$AA
    beq :+
    cmp #$AB
    beq :+
    jsr operand_math_token
    bcs @miss
:
    stx dp_position
    stz a:md_depth
    lda #$40
    tsb basic_packed_mode
    jsr operand_dp_sum
    lda #$40
    trb basic_packed_mode
    bcs @miss
    ldx dp_position
    jsr operand_finish
    bcs @miss
    inc operand_storage
@done:
    clc
    rts
@miss:
    sec
    rts

; dp_factor increments md_depth before selecting this input source.
; The packed operations stay in the established FAC evaluator.
operand_packed_factor:
    cmp #$80
    jcs @function
    cmp #'('
    beq @group
    cmp #'+'
    beq @unary
    cmp #'-'
    beq @unary
    cmp #'.'
    jeq @literal
    cmp #'0'
    bcc @reference
    cmp #'9'+1
    jcc @literal
@reference:
    jsr operand_reference
    jcs @fail
    stx dp_position
    lda var_pointer
    ldy var_pointer+1
    jsr operand_unpack_float
    jmp @ok
@group:
    inc dp_position
    jsr operand_dp_sum
    jcs @fail
    jsr operand_dp_peek
    cmp #')'
    jne @fail
    inc dp_position
    jmp @ok
@unary:
    pha
    inc dp_position
    jsr operand_dp_power
    pla
    jcs @fail
    cmp #'-'
    jne @ok
    jsr operand_negate_float
    jmp @ok
@function:
    jsr operand_math_token
    jcs @fail
    pha
    inx
    jsr operand_spaces
    cmp #'('
    bne @function_fail
    inx
    stx dp_position
    jsr operand_dp_sum
    bcs @function_fail
    jsr operand_dp_peek
    cmp #')'
    bne @function_fail
    inc dp_position
    ; A one-byte ROM token spells three letters in the text cursor.
    inc operand_text_delta
    inc operand_text_delta
    pla
    cmp #$B4
    beq @sgn
    cmp #$B5
    beq @int
    cmp #$B6
    beq @abs
    jsr operand_sqr_float
    jcc @ok
    jmp @fail
@sgn:
    jsr operand_sgn_float
    jmp @ok
@int:
    jsr operand_int_float
    jcc @ok
    jmp @fail
@abs:
    jsr operand_abs_float
    jmp @ok
@function_fail:
    pla
    jmp @fail
@literal:
    stx operand_literal
    stz operand_literal_dot
@scan:
    cmp #'.'
    bne @digit
    lda operand_literal_dot
    jne @fail
    inc operand_literal_dot
    bra @advance
@digit:
    cmp #'0'
    bcc @parse
    cmp #'9'+1
    bcs @parse
@advance:
    inx
    jsr operand_peek
    bra @scan
@parse:
    stx dp_position
    txa
    sec
    sbc operand_literal
    pha
    lda basic_pointer
    clc
    adc operand_literal
    tax
    lda basic_pointer+1
    adc #0
    tay
    pla
    jsr operand_parse_float
@ok:
    dec a:md_depth
    clc
    rts
@fail:
    dec a:md_depth
    sec
    rts

operand_math_token:
    cmp #$BA                  ; SQR
    beq @accepted
    cmp #$B4                  ; SGN, INT, ABS
    bcc @unknown
    cmp #$B7
    bcs @unknown
@accepted:
    clc
    rts
@unknown:
    sec
    rts

; Match a saved FOR continuation after its first colon. The frame holds
; an expanded offset. Count the widths of the standard FOR tokens,
; while rejecting shapes that need the complete detokenizer.
operand_for_resume:
    jsr operand_spaces
    cmp #$81
    bne @miss
    txa
    clc
    adc #3
    sta operand_resume_length
    inx
@scan:
    jsr operand_peek
    beq @terminator
    cmp #':'
    beq @found
    cmp #'"'
    beq @miss
    cmp #$80
    bcc @byte
    cmp #$A4                  ; TO
    beq @to
    cmp #$A9                  ; STEP
    beq @step
    cmp #$AA
    bcc @miss
    cmp #$B4
    bcs @miss
    cmp #$AF                  ; AND and OR have multi-byte spellings.
    beq @miss
    cmp #$B0
    beq @miss
    bra @byte
@step:
    inc operand_resume_length
    inc operand_resume_length
@to:
    inc operand_resume_length
@byte:
    inc operand_resume_length
    inx
    bne @scan
@miss:
    sec
    rts
@found:
    inc operand_resume_length
    lda operand_resume_length
    cmp basic_resume
    bne @miss
    inx
    lda #0
    clc
    rts
@terminator:
    lda operand_resume_length
    cmp basic_resume
    bne @miss
    lda #$80
    clc
    rts

rom_gate operand_legacy_value, mb_slot_to_legacy, 4
rom_gate operand_array_index, ar_index, 8

; MOVSPR consumes the legacy word of an expression. For a single
; fractional variable or element, use the very same packed-to-legacy
; conversion as the general MOVSPR evaluator.
operand_coordinate:
    phx
    jsr operand_sum
    bcs @reference
    jsr @delimiter
    bne @reference
    pla
    clc
    rts
@reference:
    plx
    phx
    jsr operand_word_coordinate
    bcs @packed
    pla
    clc
    rts
@packed:
    plx
    jsr operand_spaces
    jsr operand_reference
    bcs @miss
    jsr @delimiter
    bne @miss
    jsr operand_legacy_value
    bcs @miss
    lda num_value
    sta operand_value
    lda num_value+1
    sta operand_value+1
    clc
    rts
@delimiter:
    jsr operand_spaces
    beq @done
    cmp #','
    beq @done
    cmp #':'
@done:
    rts
@miss:
    sec
    rts

; Resolve an existing two-dimensional % array as a whole coordinate.
; The common integer lane above does not recognize typed array names.
; Keep the slot and first subscript on the stack across the second expression.
; Any other shape, missing hint, or invalid subscript goes to normal BASIC.
operand_word_coordinate:
    jsr operand_spaces
    sec
    sbc #'A'
    cmp #26
    jcs @miss
    ora #$a0
    sta operand_name
    stz operand_digit
    inx
    jsr operand_peek
    cmp #'0'
    bcc @suffix
    cmp #'9'+1
    bcc @second
    cmp #'A'
    bcc @suffix
    cmp #'Z'+1
    bcs @suffix
@second:
    sta operand_digit
    inx
    jsr operand_peek
@suffix:
    cmp #'%'
    jne @miss
    lda operand_name
    asl
    asl
    asl
    asl
    eor operand_name
    eor operand_digit
    bpl :+
    eor #$a5
:
    and #var_hint_count-1
    tay
    lda var_hints,y
    cmp #26
    jcc @miss
    tay
    lda var_name1,y
    cmp operand_name
    bne @miss
    lda var_name2,y
    cmp operand_digit
    bne @miss
    lda var_array_page,y
    beq @miss
    sta var_pointer+1
    lda var_array_low,y
    sta var_pointer
    lda (var_pointer)
    cmp #4                    ; Two 16-bit inclusive bounds.
    bne @miss
    phy
    inx
    jsr operand_spaces
    cmp #'('
    bne @drop_slot
    inx
    jsr operand_sum
    bcs @drop_slot
    jsr operand_spaces
    cmp #','
    bne @drop_slot
    lda operand_value
    pha
    lda operand_value+1
    pha
    inx
    jsr operand_sum
    bcs @drop_indices
    jsr operand_spaces
    cmp #')'
    bne @drop_indices
    inx
    jsr operand_spaces
    beq @read
    cmp #','
    beq @read
    cmp #':'
    bne @drop_indices
@read:
    lda operand_value
    sta array_indices+2
    lda operand_value+1
    sta array_indices+3
    pla
    sta array_indices+1
    pla
    sta array_indices
    ply
    jsr operand_word_element
    bcs @miss
    ldy #1                    ; BASIC stores signed words high byte first.
    lda (var_pointer),y
    sta operand_value
    lda (var_pointer)
    sta operand_value+1
    clc
    rts
@drop_indices:
    pla
    pla
@drop_slot:
    ply
@miss:
    sec
    rts

; Read-only lookup of two resident signed-word subscripts. The caller
; checks the descriptor before parsing. Keep the normal bounds checks and
; preserve num_error because the caller can still fall back to text BASIC.
operand_word_element:
    phx
    lda num_error
    pha
    sty array_slot
    lda var_array_page,y
    sta var_pointer+1
    lda var_array_low,y
    sta var_pointer
    lda #4
    sta array_count
    lda #2
    sta ar_width
    jsr operand_array_index
    pla
    sta num_error
    plx
    rts

; Cursor X always indexes the actual program body in LoRAM.
operand_peek:
    txa
    tay
    lda (basic_pointer),y
    rts
operand_spaces:
    jsr operand_peek
    cmp #' '
    bne @done
    inx
    bra operand_spaces
@done:
    cmp #0
    rts

; Handle one bitwise operation on exact integers. A further comparison
; or Boolean operator is left to the normal precedence evaluator.
operand_integer_expression:
    jsr operand_sum
    bcs @done
    jsr operand_spaces
    cmp #$AF                  ; AND
    beq @logic
    cmp #$B0                  ; OR
    bne @success
@logic:
    pha
    operand_push_left
    inx
    jsr operand_sum
    operand_pull_left
    pla
    bcs @done
    ; A standalone logical operand is safe only if the right side
    ; ended at the enclosing statement's delimiter or at THEN/GOTO.
    pha
    jsr operand_spaces
    beq @apply
    cmp #':'
    beq @apply
    cmp #$A7
    beq @apply
    cmp #$89
    beq @apply
    pla
    sec
    rts
@apply:
    pla
    inc operand_text_delta
    cmp #$B0
    beq @or
    inc operand_text_delta
    lda operand_left
    and operand_value
    sta operand_value
    lda operand_left+1
    and operand_value+1
    bra @store
@or:
    lda operand_left
    ora operand_value
    sta operand_value
    lda operand_left+1
    ora operand_value+1
@store:
    sta operand_value+1
@success:
    clc
@done:
    rts

operand_sum:
    jsr operand_term
    bcs @done
@next:
    jsr operand_spaces
    cmp #$AA                  ; +
    beq @combine
    cmp #$AB                  ; -
    bne @success
@combine:
    pha
    operand_push_left
    inx
    jsr operand_term
    operand_pull_left
    pla
    bcs @done
    cmp #$AB
    beq @minus
    clc
    lda operand_left
    adc operand_value
    sta operand_value
    lda operand_left+1
    adc operand_value+1
    bra @result
@minus:
    sec
    lda operand_left
    sbc operand_value
    sta operand_value
    lda operand_left+1
    sbc operand_value+1
@result:
    sta operand_value+1
    bvc @next
    sec
    rts
@success:
    clc
@done:
    rts

operand_term:
    jsr operand_atom
    bcs @done
@next:
    jsr operand_spaces
    cmp #$AC                  ; *
    bne @success
    operand_push_left
    inx
    jsr operand_atom
    operand_pull_left
    bcs @done
    jsr operand_multiply
    bcc @next
    rts
@success:
    clc
@done:
    rts

; Unsigned operands up to 32767 use shift-and-add. Signed products or
; results beyond this lane go through the general arithmetic evaluator.
operand_multiply:
    lda operand_value+1
    ora operand_left+1
    bmi @overflow
    stz operand_product
    stz operand_product+1
@bit:
    lda operand_value
    ora operand_value+1
    beq @done
    lsr operand_value+1
    ror operand_value
    bcc @shift
    clc
    lda operand_product
    adc operand_left
    sta operand_product
    lda operand_product+1
    adc operand_left+1
    bmi @overflow
    sta operand_product+1
@shift:
    lda operand_value
    ora operand_value+1
    beq @done
    asl operand_left
    rol operand_left+1
    bpl @bit
@overflow:
    sec
    rts
@done:
    lda operand_product
    sta operand_value
    lda operand_product+1
    sta operand_value+1
    clc
    rts

operand_atom:
    lda operand_depth
    cmp #8
    bcs @miss
    inc operand_depth
    jsr @parse
    dec operand_depth
    rts
@parse:
    jsr operand_spaces
    cmp #'('
    beq @parens
    cmp #$AA
    beq @unary
    cmp #$AB
    beq @unary
    cmp #'0'
    bcc @reference
    cmp #'9'+1
    bcc operand_decimal
@reference:
    jsr operand_reference
    bcs @miss
    jmp operand_load
@parens:
    inx
    jsr operand_sum
    bcs @miss
    jsr operand_spaces
    cmp #')'
    jne @miss
    inx
    clc
    rts
@unary:
    pha
    inx
    jsr operand_atom
    pla
    bcs @miss
    cmp #$AA
    beq @positive
    jmp operand_negate
@positive:
    clc
    rts
@miss:
    sec
    rts

operand_decimal:
    and #$0F
    sta operand_value
    stz operand_value+1
@advance:
    inx
    jsr operand_peek
    sec
    sbc #'0'
    cmp #10
    bcs @done
    sta operand_digit
    lda operand_value+1
    cmp #>3276
    bcc @scale
    bne @fail
    lda operand_value
    cmp #<3276+1
    bcs @fail
@scale:
    asl operand_value
    rol operand_value+1
    lda operand_value
    sta operand_product
    lda operand_value+1
    sta operand_product+1
    asl operand_value
    rol operand_value+1
    asl operand_value
    rol operand_value+1
    clc
    lda operand_value
    adc operand_product
    sta operand_value
    lda operand_value+1
    adc operand_product+1
    sta operand_value+1
    clc
    lda operand_value
    adc operand_digit
    sta operand_value
    bcc :+
    inc operand_value+1
:
    bit operand_value+1
    bpl @advance
@fail:
    sec
    rts
@done:
    clc
    rts

; Resolve existing scalar slots or one-dimensional numeric array elements.
; An unallocated name, unsupported suffix, or unvalidated hint is a miss.
operand_reference:
    sec
    sbc #'A'
    cmp #26
    jcs @miss
    sta operand_name
    inx
    jsr operand_peek
    cmp #'0'
    bcc @one
    cmp #'9'+1
    bcc @two
    cmp #'A'
    bcc @one
    cmp #'Z'+1
    bcs @one
@two:
    sta operand_digit
    lda operand_name
    ora #$20
    sta operand_name
    ; Only use a live, name-checked entry in the existing hint directory.
    asl
    asl
    asl
    asl
    eor operand_name
    eor operand_digit
    and #var_hint_count-1
    tay
    lda var_hints,y
    cmp #26
    jcc @miss
    tay
    lda var_name1,y
    cmp operand_name
    jne @miss
    lda var_name2,y
    cmp operand_digit
    jne @miss
    ; System variables must retain the normal interpreter's semantics.
    lda operand_name
    cmp #'T'-'A'+$20
    jeq @miss
    cmp #'S'-'A'+$20
    jeq @miss
    cmp #'M'-'A'+$20
    jeq @miss
    inx
    phy
    jsr operand_spaces
    ply
    bra @slot
@one:
    jsr operand_spaces
    ldy operand_name
@slot:
    cmp #'('
    beq @array
    lda scalar_high,y
    jeq @miss
    sta var_pointer+1
    lda scalar_low,y
    sta var_pointer
    jsr operand_spaces
    clc
    rts
@array:
    phy
    inx
    jsr operand_sum
    ply
    jcs @miss
    lda var_array_page,y
    jeq @miss
    sta var_pointer+1
    lda var_array_low,y
    sta var_pointer
    lda (var_pointer)
    cmp #2
    jne @miss
    ldy #4
    lda operand_value+1
    bmi @miss
    cmp (var_pointer),y
    bcc @element
    jne @miss
    dey
    lda operand_value
    cmp (var_pointer),y
    bcc @element
    jne @miss
@element:
    ; Valid allocated LoRAM bounds keep 5*i+5 within the 16-bit range.
    lda operand_value
    sta operand_product
    lda operand_value+1
    sta operand_product+1
    asl operand_value
    rol operand_value+1
    asl operand_value
    rol operand_value+1
    clc
    lda operand_product
    adc operand_value
    sta operand_value
    lda operand_product+1
    adc operand_value+1
    sta operand_value+1
    clc
    lda #5
    adc operand_value
    bcc :+
    inc operand_value+1
:
    clc
    adc var_pointer
    sta var_pointer
    lda operand_value+1
    adc var_pointer+1
    sta var_pointer+1
    jsr operand_spaces
    cmp #')'
    jne @miss
    inx
    jsr operand_spaces
    clc
    rts
@miss:
    sec
    rts

; Convert an integral packed scalar to two's complement. Fractional
; mantissas and values outside this lane require the full evaluator.
operand_load:
    lda (var_pointer)
    beq @zero
    cmp #$81
    jcc @miss
    cmp #$90
    bcs @miss
    sta operand_shift
    ldy #3
    lda (var_pointer),y
    iny
    ora (var_pointer),y
    jne @miss
    ldy #1
    lda (var_pointer),y
    sta operand_sign
    ora #$80
    sta operand_value+1
    iny
    lda (var_pointer),y
    sta operand_value
    lda #$90
    sec
    sbc operand_shift
    cmp #8
    bcc @bits
    ldy operand_value
    jne @miss
    ldy operand_value+1
    sty operand_value
    stz operand_value+1
    sbc #8
@bits:
    tay
    beq @signed
@shift:
    lsr operand_value+1
    ror operand_value
    bcs @miss
    dey
    bne @shift
@signed:
    bit operand_sign
    jmi operand_negate
    clc
    rts
@zero:
    stz operand_value
    stz operand_value+1
    clc
    rts
@miss:
    sec
    rts

operand_negate:
    sec
    lda #0
    sbc operand_value
    sta operand_value
    lda #0
    sbc operand_value+1
    sta operand_value+1
    bvs @overflow
    clc
    rts
@overflow:
    sec
    rts

; Pack an exact integer in the same five-byte native scalar format.
operand_store:
    lda operand_value
    ora operand_value+1
    beq @zero
    lda operand_value+1
    and #$80
    sta operand_sign
    bpl :+
    ; A signed minimum can still be packed as magnitude $8000.
    jsr operand_negate
:
    lda #$90
    ldy operand_value+1
    bne @shift
    lda operand_value
    sta operand_value+1
    stz operand_value
    lda #$88
@shift:
    ldy operand_value+1
    bmi @write
    asl operand_value
    rol operand_value+1
    dec a
    bra @shift
@write:
    ldy #0
    sta (var_pointer),y
    iny
    lda operand_value+1
    and #$7F
    ora operand_sign
    sta (var_pointer),y
    iny
    lda operand_value
    sta (var_pointer),y
    iny
    lda #0
    sta (var_pointer),y
    iny
    sta (var_pointer),y
    rts
@zero:
    ldy #0
    sta (var_pointer),y
    iny
    sta (var_pointer),y
    iny
    sta (var_pointer),y
    iny
    sta (var_pointer),y
    rts

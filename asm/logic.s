; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

; From lowest to highest precedence: OR, AND, NOT, relations, arithmetic.
num_expression:
    bit basic_packed_mode
    jmi num_packed_gate
    jsr num_and
    bcs @done
@next:
    jsr basic_spaces
    cmp #'O'
    bne @end
    lda basic_line+1,x
    cmp #'R'
    bne @end
    inx
    inx
    jsr num_logic_integer
    lda num_value
    pha
    lda num_value+1
    pha
    jsr num_and
    bcs num_logic_fail
    jsr num_logic_integer
    pla
    ora num_value+1
    sta num_value+1
    pla
    ora num_value
    sta num_value
    jsr wide_narrow
    bra @next
@end:
    clc
@done:
    rts

num_and:
    jsr num_not
    bcs @done
@next:
    jsr basic_spaces
    cmp #'A'
    bne @end
    lda basic_line+1,x
    cmp #'N'
    bne @end
    lda basic_line+2,x
    cmp #'D'
    bne @end
    inx
    inx
    inx
    jsr num_logic_integer
    lda num_value
    pha
    lda num_value+1
    pha
    jsr num_not
    bcs num_logic_fail
    jsr num_logic_integer
    pla
    and num_value+1
    sta num_value+1
    pla
    and num_value
    sta num_value
    jsr wide_narrow
    bra @next
@end:
    clc
@done:
    rts

num_logic_fail:
    pla
    pla
    sec
    rts

num_not:
    jsr basic_spaces
    cmp #'N'
    bne num_relation
    lda basic_line+1,x
    cmp #'O'
    bne num_relation
    lda basic_line+2,x
    cmp #'T'
    bne num_relation
    jsr num_enter_depth
    bcs @done
    inx
    inx
    inx
    jsr num_not
    dec num_depth
    bcs @done
    jsr num_logic_integer
    lda num_value
    eor #$ff
    sta num_value
    lda num_value+1
    eor #$ff
    sta num_value+1
    jsr wide_narrow
    clc
@done:
    rts

; X16 R49 discards the fractional part toward negative infinity.
num_logic_integer:
    stz num_fraction
    stz num_fraction+1
    rts

; Parse one or two comparison characters and combine their relation bits.
num_relation:
    jsr num_relation_operand
    jcs @done
    jsr basic_spaces
    jsr num_relation_bit
    jeq @end
    inx
    pha
    jsr basic_spaces
    jsr num_relation_bit
    beq @single
    inx
    sta num_digit
    pla
    bit num_digit
    jne @invalid
    ora num_digit
    pha
@single:
    ply
    num_push_left
    phy
    jsr num_sum
    ply
    num_pull_left
    bcs @done
    lda num_left_wide
    eor num_wide
    bmi @signs
    lda num_left_wide
    cmp num_wide
    bne @order
    lda num_left+1
    cmp num_value+1
    bne @order
    lda num_left
    cmp num_value
    bne @order
    lda num_left_fraction+1
    cmp num_fraction+1
    bne @order
    lda num_left_fraction
    cmp num_fraction
    bne @order
    lda #2
    bra @truth
@signs:
    lda num_left_wide
    bmi @signed_less
    lda #4
    bra @truth
@signed_less:
    lda #1
    bra @truth
@order:
    lda #1
    bcc @truth
    lda #4
@truth:
    sty num_digit
    and num_digit
    beq @store
    lda #$ff
@store:
    sta num_value
    sta num_value+1
    sta num_wide
    stz num_fraction
    stz num_fraction+1
@end:
    clc
@done:
    rts
@invalid:
    sec
    rts

.segment "CODE"
num_relation_bit:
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

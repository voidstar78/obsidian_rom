; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Single-statement control flow can dispatch directly from the resident
; token. Keep text offsets for saved interpreter frames until all syntax
; consumers have migrated. Unrecognized shapes use the ordinary parser.
.segment "CODE"
crunch_flow_execute:
    pha
    ldx #0
    jsr basic_poll_statement
    bcs @break
    stz basic_skip
    stz basic_more
    stz basic_packed_mode
    stz num_depth
    stz num_error
    pla
    cmp #$89
    beq @goto
    cmp #$8D
    beq @gosub
    cmp #$82
    beq @next
    cmp #$8E
    beq @return
    cmp #$80
    beq @end
    clc
    rts
@goto:
    inc basic_jump
    clc
    rts
@gosub:
    jmp basic_gosub_target
@next:
    jmp basic_next_loop
@return:
    jmp basic_return
@end:
    jmp basic_end
@break:
    pla
    jmp basic_before_statement_break

crunch_flow:
    lda basic_resume
    cmp #$FF
    jeq @after_call
    ora basic_hook_execute+1
    jne @fallback
    ldy #0
@spaces:
    lda (basic_pointer),y
    iny
    cmp #' '
    beq @spaces
    cmp #$8F
    beq @execute
    cmp #$89
    beq @branch
    cmp #$8D
    beq @branch
    cmp #$82
    beq @next
    cmp #$8E
    beq @bare
    cmp #$80
    bne @fallback
@bare:
    pha
    jsr @argument
    bne @unwind
    stz basic_line
    bra @dispatch
@next:
    pha
    jsr @argument
    beq @next_empty
    cmp #'A'
    bcc @unwind
    cmp #'Z'+1
    bcs @unwind
    sta basic_line
    iny
    jsr @argument
    bne @unwind
    stz basic_line+1
    bra @dispatch
@next_empty:
    stz basic_line
    bra @dispatch
@branch:
    pha
    jsr @argument
    sec
    sbc #'0'
    cmp #10
    bcs @unwind
    sta basic_number
    stz basic_number+1
@digits:
    iny
    lda (basic_pointer),y
    sec
    sbc #'0'
    cmp #10
    bcs @branch_end
    jsr sanctum_decimal_digit
    bcc @digits
    bra @unwind
@branch_end:
    jsr @argument
    bne @unwind
    ; This whole-line GOSUB resumes at the next record after RETURN.
    lda #$FF
    sta basic_separator
@dispatch:
    pla
@execute:
    jsr crunch_flow_execute
    lda #1
    rts
@after_call:
    stz basic_resume
    lda #1
    clc
    rts
@unwind:
    pla
@fallback:
    lda #0
    clc
    rts
@argument:
    lda (basic_pointer),y
    cmp #' '
    bne @argument_done
    iny
    bra @argument
@argument_done:
    cmp #0
    rts

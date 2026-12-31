; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

data_line_number = $b70a
data_position = $b70c
data_fields = $b70d
data_begin = $b70e
data_end = $b70f
data_cursor = $b710
data_target = $b711
data_type = $b713
data_saved_line = save_buffer ; Share bank 0 SAVE staging during READ.

data_reset:
    stz data_line_number
    stz data_line_number+1
data_reset_position:
    stz data_position
    stz data_fields
    clc
    rts

basic_restore:
    jsr basic_spaces
    cmp #0
    beq data_reset
    jsr basic_read_number
    bcs data_fail
    jsr basic_spaces
    cmp #0
    bne data_fail
    lda basic_number
    sta data_line_number
    lda basic_number+1
    sta data_line_number+1
    bra data_reset_position

; A DATA declaration is consumed by READ's independent scan.
basic_data:
    clc
    rts

data_fail:
    sec
    rts

; Locate the next declaration or field without advancing the interpreter.
data_get:
    lda basic_candidate
    pha
    lda basic_candidate+1
    pha
    jsr data_locate
    pla
    sta basic_candidate+1
    pla
    sta basic_candidate
    rts

data_locate:
    lda data_line_number
    sta basic_number
    lda data_line_number+1
    sta basic_number+1
    phx
    jsr indexed_seek
    plx
    bcc data_fail
data_use_record:
    lda basic_candidate
    sta data_line_number
    lda basic_candidate+1
    sta data_line_number+1
    jsr basic_record_body
    ldy data_position
    lda data_fields
    bne data_field
data_statement:
    lda (basic_pointer),y
    beq data_next_line
    cmp #' '
    bne data_check_rem
    iny
    bra data_statement
data_check_rem:
    cmp #$8F
    beq data_next_line
    cmp #$83
    bne @skip
    iny
    inc data_fields
    bra data_field
@skip:
    jsr data_field_end
    cmp #0
    beq data_next_line
    iny
    cmp #':'
    bne @skip
    bra data_statement

data_next_line:
    jsr basic_follow_record
    jsr basic_record_present
    jeq data_fail
    jsr basic_get_candidate
    jsr data_reset_position
    bra data_use_record

data_field:
    lda (basic_pointer),y
    cmp #' '
    bne @field
    iny
    bra data_field
@field:
    sty data_begin
    jsr data_field_end
    sty data_end
    cmp #','
    beq @following
    stz data_fields
    cmp #0
    beq @record
@following:
    iny
@record:
    sty data_position
    ldy data_end
@trim:
    cpy data_begin
    beq @done
    dey
    lda (basic_pointer),y
    cmp #' '
    beq @trim
    iny
@done:
    sty data_end
    clc
    rts

basic_read_data:
@variable:
    stz num_depth
    stz data_type
    jsr basic_spaces
    jsr basic_string_check
    bcs @numeric
    lda basic_line,x
    jsr string_reference
    bcs @error
    sty data_target
    inc data_type
    bra @read
@numeric:
    stz num_depth
    jsr var_reference
    bcs @error
    lda var_pointer
    sta data_target
    lda var_pointer+1
    sta data_target+1
    lda var_integer
    and #$80
    sta data_type
@read:
    stx data_cursor
    jsr data_get
    bcs @empty
    lda data_type
    and #1
    beq @value
    jsr data_string
    bcs @error
    bra @next
@value:
    jsr read_mbf_gate
    bcc @next
    jsr data_numeric
    bcs @error
    lda data_target
    sta var_pointer
    lda data_target+1
    sta var_pointer+1
    lda data_type
    sta var_integer
    jsr var_write
@next:
    ldx data_cursor
    jsr basic_spaces
    cmp #0
    beq @done
    cmp #','
    bne @error
    inx
    bra @variable
@done:
    clc
    rts
@empty:
    lda #3
    sta num_error
@error:
    sec
    rts

data_string:
    ldy data_begin
    cpy data_end
    beq @store
    lda (basic_pointer),y
    cmp #34
    bne @store
    inc data_begin
    ldy data_end
    dey
    cpy data_begin
    bcc data_fail_string
    lda (basic_pointer),y
    cmp #34
    bne data_fail_string
    sty data_end
@store:
    sec
    lda data_end
    sbc data_begin
    ldy data_target
    jsr string_prepare
    bcs data_fail_string
    lda $00
    pha
    lda string_payload_bank
    sta $00
    ldx #0
@copy:
    ldy data_begin
    cpy data_end
    beq @done
    lda (basic_pointer),y
    phx
    ply
    sta (string_pointer),y
    inc data_begin
    inx
    bra @copy
@done:
    pla
    sta $00
    clc
    rts
data_fail_string:
    sec
    rts

data_numeric:
    ldx #0
@save:
    lda basic_line,x
    sta data_saved_line,x
    inx
    bne @save
    ldy data_begin
@copy:
    cpy data_end
    beq @parse
    lda (basic_pointer),y
    sta basic_line,x
    inx
    iny
    bra @copy
@parse:
    stz num_wide
    stz basic_line,x
    stz num_value
    stz num_value+1
    stz num_fraction
    stz num_fraction+1
    txa
    clc
    beq @restore
    ldx #0
    ldy #0
    lda basic_line
    cmp #'+'
    beq @signed
    cmp #'-'
    bne @literal
@signed:
    iny
    lda basic_line,y
@literal:
    cmp #'$'
    beq @factor
    cmp #'%'
    beq @factor
    cmp #'.'
    beq @factor
    cmp #'0'
    bcc @bad
    cmp #'9'+1
    bcs @bad
@factor:
    stz num_depth
    jsr num_factor
    bcs @restore
    lda basic_line,x
    cmp #1
    bra @restore
@bad:
    sec
@restore:
    ldx #0
@byte:
    lda data_saved_line,x
    sta basic_line,x
    inx
    bne @byte
    rts

data_rem: .byte "REM"
data_keyword: .byte "DATA"

; Find the end of the field, skipping delimiters inside quotes.
data_field_end:
    lda (basic_pointer),y
    beq @done
    cmp #','
    beq @done
    cmp #':'
    beq @done
    iny
    cmp #34
    bne data_field_end
@quoted:
    lda (basic_pointer),y
    beq @done
    iny
    cmp #34
    bne @quoted
    bra data_field_end
@done:
    rts

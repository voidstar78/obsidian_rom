; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"

input_active = $b739
input_keyword_start = $b737
input_prompt_width = input_field_offset
; INPUT owns these bank-0 SAVE pages until the statement completes.
input_statement_buffer = save_buffer
input_field_buffer = save_buffer+$100
input_field_offset = $b732
input_field_start = $b733
input_field_length = $b734
input_source_index = $b74d

input_direct_error:
    lda #ch_bad_direct
    sta num_error
    sec
    rts

basic_input_console_keyword_rom:
    stx input_keyword_start
    txa
    clc
    adc #5
    tax
    jsr bank4_basic_spaces
    cmp #34
    bne @prompt
    inx
    stx input_source_index
@prompt_text:
    lda basic_line,x
    jeq input_invalid_keyword_rom
    inx
    cmp #34
    bne @prompt_text
    jsr bank4_basic_spaces
    cmp #';'
    jne input_invalid_keyword_rom
    inx
    phx
    ldx input_source_index
@emit:
    lda basic_line,x
    inx
    cmp #34
    beq @end
    jsr keyword_call_console_putc
    bra @emit
@end:
    plx
@prompt:
    lda basic_running
    bne :+
    lda screen_column
    jeq input_direct_error
    lda #13
    jsr keyword_call_console_putc
    jmp input_direct_error
:
    stx input_source_index
    lda #'?'
    jsr keyword_call_console_putc
    jsr input_read_response
    lda input_field_buffer
    jeq input_done
@target:
    jsr bank4_basic_spaces
    stz num_depth
    stz ch_string
    jsr string_check_rom
    bcs @numeric
    jsr string_reference_ext_rom
    jcs input_invalid_keyword_rom
    sty ch_target
    inc ch_string
    bra @field
@numeric:
    jsr var_reference_ext_rom
    jcs input_invalid_keyword_rom
    lda var_pointer
    sta ch_addr
    lda var_pointer+1
    sta ch_addr+1
    lda var_integer
    sta ch_int
@field:
    stx input_source_index
    stz input_field_start
    stz input_field_length
    jsr input_parse_field
    ; R49 commits the valid prefix before requesting a fresh record.
    ; Keep the parser status across the store, including an empty field.
    php
    stz num_error
    lda ch_string
    beq @number
    ldy ch_target
    jsr keyword_call_input_store_string
    bra @stored
@number:
    jsr input_literal
@stored:
    bcc @commit
    pla
    lda num_error
    cmp #ch_bad_data
    jeq input_redo
    jmp input_invalid_keyword_rom
@commit:
    plp
    jcs input_redo
@next:
    ldx input_source_index
    jsr bank4_basic_spaces
    cmp #0
    beq input_complete
    cmp #','
    jne input_invalid_keyword_rom
    inx
    lda ch_more
    jne @target
    stx input_source_index
    lda #'?'
    jsr keyword_call_console_putc
    lda #'?'
    jsr keyword_call_console_putc
    jsr input_read_response
    jmp @target

input_redo:
    stz num_error
    ldx #0
@print:
    lda input_redo_message,x
    beq @done
    jsr keyword_call_console_putc
    inx
    bra @print
@done:
    ldx input_keyword_start
    jmp basic_input_console_keyword_rom
input_redo_message: .byte "?REDO FROM START",13,0

input_complete:
    lda ch_more
    ora ch_stop
    beq input_done
input_extra:
    ldx #0
@extra:
    lda input_extra_message,x
    beq input_done
    jsr keyword_call_console_putc
    inx
    bra @extra
input_done:
    clc
    rts
input_extra_message: .byte "?EXTRA IGNORED",13,0

input_interrupted:
    ldx basic_statement
    jsr basic_remember_keyword_rom
    jmp basic_break_result_keyword_rom

input_invalid_keyword_rom:
    sec
    rts

input_read_response:
    lda #' '
    jsr keyword_call_console_putc
input_read_unprompted:
    lda screen_column
    sta input_prompt_width
    ldy #0
@save:
    lda basic_line,y
    sta input_statement_buffer,y
    iny
    bne @save
    inc input_active
    jsr keyword_call_editor_read_line
    stz input_active
    ldx input_prompt_width
@shift:
    ldy #0
@field:
    lda basic_line,x
    cmp #$83
    bne :+
    lda #3
:
    sta input_field_buffer,y
    cmp #0
    beq @ready
    inx
    iny
    bne @field
@ready:
    sty ch_end
    stz ch_stop
    stz ch_more
    stz ch_mode
    stz input_field_offset
    jsr input_restore_statement
    ldx input_source_index
    clc
    rts
input_restore_statement:
    ldy #0
@copy:
    lda input_statement_buffer,y
    sta basic_line,y
    iny
    bne @copy
    rts

; Share decimal conversion, destination range checks and field syntax
; with INPUT#. Radix literals also use a bounded source. Never evaluate
; a keyboard response as an expression.
input_literal:
    ldx input_field_start
    lda input_field_buffer,x
    cmp #'$'
    beq @hex
    cmp #'%'
    beq @binary
    lda input_field_length
    ldy #>input_field_buffer
    jsr mb_val
    lda z:md_cursor
    cmp input_field_length
    beq @save
    jsr input_save_number
    bcs @fail
    bra @retry
@binary:
    lda #1
    bra @radix
@hex:
    lda #4
@radix:
    pha
    stz decimal_pointer
    lda #>input_field_buffer
    sta decimal_pointer+1
    txa
    clc
    adc input_field_length
    sta decimal_end
    pla
    jsr num_radix_rom
    bcs @bad
@tail:
    cpx decimal_end
    beq @pack
    lda input_field_buffer,x
    inx
    cmp #' '
    beq @tail
    cmp #'2'
    bcc @bad
    cmp #'9'+1
    bcc @fail
@bad:
    lda num_error
    bne @fail
    jsr mb_from_legacy
    jsr input_save_number
    bcs @fail
@retry:
    lda #ch_bad_data
    sta num_error
@fail:
    sec
    rts
@pack:
    jsr mb_from_legacy
@save:
    jmp input_save_number

.segment "CODE"
input_store_string:
    lda input_field_length
    jsr string_prepare
    jcs input_invalid
    lda $00
    pha
    lda string_payload_bank
    sta $00
    ldx input_field_start
    ldy #0
@copy:
    cpy input_field_length
    beq @done
    lda input_field_buffer,x
    sta (string_pointer),y
    inx
    iny
    bra @copy
@done:
    pla
    sta $00
    clc
    rts
.segment "CODE"

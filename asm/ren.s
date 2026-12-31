; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"

ren_start = native_workspace+$e0
ren_step = native_workspace+$e2
ren_threshold = native_workspace+$e4
ren_slot = native_workspace+$e6
ren_offset = native_workspace+$e7
ren_target_start = native_workspace+$e8
ren_target_end = native_workspace+$e9
ren_key_index = native_workspace+$ea
ren_commit = native_workspace+$eb
ren_digits_started = native_workspace+$ec
ren_digit = native_workspace+$ed
ren_next = native_workspace+$ee
ren_retained = native_workspace+$f0
; file_overlay maps system bank 0 and invalidates the sparse runtime index.
; REN walks the linked records directly, so the whole index page is free.
ren_map_low = line_index
ren_map_high = line_index+ren_map_capacity
.assert ren_map_capacity*2 <= line_index_capacity*4, error, "RENUMBER map overlaps GOSUB frames"
ren_line = val_buffer ; REN is in-memory and does not write sectors.
ren_limit = 160
ren_map_capacity = 96
ren_max_end = native_workspace+$f2
ren_old_length = native_workspace+$f4

ren_overlay:
    lda basic_running
    jne ren_error
    lda #10
    sta ren_start
    sta ren_step
    stz ren_start+1
    stz ren_step+1
    stz ren_threshold
    stz ren_threshold+1
    jsr file_call_basic_spaces
    cmp #0
    beq @map
    jsr file_call_basic_read_number
    jcs ren_error
    lda basic_number
    sta ren_start
    lda basic_number+1
    sta ren_start+1
    jsr file_call_basic_spaces
    cmp #0
    beq @map
    jsr file_call_basic_file_comma
    jcs ren_error
    jsr file_call_basic_spaces
    jsr file_call_basic_read_number
    jcs ren_error
    lda basic_number
    sta ren_step
    lda basic_number+1
    sta ren_step+1
    jsr file_call_basic_spaces
    cmp #0
    beq @map
    jsr file_call_basic_file_comma
    jcs ren_error
    jsr file_call_basic_spaces
    ; An explicit threshold of zero, like the default, means all lines.
    cmp #'0'
    bne @threshold
    inx
    jsr file_call_basic_spaces
    cmp #0
    jne ren_error
    bra @map
@threshold:
    jsr file_call_basic_read_number
    jcs ren_error
    jsr file_call_basic_spaces
    cmp #0
    jne ren_error
    lda basic_number
    sta ren_threshold
    lda basic_number+1
    sta ren_threshold+1
@map:
    ; The temporary REN map still has 96 entries. Reject before rewriting.
    ldy #ren_map_capacity
    jsr ren_record_at
    jcs ren_error
    ldx #ren_map_capacity-1
@clear:
    stz ren_map_low,x
    stz ren_map_high,x
    dex
    bpl @clear
    stz ren_retained
    stz ren_retained+1
    jsr file_call_basic_first
@unchanged:
    jsr file_call_basic_seek
    bcc @nothing
    lda basic_candidate+1
    cmp ren_threshold+1
    bcc @keep
    bne @new
    lda basic_candidate
    cmp ren_threshold
    bcs @new
@keep:
    lda basic_candidate
    sta ren_retained
    lda basic_candidate+1
    sta ren_retained+1
    jsr file_call_basic_next
    bra @unchanged
@new:
    lda ren_retained+1
    cmp ren_start+1
    bcc @first
    jne ren_error
    lda ren_retained
    cmp ren_start
    jcs ren_error
@first:
    lda ren_start
    sta ren_next
    lda ren_start+1
    sta ren_next+1
@number:
    lda ren_next+1
    cmp #250
    jcs ren_error
    sta ren_map_high,y
    lda ren_next
    sta ren_map_low,y
    jsr file_call_basic_next
    jsr file_call_basic_seek
    bcc @rewrite
    clc
    lda ren_next
    adc ren_step
    sta ren_next
    lda ren_next+1
    adc ren_step+1
    sta ren_next+1
    jcs ren_error
    bra @number
@nothing:
    clc
    rts
@rewrite:
    lda basic_program_end
    sta ren_max_end
    lda basic_program_end+1
    sta ren_max_end+1
    stz ren_commit
    jsr ren_pass
    bcs ren_error
    stz continue_valid          ; Saved line numbers and offsets are obsolete.
    inc ren_commit
    jsr ren_pass
    bcs ren_error
    stz ren_slot
@apply:
    ldy ren_slot
    jsr ren_record_at
    bcc @applied
    ldx ren_slot
    lda ren_map_low,x
    ora ren_map_high,x
    beq @next
    ldy #2
    lda ren_map_low,x
    sta (basic_record),y
    iny
    lda ren_map_high,x
    sta (basic_record),y
@next:
    inc ren_slot
    bra @apply
@applied:
    jmp file_call_data_reset
ren_error:
    sec
    rts

; Locate an ordinal without relying on a line number being unchanged.
ren_record_at:
    tya
    tax
    jsr file_call_basic_first_record
@walk:
    jsr file_call_basic_record_present
    beq @end
    cpx #0
    beq @found
    jsr file_call_basic_follow_record
    dex
    bra @walk
@found:
    sec
    rts
@end:
    clc
    rts

; First validate all rewrites and reserve the worst positive growth.
; The second pass then edits each body while the old line numbers remain.
ren_pass:
    stz ren_slot
@line:
    ldy ren_slot
    jsr ren_record_at
    jcc @complete
    jsr file_call_basic_record_view
    ldy #0
@copy:
    lda (basic_pointer),y
    sta basic_line,y
    beq @rewrite
    iny
    bra @copy
@rewrite:
    ; Compare the rewritten size against bytes actually occupied in RAM.
    lda (basic_record)
    sec
    sbc basic_record
    sec
    sbc #5
    sta ren_old_length
    jsr ren_rewrite
    bcs @done
    lda #<ren_line
    sta basic_pointer
    lda #>ren_line
    sta basic_pointer+1
    jsr save_tokenize
    jsr crunch_save_terminator
    sty ren_offset
    lda ren_commit
    bne @write
    sec
    lda ren_offset
    sbc ren_old_length
    bcc @next
    clc
    adc ren_max_end
    sta ren_max_end
    lda ren_max_end+1
    adc #0
    sta ren_max_end+1
    cmp basic_end_cap+1
    bcc @next
    jne ren_error
    lda ren_max_end
    cmp basic_end_cap
    jcs ren_error
@write:
    ldy ren_slot
    jsr ren_record_at
    ldy #2
    lda (basic_record),y
    sta basic_number
    iny
    lda (basic_record),y
    sta basic_number+1
    jsr file_call_basic_existing_tail
    lda #<save_line_buffer
    sta basic_record_text
    lda #>save_line_buffer
    sta basic_record_text+1
    lda ren_offset
    clc
    adc #5
    tax
    jsr file_call_basic_splice
    bcs @done
@next:
    inc ren_slot
    jmp @line
@complete:
    clc
@done:
    rts

ren_rewrite:
    ldx #0
    stz ren_offset
@statement:
    ; Preserve leading spaces, then recognize REM and DATA statement bodies.
    lda basic_line,x
    cmp #' '
    bne @leading
    jsr ren_emit
    jcs ren_error
    bra @statement
@leading:
    cmp #'R'
    bne @declaration
    lda basic_line+1,x
    cmp #'E'
    bne @scan
    lda basic_line+2,x
    cmp #'M'
    beq @comment
    bra @scan
@declaration:
    cmp #'D'
    bne @scan
    lda basic_line+1,x
    cmp #'A'
    bne @scan
    lda basic_line+2,x
    cmp #'T'
    bne @scan
    lda basic_line+3,x
    cmp #'A'
    bne @scan
@data:
    lda basic_line,x
    beq @finish
    cmp #':'
    beq @colon
    cmp #34
    beq @data_quote
    jsr ren_emit
    jcs ren_error
    bra @data
@data_quote:
    jsr ren_copy_quote
    jcs ren_error
    bra @data
@comment:
    lda basic_line,x
    beq @finish
    jsr ren_emit
    jcs ren_error
    bra @comment
@scan:
    lda basic_line,x
    beq @finish
    cmp #34
    beq @quote
    cmp #':'
    beq @colon
    jsr ren_find_reference
    bcs @plain
    jsr ren_reference
    jcs ren_error
    bra @scan
@plain:
    lda basic_line,x
    jsr ren_emit
    jcs ren_error
    bra @scan
@quote:
    jsr ren_copy_quote
    jcs ren_error
    bra @scan
@colon:
    jsr ren_emit
    jcs ren_error
    jmp @statement
@finish:
    ldy ren_offset
    lda #0
    sta ren_line,y
    clc
    rts

ren_copy_quote:
    jsr ren_emit
    bcs @done
@byte:
    lda basic_line,x
    beq @done
    pha
    jsr ren_emit
    pla
    bcs @done
    cmp #34
    bne @byte
    clc
@done:
    rts

ren_emit:
    ldy ren_offset
    cpy #ren_limit
    bcs @full
    sta ren_line,y
    inc ren_offset
    inx
    clc
@full:
    rts

; Keyword matching never enters quoted, REM, or DATA bodies.
ren_find_reference:
    stx ren_target_start
    stz ren_key_index
@key:
    ldy ren_key_index
    lda ren_keywords,y
    beq @none
@compare:
    lda ren_keywords,y
    beq @matched
    cmp basic_line,x
    bne @miss
    inx
    iny
    bra @compare
@miss:
    iny
    lda ren_keywords-1,y
    bne @miss
    sty ren_key_index
    ldx ren_target_start
    bra @key
@matched:
    jsr file_call_basic_spaces
    lda basic_line,x
    sec
    sbc #'0'
    cmp #10
    bcs @none
    stx ren_target_end
    ldx ren_target_start
    clc
    rts
@none:
    ldx ren_target_start
    sec
    rts

ren_reference:
    ; Keep the keyword text, then parse and remap only its decimal target.
@prefix:
    cpx ren_target_end
    beq @target
    lda basic_line,x
    jsr ren_emit
    bcs @done
    bra @prefix
@target:
    stx ren_target_start
    jsr file_call_basic_read_number
    bcs @original
    jsr file_call_basic_seek
    bcc @original
    lda basic_candidate
    cmp basic_number
    bne @original
    lda basic_candidate+1
    cmp basic_number+1
    beq @mapped
@original:
    ldx ren_target_start
    clc
    rts
@mapped:
    lda ren_map_low,y
    ora ren_map_high,y
    beq @original
    lda ren_map_low,y
    sta basic_number
    lda ren_map_high,y
    sta basic_number+1
    stx ren_target_end
    jsr ren_decimal
    ldx ren_target_end
@done:
    rts

ren_decimal:
    stz ren_digits_started
    ldx #0
@place:
    stz ren_digit
@subtract:
    sec
    lda basic_number
    sbc file_num_print_low,x
    tay
    lda basic_number+1
    sbc file_num_print_high,x
    bcc @display
    sta basic_number+1
    sty basic_number
    inc ren_digit
    bra @subtract
@display:
    lda ren_digit
    ora ren_digits_started
    bne @show
    cpx #4
    bne @advance
@show:
    inc ren_digits_started
    lda ren_digit
    ora #'0'
    phx
    jsr ren_emit
    plx
    bcs @done
@advance:
    inx
    cpx #5
    bcc @place
    clc
@done:
    rts

ren_keywords:
    .asciiz "GOSUB"
    .asciiz "GOTO"
    .asciiz "RESTORE"
    .asciiz "RUN"
    .asciiz "THEN"
    .byte 0

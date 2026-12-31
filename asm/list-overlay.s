; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"

; LIST and the file transaction run exclusively in the DOS overlay.
list_lower = save_scratch+32
list_upper = save_scratch+34
list_since = save_scratch+36

rom_gate basic_lst, list_native_rom, 11

rom_gate basic_list_overlay, list_dispatch_rom, 11

basic_list_plain:
    jsr cmd_enable
    jsr list_body
    stz seq_emitting
    rts
list_body:
    jsr file_call_basic_first
    lda #$ff
    sta list_upper
    sta list_upper+1
    jsr file_call_basic_spaces
    cmp #0
    beq @line
    cmp #'-'
    beq @range
    jsr file_call_basic_read_number
    jcs @invalid
    jsr file_call_basic_spaces
    cmp #0
    bne @check_range
    jsr list_set_upper
    bra @line
@check_range:
    cmp #'-'
    jne @invalid
@range:
    lda basic_number
    sta list_lower
    lda basic_number+1
    sta list_lower+1
    inx
    jsr file_call_basic_spaces
    cmp #0
    beq @line
    jsr file_call_basic_read_number
    bcs @invalid
    jsr file_call_video_end
    bcs @invalid
    jsr list_set_upper
    lda list_lower
    sta basic_number
    lda list_lower+1
    sta basic_number+1
@line:
    jsr file_call_basic_seek
@candidate:
    bcc @done
    lda list_upper+1
    cmp basic_candidate+1
    bcc @done
    bne @display
    lda list_upper
    cmp basic_candidate
    bcc @done
@display:
    jsr list_poll
    bcs @done
    bit seq_emitting
    bvc :+
    lda #13
    jsr file_call_seq_emit_byte
:
    jsr file_call_basic_record_view
    lda basic_candidate
    sta num_value
    lda basic_candidate+1
    sta num_value+1
    jsr file_call_num_print_unsigned
    lda #' '
    jsr file_call_console_putc
    ldy #0
@text:
    lda (basic_pointer),y
    beq @end
    jsr file_call_console_putc
    iny
    bra @text
@end:
    bit seq_emitting
    bvs :+
    jsr file_call_console_end_statement
:
    jsr dos_next_record
    bra @candidate
@done:
    clc
    rts
@invalid:
    sec
    rts

list_set_upper:
    lda basic_number
    sta list_upper
    lda basic_number+1
    sta list_upper+1
    rts

rom_gate list_poll, list_poll_rom, 11

.segment "LIST_UI"
rom_gate list_clock, basic_clock_poll, 0
list_poll_rom:
    jsr lst_break
    bcs @stop
    lda key_ctrl
    beq @ready
    lda screen_row
    inc a
    cmp screen_height
    bcc @ready
    lda basic_jiffy
    sta list_since
@wait:
    jsr list_clock
    jsr lst_break
    bcs @stop
    lda key_ctrl
    beq @ready
    sec
    lda basic_jiffy
    sbc list_since
    cmp #60
    bcc @wait
@ready:
    clc
    rts
@stop:
    sec
    rts

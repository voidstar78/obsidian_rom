; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

editor_input_row = console_state+$0d
editor_color = console_state+$0f
editor_first = console_state+$10
editor_count = console_state+$11
editor_limit = console_state+$12
editor_index = console_state+$13
editor_saved_row = console_state+$14
editor_saved_column = console_state+$15
editor_span_rows = console_state+$16
editor_visible = console_state+$17
editor_timer = console_state+$18
editor_links = native_workspace+$64
editor_link_count = 60
editor_edited_row = console_state+$1d

editor_read_line:
    stz editor_edited_row
    lda screen_row
    sta editor_input_row
@wait:
    jsr editor_begin
    lda #1
    sta $9f27
@key:
    jsr editor_tick
    lda #key_profile_pending
    trb key_profile
    jsr editor_fetch
    bit key_profile
    bvc @ordinary
@display_profile:
    lda input_active
    bne @key
    jsr editor_end
    lda #$ff
    jsr select_boot_profile
    bcs @wait
    jsr cmd_ready
    lda screen_row
    sta editor_input_row
    jmp @wait

@ordinary:
    cmp #0
    beq @key
    pha
    jsr editor_end
    pla
    cmp #3
    bne :+
    ldy input_active
    beq :+
    jsr editor_quoted_stop
    jcc @wait
    jmp @text_cell
:
    cmp #13
    jeq @submit
    cmp #$8d
    beq @soft_return
    cmp #$11
    jeq @down
    cmp #$91
    jeq @up
    cmp #$1d
    jeq @right
    cmp #$9d
    jeq @left
    cmp #$94
    jeq @insert
    cmp #$19
    jeq @delete
    cmp #$14
    jeq @backspace
    cmp #$88
    jeq @files
    cmp #$13
    jeq @home
    cmp #$04
    jeq @end
    cmp #$93
    beq @charset
    cmp #$0b
    beq @charset
    cmp #$8e
    beq @charset
    cmp #$0e
    beq @charset
    cmp #$8f
    beq @charset
    cmp #$0f
    jne @text
@charset:
    jsr basic_print_character
    lda screen_row
    sta editor_input_row
    jmp @wait
@soft_return:
    jsr console_newline
    jmp @wait

@home:
    stz screen_column
    jmp @wait

@end:
    ; The cursor has been hidden, so inspect only the current row's cells.
    stz screen_column
    jsr console_position
    ldx #0
@end_cell:
    lda $9f23
    bne :+
    bit console_iso_face
    bmi @end_next
:
    cmp #' '
    beq @end_next
    stx screen_column
@end_next:
    lda $9f23
    inx
    cpx screen_width
    bcc @end_cell
    jmp @wait

@down:
    ldy screen_row
    iny
    cpy screen_height
    bcc @move
    jsr console_scroll_up
    jsr editor_clear_at_zero
    jmp @wait
@up:
    ldy screen_row
    bne @move
    jsr console_scroll_down
    jsr editor_clear_at_zero
    jmp @wait
@right:
    ldy screen_column
    iny
    cpy screen_width
    bcc @move
    ldy screen_row
    iny
    cpy screen_height
    jcs @wait
    lda editor_links,y
    jeq @wait
    sty screen_row
    stz screen_column
    jmp @wait
@left:
    ldy screen_column
    bne @move
    ldy screen_row
    jeq @wait
    lda editor_links,y
    jeq @wait
    dec screen_row
    lda screen_width
    dec a
    sta screen_column
    jmp @wait
@move:
    jsr editor_move
    jmp @wait

@text:
    jsr editor_check_printable
    jcs @wait
@text_cell:
    pha
    ldx screen_row
    lda screen_column
    ldy editor_links,x
    beq @text_limit
    clc
    adc screen_width
@text_limit:
    cmp #80
    pla
    jcs @wait
    jsr console_write_cell
    lda screen_column
    inc a
    cmp screen_width
    bcc @advance_column
    cmp #80
    jeq @wait
    ldx screen_row
    lda editor_links,x
    jne @wait              ; The second row is the limit.
    inx
    cpx screen_height
    bcs @new_wrap
    lda editor_links,x
    beq @new_wrap
    stx screen_row
    stz screen_column
    jmp @wait
@new_wrap:
    lda screen_row
    cmp editor_input_row
    jne @wait              ; Do not clear an unrelated displayed row.
    jsr console_next_row
    ldx screen_row
    lda #1
    sta editor_links,x
    jmp @wait
@advance_column:
    sta screen_column
    jmp @wait

@insert:
    jsr editor_copy_span
    ldx editor_index
    cpx editor_limit
    jcs @wait
    ldx editor_limit
    dex
@shift_right:
    cpx editor_index
    beq @blank_cell
    lda basic_line-1,x
    sta basic_line,x
    dex
    bra @shift_right
@blank_cell:
    lda #' '
    sta basic_line,x
    jsr editor_draw_span
    jmp @wait
@backspace:
    lda screen_column
    bne @back_column
    ldx screen_row
    lda editor_links,x
    jeq @wait
    dec screen_row
    lda screen_width
    sta screen_column
@back_column:
    dec screen_column
@delete:
    jsr editor_copy_span
    ldx editor_index
    cpx editor_limit
    jcs @wait
@shift_left:
    inx
    cpx editor_limit
    beq @last
    lda basic_line,x
    sta basic_line-1,x
    bra @shift_left
@last:
    dex
    bra @blank_cell
@submit:
    jsr editor_copy_span
    ldx editor_limit
    stz basic_line,x
    dex
@trim:
    lda basic_line,x
    cmp #' '
    bne @leave
    stz basic_line,x
    dex
    bpl @trim
@leave:
    lda input_active
    bne @advance
    ; Numbered submissions advance only after BASIC accepts their text.
    ldx #0
    jsr basic_spaces
    cmp #'0'
    bcc @direct
    cmp #'9'+1
    bcs @direct
    inc editor_edited_row
    lda editor_input_row
    sta screen_row
    stz screen_column
    rts
@direct:
@advance:
    ; Start output below the submitted span, wherever the cursor moved.
    lda editor_first
    clc
    adc editor_count
    dec a
    sta screen_row
    jmp console_newline
@files:
    lda editor_input_row
    sta screen_row
    stz screen_column
    jsr directory_console
    jmp editor_read_line

rom_gate editor_quoted_stop, editor_quoted_stop_rom, 11
.segment "LIST_UI"
rom_gate quoted_copy_span, editor_copy_span, 0
editor_quoted_stop_rom:
    jsr quoted_copy_span
    ldx input_prompt_width
    ldy #0
@scan:
    cpx editor_index
    bcs @test
    lda basic_line,x
    inx
    cmp #34
    bne @scan
    iny
    bra @scan
@test:
    tya
    lsr
    lda #$83
    rts

.segment "CODE"
; Called after BASIC accepts a numbered line.
; Preserve the displayed successor, including when the edited line wraps.
editor_advance_edited:
    lda editor_edited_row
    beq @done
    clc
    lda editor_first
    adc editor_count
    cmp screen_height
    bcs @scroll
    sta screen_row
    stz screen_column
@done:
    rts
@scroll:
    dec a
    sta screen_row
    jmp console_newline

editor_clear_at_zero:
    lda screen_column
    pha
    stz screen_column
    jsr console_clear_row
    pla
    sta screen_column
    rts

editor_save_span:
    lda screen_column
    sta editor_saved_column
    lda screen_row
    sta editor_saved_row
    jsr editor_find_span
    lda editor_saved_column
    ldx editor_saved_row
    cpx editor_first
    beq @index
    clc
    adc screen_width
@index:
    sta editor_index
    lda editor_first
    sta screen_row
    stz screen_column
    lda editor_count
    sta editor_span_rows
    ldx #0
    rts

editor_copy_span:
    jsr editor_save_span
@row:
    jsr console_position
    ldy screen_width
@read:
    lda $9f23
    jsr editor_decode_cell
    sta basic_line,x
    lda $9f23
    inx
    dey
    bne @read
    inc screen_row
    dec editor_span_rows
    bne @row
    bra editor_restore_span

rom_gate editor_check_printable, editor_check_printable_rom, 12

.segment "BANNEX"
; Controls reach the dedicated handlers above. Accept the ordinary and
; high printable ranges for both PETSCII and the ISO face.
editor_check_printable_rom:
    cmp #$20
    bcc @reject
    cmp #$7f
    bcc @done
    cmp #$a0
    bcc @reject
    clc
@done:
    rts
@reject:
    sec
    rts

.segment "LIST_UI"
editor_decode_cell_rom:
    bit console_iso_face
    bmi @raw
    cmp #$5e                 ; The pi glyph becomes BASIC's pi token.
    bne :+
    lda #$ff
    rts
:
    cmp #$20
    bcc @letters
    cmp #$40
    bcc @done
    cmp #$60
    bcc @shifted
    cmp #$80
    bcs @done
    eor #$c0
    rts
@letters:
    ora #$40
    rts
@shifted:
    ; PETSCII $C0-$DF encode into screen codes $40-$5F.
    ora #$80
    rts
@raw:
    cmp #0
    bne @done
    lda #' '
@done:
    rts
.segment "CODE"

editor_draw_span:
    jsr editor_save_span
@row:
    jsr console_position
    ldy screen_width
@write:
    lda basic_line,x
    jsr console_encode_cell
    sta $9f23
    lda console_attribute
    sta $9f23
    inx
    dey
    bne @write
    inc screen_row
    dec editor_span_rows
    bne @row
editor_restore_span:
    lda editor_saved_row
    sta screen_row
    lda editor_saved_column
    sta screen_column
    rts

editor_tick:
    lda $9f27
    and #1
    beq @done
    sta $9f27
    jsr basic_clock_increment
    jmp ext_frame
@done:
    rts
rom_gate editor_begin, cursor_begin, 8
rom_gate editor_end, cursor_end, 8
rom_gate editor_show_cursor, cursor_show, 8
rom_gate editor_hide_cursor, cursor_hide, 8
rom_gate editor_fetch, editor_fetch_impl, 8
rom_gate ext_frame, frame_tick, 8

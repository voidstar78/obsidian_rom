; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "LIST_UI"
rom_gate lst_spaces, basic_spaces, 0
rom_gate lst_number, basic_read_number, 0
rom_gate lst_put, console_putc, 0
rom_gate lst_newline, console_end_statement, 0
; Both listing modes stop on carry and queue ordinary type-ahead.
rom_gate lst_break, keyboard_break_check, 0
rom_gate lst_plain, basic_list_plain, 2

; Only interactive, nonredirected LIST can enter the highlighter. Keep
; legacy closed and open-ended ranges, including LIST -100 and LIST 10-.
list_dispatch_rom:
    lda startup_options
    and #option_list_alias
    beq @plain
    lda basic_running
    ora cmd_active
    bne @plain
    phx
    jsr lst_spaces
    cmp #'-'
    beq @leading_dash
@digits:
    cmp #'0'
    bcc @after_digits
    cmp #'9'+1
    bcs @after_digits
    inx
    lda basic_line,x
    bra @digits
@after_digits:
    jsr lst_spaces
    cmp #'-'
    beq @range
    bra @color
@leading_dash:
    inx
    jsr lst_spaces
    cmp #0
    beq @color
@range:
    plx
@plain:
    jmp lst_plain
@color:
    plx
    ; LST-style paging and suffixes use the native parser.


; Keep page positions as line numbers so edits cannot leave stale pointers.
; The DOS state page is already reserved and cleared by cold reset.
lst_resume = fat_kib_cached+2
lst_top = lst_resume+2
lst_anchor = lst_top+2
.assert lst_anchor+2 <= dos_workspace+$100, error, "LST state exceeds DOS page"

; This scratch is shared with SAVE and MENU only while displaying a listing.
lst_wanted = save_scratch
lst_line = save_scratch+2
lst_link = save_scratch+4
lst_previous = save_scratch+6
lst_stop_at = save_scratch+8
lst_rows = save_scratch+10
lst_limit = save_scratch+12
lst_columns = save_scratch+13
lst_indent = save_scratch+14
lst_flags = save_scratch+15
lst_color = save_scratch+16
lst_stream = save_scratch+17
lst_length = save_scratch+18
lst_state = save_scratch+19
lst_ink_color = save_scratch+20
lst_printed = save_scratch+21
lst_match_start = save_scratch+22
lst_match_token = save_scratch+23
lst_depth = save_scratch+24
lst_next = save_scratch+25
; Indentation scanning finishes before the renderer uses the ink scratch.
lst_body_seen = lst_ink_color
lst_indent_limit = lst_printed

lst_scan_quote = $80
lst_scan_data = $40
lst_scan_next = $20

; Flags: bit 7 suppresses pagination, bit 6 walks pages without writing.
; Preserve BASIC parsing registers and existing file and console routing.
list_native_rom:
    jsr lst_parse
    bcc :+
    rts
:
    phx
    phy
    lda basic_pointer
    pha
    lda basic_pointer+1
    pha
    lda save_src
    pha
    lda save_src+1
    pha
    lda seq_emitting
    pha
    stz seq_emitting
    lda console_attribute
    sta lst_color
    lda screen_height
    sec
    sbc #4
    sta lst_limit
    bit lst_flags
    bvc @render
    jsr lst_find_previous
@render:
    lda screen_column
    beq :+
    jsr lst_newline
:
    jsr lst_seek
    jsr lst_reset_rows
    jsr lst_present
    beq @empty
    jsr lst_get_line
    lda lst_line
    sta lst_top
    lda lst_line+1
    sta lst_top+1
@next:
    jsr lst_break
    bcs @remember
    jsr lst_render_line
    jsr lst_present
    beq @empty
    jsr lst_get_line
    bit lst_flags
    bmi @next
    lda lst_rows+1
    bne @pause
    lda lst_rows
    cmp lst_limit
    bcc @next
@pause:
    jsr lst_restore_color
    ldy #0
@prompt:
    lda lst_prompt,y
    beq @prompt_end
    jsr lst_put
    iny
    bra @prompt
@prompt_end:
    jsr lst_newline
@remember:
    lda lst_line
    sta lst_resume
    lda lst_line+1
    sta lst_resume+1
    bra @restore
@empty:
    stz lst_resume
    stz lst_resume+1
@restore:
    jsr lst_restore_color
    pla
    sta seq_emitting
    pla
    sta save_src+1
    pla
    sta save_src
    pla
    sta basic_pointer+1
    pla
    sta basic_pointer
    ply
    plx
    clc
    rts

lst_prompt: .asciiz "(LST TO CONTINUE)"

lst_parse:
    stz lst_flags
    lda lst_resume
    sta lst_wanted
    lda lst_resume+1
    sta lst_wanted+1
    jsr lst_spaces
    cmp #0
    beq @valid
    cmp #'-'
    beq @previous
    cmp #'+'
    beq @stream
    cmp #'='
    beq @stream
    jsr lst_number
    bcs @done
    jsr lst_spaces
    cmp #0
    bne @bad
    lda basic_number
    sta lst_wanted
    sta lst_anchor
    lda basic_number+1
    sta lst_wanted+1
    sta lst_anchor+1
    bra @success
@previous:
    lda #$40
    bra @suffix
@stream:
    lda #$80
@suffix:
    sta lst_flags
    inx
    jsr lst_spaces
    cmp #0
    bne @bad
@valid:
    bit lst_flags
    bvs @success
    lda lst_wanted
    ora lst_wanted+1
    bne @success
    stz lst_anchor
    stz lst_anchor+1
@success:
    clc
@done:
    rts
@bad:
    sec
    rts

; Locate the prior page by replaying its layout from the selected anchor.
; The same row counter handles 22-column wrapping and indented lines.
lst_find_previous:
    lda lst_top
    sta lst_stop_at
    lda lst_top+1
    sta lst_stop_at+1
    lda lst_anchor
    sta lst_wanted
    lda lst_anchor+1
    sta lst_wanted+1
    jsr lst_seek
    jsr lst_reset_rows
@walk:
    jsr lst_present
    beq @done
    jsr lst_get_line
    lda lst_line+1
    cmp lst_stop_at+1
    bcc @before
    bne @done
    lda lst_line
    cmp lst_stop_at
    bcs @done
@before:
    lda lst_rows
    ora lst_rows+1
    bne @render
    lda lst_line
    sta lst_previous
    lda lst_line+1
    sta lst_previous+1
@render:
    jsr lst_render_line
    lda lst_rows+1
    bne @page
    lda lst_rows
    cmp lst_limit
    bcc @walk
@page:
    lda lst_previous
    sta lst_wanted
    lda lst_previous+1
    sta lst_wanted+1
    jsr lst_reset_rows
    bra @walk
@done:
    stz lst_flags
    rts

lst_reset_rows:
    stz lst_rows
    stz lst_rows+1
    stz lst_columns
    rts

lst_seek:
    lda basic_program_origin
    sta basic_pointer
    lda basic_program_origin+1
    sta basic_pointer+1
    stz lst_depth
@next:
    jsr lst_present
    beq @done
    jsr lst_get_line
    lda lst_line+1
    cmp lst_wanted+1
    bcc @skip
    bne @done
    lda lst_line
    cmp lst_wanted
    bcs @done
@skip:
    ; Calculate nesting from preceding lines even on a direct page jump.
    jsr lst_body_pointer
    jsr lst_scan_loops
    jsr lst_body_follow
    bra @next
@done:
    rts

lst_present:
    ldy #1
    lda (basic_pointer),y
    ora (basic_pointer)
    rts
lst_get_line:
    ldy #2
    lda (basic_pointer),y
    sta lst_line
    iny
    lda (basic_pointer),y
    sta lst_line+1
    rts
lst_follow:
    ldy #1
    lda (basic_pointer),y
    tax
    lda (basic_pointer)
    sta basic_pointer
    stx basic_pointer+1
    rts

lst_body_pointer:
    lda (basic_pointer)
    sta lst_next
    ldy #1
    lda (basic_pointer),y
    sta lst_next+1
    clc
    lda basic_pointer
    adc #4
    sta basic_pointer
    bcc :+
    inc basic_pointer+1
:
    jmp resident_expand_rom

lst_render_line:
    jsr lst_body_pointer
    jsr lst_scan_loops
    lda #$0e
    jsr lst_ink
    jsr lst_decimal
    lda #' '
    jsr lst_emit
    ldx lst_indent
    beq @body
    lda #' '
@indent:
    jsr lst_emit
    dex
    bne @indent
@body:
    stz lst_state
    ldy #0
    bit lst_flags
    bvc @char
@measure:
    lda (basic_pointer),y
    jeq @end
    jsr lst_emit
    iny
    bra @measure
@char:
    lda (basic_pointer),y
    jeq @end
    lda lst_state
    cmp #$20
    jeq @remark_char
    bit lst_state
    jmi @string
    lda (basic_pointer),y
    jvs @literal
    cmp #'"'
    jeq @open
    cmp #'$'
    beq @suffix
    cmp #'%'
    beq @suffix
    cmp #'.'
    beq @numeric
    cmp #'0'
    bcc @word
    cmp #'9'+1
    bcs @word
    lda lst_state
    and #lst_variable
    bne @name_glyph
    bra @numeric
@suffix:
    lda lst_state
    and #lst_variable
    beq @numeric
    lda #lst_variable
    trb lst_state
    bra @name_glyph
@numeric:
    stz lst_state
    jsr lst_numeric
    bra @char
@word:
    jsr lst_word
    bne @keyword
    lda (basic_pointer),y
    cmp #'A'
    jcc @ordinary
    cmp #'Z'+1
    jcs @ordinary
    lda #lst_variable
    tsb lst_state
@name_glyph:
    lda #$0f
    jsr lst_ink
    jmp @reload
@keyword:
    stz lst_state
    lda #3
    jsr lst_ink
    lda lst_match_token
    cmp #$8f             ; REM: the remaining bytes are a comment.
    beq @comment
    cmp #$83             ; DATA: keep literal content until a colon.
    bne @write_word
    lda #$40
    sta lst_state
@write_word:
    lda (basic_pointer),y
    jsr lst_emit
    iny
    dex
    bne @write_word
    jmp @char
@comment:
    lda #$20
    sta lst_state
    bra @write_word
@literal:
    cmp #':'
    beq @colon
    cmp #'"'
    bne @ordinary
@open:
    lda lst_state
    ora #$80
    sta lst_state
    lda #5
    jsr lst_ink
    lda #'"'
    bra @emit
@string:
    lda #5
    jsr lst_ink
    lda (basic_pointer),y
    cmp #'"'
    bne @emit
    lda lst_state
    and #$40
    sta lst_state
    lda #'"'
    bra @emit
@remark_char:
    lda #$0c
    jsr lst_ink
    bra @reload
@colon:
    stz lst_state
@ordinary:
    lda #lst_variable
    trb lst_state
    jsr lst_restore_color
@reload:
    lda (basic_pointer),y
@emit:
    cmp #32
    bcc @control
    cmp #127
    bcc @glyph
    cmp #160
    bcs @glyph
@control:
    lda #'.'
@glyph:
    jsr lst_emit
    iny
    jmp @char
@end:
    jsr lst_restore_color
    lda lst_columns
    beq lst_body_follow
    jsr lst_row
    bit lst_flags
    bvs lst_body_follow
    jsr lst_newline
lst_body_follow:
    lda lst_next
    sta basic_pointer
    lda lst_next+1
    sta basic_pointer+1
    rts

lst_variable = $01                 ; Match the BASIC name through its suffix.

; Paint uninterrupted numeric runs so hex letters and exponent digits
; cannot start a variable. The caller has already handled type suffixes.
lst_numeric:
    lda #7
    jsr lst_ink
    lda (basic_pointer),y
    cmp #'$'
    beq @hex_start
    cmp #'%'
    jeq @binary_start
@decimal:
    jsr lst_emit
    iny
    lda (basic_pointer),y
    cmp #'.'
    beq @decimal
    cmp #'E'
    beq @exponent
    cmp #'0'
    bcc @done
    cmp #'9'+1
    bcc @decimal
@done:
    rts
@exponent:
    ; An exponent marker needs a following digit after any sign.
    phy
    iny
    lda (basic_pointer),y
    cmp #'+'
    beq @sign
    cmp #'-'
    bne @check
@sign:
    iny
    lda (basic_pointer),y
@check:
    cmp #'0'
    bcc @unwind
    cmp #'9'+1
    bcs @unwind
    ply
    lda #'E'
    jsr lst_emit
    iny
    lda (basic_pointer),y
    cmp #'+'
    beq @emit_sign
    cmp #'-'
    bne @digits
@emit_sign:
    jsr lst_emit
    iny
    lda (basic_pointer),y
@digits:
    jsr lst_emit
    iny
    lda (basic_pointer),y
    cmp #'0'
    bcc @done
    cmp #'9'+1
    bcc @digits
    rts
@unwind:
    ply
    rts
@hex_start:
    jsr lst_emit
    iny
@hex:
    lda (basic_pointer),y
    cmp #'0'
    bcc @done
    cmp #'9'+1
    bcc @hex_digit
    cmp #'A'
    bcc @done
    cmp #'F'+1
    bcs @done
    ; A compact infix AND may follow a hexadecimal literal without a space.
    cmp #'A'
    bne @hex_digit
    phy
    iny
    lda (basic_pointer),y
    cmp #'N'
    bne @hex_a
    iny
    lda (basic_pointer),y
    cmp #'D'
    beq @unwind
@hex_a:
    ply
    lda #'A'
@hex_digit:
    jsr lst_emit
    iny
    bra @hex
@binary_start:
    jsr lst_emit
    iny
    lda (basic_pointer),y
    cmp #'0'
    bcc @done
    cmp #'1'+1
    bcc @binary_start
    rts

; Count columns for the dry run and actual drawing, without touching IRQ.
lst_emit:
    bit lst_flags
    bvs :+
    phx
    phy
    pha
    jsr lst_put
    pla
    ply
    plx
:
    pha
    inc lst_columns
    lda lst_columns
    cmp screen_width
    bcc :+
    jsr lst_row
:
    pla
    rts
lst_row:
    stz lst_columns
    inc lst_rows
    bne :+
    inc lst_rows+1
:
    rts

lst_ink:
    bit lst_flags
    bvs @done
    sta lst_ink_color
    lda lst_color
    and #$f0
    ora lst_ink_color
    sta console_attribute
    ; Compare the two nibbles explicitly so foreground never disappears.
    lda lst_color
    lsr
    lsr
    lsr
    lsr
    cmp lst_ink_color
    bne @done
    lda lst_color
    and #$f0
    ora #1
    cmp #$11
    bne :+
    lda #$10
:
    sta console_attribute
@done:
    rts
lst_restore_color:
    lda lst_color
    sta console_attribute
    rts

; Print the unsigned line number with the same wrapping as source text.
lst_decimal:
    lda lst_line
    sta lst_link
    lda lst_line+1
    sta lst_link+1
    stz lst_printed
    ldx #0
@place:
    ldy #'0'
@subtract:
    sec
    lda lst_link
    sbc lst_decimal_lo,x
    pha
    lda lst_link+1
    sbc lst_decimal_hi,x
    bcc @number
    sta lst_link+1
    pla
    sta lst_link
    iny
    bra @subtract
@number:
    pla
    cpy #'0'
    bne @print
    lda lst_printed
    bne @print
    cpx #4
    bne @next
@print:
    inc lst_printed
    tya
    jsr lst_emit
@next:
    inx
    cpx #5
    bne @place
    rts
lst_decimal_lo: .lobytes 10000,1000,100,10,1
lst_decimal_hi: .hibytes 10000,1000,100,10,1

; Track lexical FOR/NEXT nesting across records. Leading NEXT (including
; a variable list) outdents the current line. Once a statement has begun,
; loop changes apply only to following lines. Quoted text, DATA and REM
; cannot change the depth.
lst_scan_loops:
    lda lst_depth
    sta lst_indent
    stz lst_state
    stz lst_body_seen
    ldy #0
@scan:
    lda (basic_pointer),y
    jeq @indent_width
    cmp #'"'
    beq @quote
    bit lst_state
    bmi @advance
    cmp #':'
    beq @colon
    bvs @advance
    cmp #' '
    beq @advance
    ldx lst_state
    cpx #lst_scan_next
    beq @next_list
    cmp #'F'
    beq @word
    cmp #'N'
    beq @word
    cmp #'R'
    beq @word
    cmp #'D'
    bne @body
@word:
    jsr lst_word
    beq @body
    cmp #$8f          ; REM ends the scan.
    beq @indent_width
    cmp #$82          ; NEXT optionally closes further loops after commas.
    beq @close
    cmp #$81
    beq @open
    cmp #$83
    bne @body_word
    lda #lst_scan_data
    sta lst_state
    bra @body_word
@open:
    lda lst_depth
    cmp #$ff
    beq @body_word
    inc lst_depth
@body_word:
    lda #1
    sta lst_body_seen
@skip_word:
    tya
    clc
    adc lst_length
    tay
    bra @scan
@close:
    lda #lst_scan_next
    sta lst_state
    jsr lst_close_loop
    bra @skip_word
@next_list:
    cmp #','
    bne @advance
    jsr lst_close_loop
    bra @advance
@quote:
    lda lst_state
    eor #lst_scan_quote
    sta lst_state
@body:
    lda #1
    sta lst_body_seen
    bra @advance
@colon:
    stz lst_state
@advance:
    iny
    jmp @scan
@indent_width:
    ; Cap the rendered prefix to a quarter of the screen, as in LSTCHAIN.
    lda screen_width
    lsr
    lsr
    sta lst_indent_limit
    lda lst_indent
    cmp #$80
    bcs @cap
    asl
    cmp lst_indent_limit
    bcc @store
@cap:
    lda lst_indent_limit
@store:
    sta lst_indent
    rts

lst_close_loop:
    lda lst_depth
    beq @done
    dec a
    sta lst_depth
    ldx lst_body_seen
    bne @done
    sta lst_indent
@done:
    rts

; Use SAVE's vocabulary in place in ROM. Longest words appear first,
; including forms without spaces, such as FORI=1TO3.
lst_word:
    lda (basic_pointer),y
    cmp #'A'
    bcc @miss
    cmp #'Z'+1
    bcs @miss
    sty lst_match_start
    lda #<lst_words
    sta save_src
    lda #>lst_words
    sta save_src+1
@entry:
    lda (save_src)
    beq @reset_miss
    sta lst_length
    tax
    lda #3
    sta lst_stream
    ldy lst_match_start
@compare:
    lda (basic_pointer),y
    beq @advance
    phy
    ldy lst_stream
    cmp (save_src),y
    beq :+
    ply
    bra @advance
:
    ply                 ; Restore the index after testing CMP's flags.
    iny
    inc lst_stream
    dex
    bne @compare
    ldy #1
    lda (save_src),y
    sta lst_match_token
    ldy lst_match_start
    ldx lst_length
    rts
@advance:
    lda lst_length
    clc
    adc #3
    adc save_src
    sta save_src
    bcc @entry
    inc save_src+1
    bra @entry
@reset_miss:
    ldy lst_match_start
@miss:
    lda #0
    rts

lst_words:
.include "save-tokens.inc"

list_ui_nmi:
    rti
.segment "LIST_UI_VECTORS"
    .word list_ui_nmi, reset, irq_entry

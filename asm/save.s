; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"
save_line_buffer = statement_string_buffer
save_buffer = $aa00
save_scratch = $bfb0 ; RAM bank 0, free after the transcendental workspace
save_length = save_scratch
save_line_length = save_scratch+2
save_state = save_scratch+3
save_token_len = save_scratch+4
save_token_byte = save_scratch+5
save_line_end = save_scratch+6
save_replace = save_scratch+44
save_old_count = save_scratch+45
save_old_index = save_scratch+46
save_old_chain = $b7b0
save_old_max = 16
save_error_code = $b721
save_spill_page = $b722

files_dispatch:
    lda file_operation
    cmp #3
    jeq menu_overlay
    cmp #4
    jeq help_overlay
    cmp #5
    jeq ren_overlay
    cmp #6
    jeq directory_console_overlay
    cmp #7
    jeq basic_list_overlay
    cmp #8
    jeq basic_error_overlay
    cmp #9
    jeq boot_overlay
    cmp #10
    beq edit_save_raw
    cmp #11
    jeq basic_dos_statement
    cmp #12
    jeq seq_open
    cmp #13
    jeq seq_close
    cmp #14
    jeq seq_print
    cmp #18
    jeq seq_input
    cmp #15
    jeq seq_input
    cmp #16
    jeq basic_bsave_rom
    jsr save_main
    bcc @done
    ldx save_error_code
    beq @done
    ldy save_messages-1,x
@message:
    lda save_messages,y
    beq @ready
    jsr file_call_console_putc
    iny
    bra @message
@ready:
    clc
@done:
    rts

edit_save_raw:
    lda edit_replace
    sta save_replace
    stz save_error_code
    stz save_old_count
    ldx #10
@name:
    lda edit_write_name,x
    sta load_name,x
    dex
    bpl @name
    lda edit_write_length
    sta save_length
    lda edit_write_length+1
    sta save_length+1
    jsr save_raw
    bcs @failed
    stz command_reply
    stz dir_status
    rts
@failed:
    lda save_error_code
    cmp #2
    bne @error
    lda edit_replace
    bne @error
    lda #command_file_exists_reply
    sta command_reply
@error:
    sec
    rts
save_raw:
    jsr save_directory
    bcs @done
    jsr save_collect_old
    bcs @done
    jsr save_editor_allocate
    bcs @done
    jmp save_commit
@done:
    rts

save_messages:
    .byte save_msg_device-save_messages,save_msg_exists-save_messages
    .byte save_msg_full-save_messages,save_msg_error-save_messages
    .byte load_msg_missing-save_messages,load_msg_invalid-save_messages,load_msg_limit-save_messages
    .byte save_msg_hybrid-save_messages
save_msg_device: .byte "?DEVICE 8 SAVE UNAVAILABLE",13,0
save_msg_exists: .byte "?FILE EXISTS",13,0
save_msg_full: .byte "?NO SPACE FOR SAVE",13,0
save_msg_error: .byte "?DISK WRITE ERROR",13,0
load_msg_missing: .byte "?FILE OPEN ERROR",13,0
load_msg_invalid: .byte "?INVALID BASIC PRG",13,0
load_msg_limit: .byte "?BASIC PROGRAM TOO LARGE",13,0
save_msg_hybrid: .byte "?HYBRID SAVE UNAVAILABLE",13,0

save_main:
    stz save_error_code
    stz save_replace
    stz save_old_count
    lda file_operation
    cmp #1
    beq @channels
    lda basic_running
    jne file_unavailable
@channels:
    lda stream_lfn
    ora dir_open_file
    ora browse_lfn
    jne file_unavailable
    lda fat_enabled
    jeq file_unavailable
    jsr file_call_basic_spaces
    cmp #34
    jne save_syntax
    inx
    lda basic_line,x
    cmp #'@'
    bne @plain_path
    lda file_operation
    jne save_syntax
    inx
    lda basic_line,x
    cmp #':'
    jne save_syntax
    inx
    inc save_replace
@plain_path:
    stx basic_file_start
    lda #1
    jsr file_scan_quoted
    jcs save_syntax
    sty basic_times_two
    jsr file_call_basic_spaces
    cmp #0
    beq @filename
    ; F3 writes LOAD " in place on a directory row. In direct mode,
    ; allow the exact PRG annotation at the directory's type column.
    cmp #'P'
    bne @device
    ldy file_operation
    cpy #1
    bne @device
    ldy basic_running
    bne @device
    ldy basic_file_start
    cpy #directory_quote_column+1
    bne @device
    cpx #directory_type_column
    bne @device
    lda basic_line+1,x
    cmp #'R'
    bne @device
    lda basic_line+2,x
    cmp #'G'
    bne @device
    lda basic_line+3,x
    beq @filename
@device:
    jsr file_call_basic_file_comma
    jcs save_syntax
    jsr file_call_basic_file_byte
    jcs save_syntax
    cmp #8
    jne file_unavailable
    lda file_operation
    cmp #1
    bne @check_end
    jsr file_call_basic_spaces
    cmp #','
    bne @check_end
    stx basic_file_sa       ; The device expression has already been evaluated.
    ldx basic_file_start
    dex
    jmp io_load_addressed
@check_end:
    jsr file_call_video_end
    jcs save_syntax
@filename:
    lda basic_times_two
    ldx basic_file_start
    ldy #>basic_line
    jsr file_call_kernal_setnam
    lda file_operation
    cmp #2
    jeq basload_program
    cmp #1
    bne @save
    lda #0
    jsr load_program_secondary
    jmp load_basic_status
@save:
    lda basic_program_origin
    cmp #<basic_program_start
    jne save_hybrid
    lda basic_program_origin+1
    cmp #>basic_program_start
    jne save_hybrid
    lda seq_lfn
    jne file_unavailable
    lda save_replace
    sta seq_replace
    jsr seq_open_path
    bcs @done
    jsr save_serialize
    jsr seq_close
    jcc basic_transfer_end
    lda save_error_code
    jeq save_io_error
    sec
@done:
    rts

load_basic_status:
    jcc basic_transfer_end
    lda save_error_code
    cmp #5
    beq @missing
    sec
    rts
@missing:
    lda #$42
    jmp basic_transfer_status

; Scan after the opening quote. Return the filename length in Y.
; With no closing quote, accept a final comma and device number.
file_scan_quoted:
    sta basic_times_two
    ldy #0
@byte:
    lda basic_line,x
    cmp #34
    beq @quote
    cmp #0
    beq @end_of_line
    cmp #','
    bne @advance
    lda basic_times_two
    cmp #1
    bne @advance
    phx
@look:
    inx
    lda basic_line,x
    beq @separator
    cmp #34
    bne @look
    plx
@advance:
    inx
    iny
    bra @byte
@separator:
    plx
    bra @trim
@end_of_line:
    lda basic_times_two
    beq @invalid
    cmp #1
    bne @done
@trim:
    phx
@previous:
    cpy #0
    beq @trim_end
    dex
    lda basic_line,x
    cmp #' '
    bne @trim_end
    dey
    bra @previous
@trim_end:
    plx
    bra @done
@quote:
    inx
@done:
    clc
    rts
@invalid:
    sec
    rts

save_hybrid:
    lda #8
    bra save_failure

save_syntax:
    sec
    rts
file_unavailable:
    lda file_operation
    jne load_missing
    lda #1
    bra save_failure
save_exists:
    lda #2
    bra save_failure
save_full:
    lda #3
    bra save_failure
save_io_error:
    lda #4
save_failure:
    sta save_error_code
    sec
    rts

save_serialize:
    lda #1
    jsr save_emit
    jcs save_abort
    lda #8
    jsr save_emit
    jcs save_abort
save_body:
    jsr file_call_basic_first
@line:
    jsr file_call_basic_seek
@candidate:
    bcc @last
    jsr file_call_basic_record_body
    jsr save_copy_tokens
    ; The third file byte corresponds to linked program address 0801.
    clc
    lda save_line_length
    adc seq_length
    sta save_line_end
    lda seq_length+1
    adc #>($0800)
    sta save_line_end+1
    clc
    lda save_line_end
    adc #4
    sta save_line_end
    bcc :+
    inc save_line_end+1
:
    lda save_line_end
    jsr save_emit
    bcs @full
    lda save_line_end+1
    jsr save_emit
    bcs @full
    lda basic_candidate
    jsr save_emit
    bcs @full
    lda basic_candidate+1
    jsr save_emit
    bcs @full
    ldx #0
    cpx save_line_length
    beq @terminator
@text:
    lda save_line_buffer,x
    jsr save_emit
    bcs @full
    inx
    cpx save_line_length
    bcc @text
@terminator:
    lda #0
    jsr save_emit
    bcs @full
    jsr dos_next_record
    bra @candidate
@last:
    lda #0
    jsr save_emit
    bcs @full
    lda #0
    jsr save_emit
    bcs @full
    rts
@full:
save_abort:
    ; seq_emit_byte marks the stream failed, so close releases its chain.
    rts

save_emit:
    ldy file_operation
    cpy #17
    beq verify_byte
    jsr bsave_put
    lda seq_error
    cmp #1
    rts

rom_gate verify_program, verify_statement, 8
rom_gate verify_binary_program, verify_binary_statement, 8

; The SAVE serializer stops at the first unequal byte or the last file
; byte. A matching prefix is a successful VERIFY even inside a line.
verify_byte:
    phx
    ldy verify_skip
    bne @skip
    ldy verify_skip+1
    beq @compare
    dec verify_skip+1
@skip:
    dec verify_skip
    bra @more
@compare:
    pha
    jsr file_call_directory_chrin
    tax
    pla
    bcs @stop
    stx save_token_byte
    cmp save_token_byte
    bne @stop
    lda dir_status
    beq @more
    cmp #$40
    bne @stop
    stz verify_failed
@stop:
    plx
    sec
    rts
@more:
    inc seq_length
    bne :+
    inc seq_length+1
:
    plx
    clc
    rts

; SAVE does not coexist with a sequential write. Map the three
; virtual staging pages occupied by system workspace onto A7-A9.
save_staging_page:
    cmp #>native_workspace
    bcc @workspace
    cmp #>SD_BUFFER_END
    bcs @done
    sec
    sbc #>native_workspace
    clc
    adc save_spill_page
    rts
@workspace:
    cmp #>dos_workspace
    bne :+
    lda #>basic_line
    rts
:
    cmp #$b5
    bcc @done
    cmp #$b8
    bcs @done
    sec
    sbc #$0e
@done:
    rts

; Keep hard literal regions. RETAIN states are normal, string, DATA,
; quoted DATA, and REM. X is the source offset, Y indexes a candidate.
.segment "DOS_TAIL"
; SAVE and VERIFY serialize the resident bytes directly.
save_copy_tokens:
    ldy #0
@copy:
    lda (basic_pointer),y
    sta save_line_buffer,y
    beq @done
    iny
    bne @copy
@done:
    sty save_line_length
    rts

.segment "DOS_CORE"
; Entry-point lexer shared by line editing and RENUMBER.
save_tokenize:
    stz save_line_length
    stz save_state
    lda basic_program_start+2
    ora basic_program_start+3
    bne :+
    lda basic_program_start+4
    cmp #$12
    bne :+
    lda basic_program_start+5
    cmp #34
    bne :+
    lda #4
    sta save_state
:
    ldx #0
@character:
    txa
    tay
    lda (basic_pointer),y
    beq @done
    ldy save_state
    cpy #4
    beq @plain
    cpy #2
    bcc @string
    cmp #':'
    bne @data_quote
    cpy #2
    bne @plain
    stz save_state
    bra @plain
@data_quote:
    cmp #34
    bne @plain
    pha
    tya
    eor #1
    sta save_state
    pla
    bra @plain
@string:
    cmp #34
    bne @match
    pha
    tya
    eor #1
    sta save_state
    pla
    bra @plain
@match:
    cpy #0
    bne @plain
    lda basic_hook_encode+1
    beq @builtin
    jsr keyword_save
    bcc @character
@builtin:
    jsr save_find_token
    bcc @character
    txa
    tay
    lda (basic_pointer),y
@plain:
    jsr save_buf
    inx
    bra @character
@done:
    rts

save_buf:
    ldy save_line_length
    sta save_line_buffer,y
    inc save_line_length
    rts

.segment "DOS_CORE"
rom_gate save_find_token, save_find_token_rom, 2

.segment "DOS_CORE"
save_find_token_rom:
    lda #<save_tokens
    sta save_src
    lda #>save_tokens
    sta save_src+1
@token:
    lda (save_src)
    beq @none
    sta save_token_len
    phx
    ldy #3
@compare:
    phy
    txa
    tay
    lda (basic_pointer),y
    ply
    cmp (save_src),y
    bne @next
    inx
    iny
    dec save_token_len
    bne @compare
    pla
    ldy #1
    lda (save_src),y
    sta save_token_byte
    cmp #$83
    bne :+
    lda #2
    sta save_state
:
    cmp #$8f
    bne :+
    lda #4
    sta save_state
:
    lda save_token_byte
    jsr save_buf
    ldy #2
    lda (save_src),y
    beq @found
    jsr save_buf
@found:
    clc
    rts
@next:
    plx
    lda (save_src)
    clc
    adc #3
    adc save_src
    sta save_src
    bcc @token
    inc save_src+1
    bra @token
@none:
    sec
    rts

save_tokens:
.include "save-tokens.inc"

.segment "DOS_CORE"

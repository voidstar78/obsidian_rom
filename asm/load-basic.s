; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"
; Share the FAT-write fields of the file-command workspace.
; The decoder uses the first eight bytes of SAVE scratch separately.
load_cache_end = save_scratch+12
load_source_bias = save_replace  ; The LOAD and SAVE lifetimes are exclusive.
load_current_link = save_scratch+14
load_previous = save_scratch+16
load_line_no = save_scratch+18
load_phase = save_scratch+20
load_prefix = save_scratch+21
load_second_token = save_scratch+22
load_byte_end = save_scratch+23
load_streaming = save_scratch+28
load_header_mode = save_scratch+29
load_header_checked = $ff     ; Boot and BASLOAD imports.
load_raw_length = save_scratch+36
load_raw_body = val_buffer
load_channel = 254
; LOAD parsing is exclusive with RPT$ staging and DEF FN evaluation.
; Keep the saved bootstrap out of the disk, cursor and PS/2 workspaces.
hybrid_prefix = save_buffer+$300
hybrid_prefix_max = 128
hybrid_destination = save_scratch+33

load_missing:
    lda #5
    jmp save_failure
load_invalid:
    lda #6
    jmp save_failure
load_limit:
    lda #7
    jmp save_failure

load_program:
    lda #load_header_checked
load_program_secondary:
    sta load_header_mode
    ; Claim a private logical channel, then close it on every read outcome.
    lda #load_channel
    ldx #8
    ldy #0
    jsr file_call_kernal_setlfs
    lda file_operation
    pha
    lda #basic_binary_read
    sta file_operation
    jsr file_call_directory_open
    pla
    sta file_operation
    bcs load_missing
    ldx #load_channel
    jsr file_call_directory_chkin
    bcs load_read_failed
    ; Ordinary file OPEN caches the first sector. A header destination
    ; outside BASIC's start uses the native transfer and keeps BASIC state.
    lda load_header_mode
    cmp #1
    bne @basic
    lda stream_lfn
    beq @basic
    lda SD_BUFFER
    cmp #<basic_program_start
    bne @absolute
    lda SD_BUFFER+1
    cmp #>basic_program_start
    beq @basic
@absolute:
    jsr load_absolute_gate
    bra @restart
@basic:
    lda #1
    sta load_streaming
    stz load_phase
    jsr load_validate
    php
    lda #load_channel
    jsr file_call_directory_close
    lda load_phase
    beq @done
    jsr file_call_storage_reset
@done:
    plp
@restart:
    bcs @return
    lda basic_running
    beq @return
    ; The program-form LOAD restarts BASIC after a successful transfer.
    ; The line cursor wraps $FFFF to the first legal line number, 0.
    lda #$ff
    sta basic_candidate
    sta basic_candidate+1
    sta run_sequential
    stz basic_resume
    stz loop_depth
    stz gosub_depth
    lda #1
    sta basic_skip
@return:
    rts

load_replace:
    lda #load_header_checked
    sta load_header_mode
    stz load_streaming
    stz load_phase
    jsr load_validate
    bcs @done
    jsr file_call_basic_clear_program
    inc load_phase
    jsr load_validate
    bcs @done
    jmp file_call_storage_reset
@done:
    rts

load_read_failed:
    lda #load_channel
    jsr file_call_directory_close
    jmp load_invalid

; BASIC LOAD commits each validated line. BASLOAD can still read its
; separate import cache using the same decoder.
load_validate:
    stz save_out
    lda #$a0
    ldx load_streaming
    bne :+
    lda #>basload_cache_start
:
    sta save_out+1
    sec
    sbc #>basic_program_start
    sta load_source_bias
    lda #<basic_program_start
    sta load_byte_end
    lda #>basic_program_start
    sta load_byte_end+1
    lda #$ff
    sta load_previous+1
    jsr load_read_address
    jcs load_invalid
    lda load_streaming
    beq @line
    jsr file_call_basic_clear_program
    inc load_phase
@line:
    jsr load_read_byte
    jcs load_invalid
    sta load_current_link
    jsr load_read_byte
    jcs load_invalid
    sta load_current_link+1
    ora load_current_link
    jeq @end
    jsr load_read_byte
    jcs load_invalid
    sta load_line_no
    jsr load_read_byte
    jcs load_invalid
    sta load_line_no+1
    ; Directory records repeat line zero and use a full 16-bit free count.
    ldy load_streaming
    beq @normal
    ldy stream_lfn
    bne @normal
    ldy dir_long
    cpy #5
    beq :+
@normal:
    cmp #250
    jcs load_invalid
    ldy load_previous+1
    cpy #$ff
    beq :+
    cmp load_previous+1
    jcc load_invalid
    bne :+
    lda load_line_no
    cmp load_previous
    jcc load_invalid
    jeq load_invalid
:
    lda load_line_no
    sta load_previous
    lda load_line_no+1
    sta load_previous+1
    jsr load_decode_line
    jcs @done
    ; The virtual source includes the leading two-byte load address.
    sec
    lda save_out
    sbc #1
    cmp load_current_link
    jne load_invalid
    sec
    lda save_out
    sbc #1
    lda save_out+1
    sbc load_source_bias
    cmp load_current_link+1
    jne load_invalid
    clc
    lda load_raw_length
    adc load_byte_end
    sta load_byte_end
    bcc :+
    inc load_byte_end+1
:
    clc
    lda load_byte_end
    adc #5
    sta load_byte_end
    lda load_byte_end+1
    adc #0
    sta load_byte_end+1
    cmp basic_end_cap+1
    bcc :+
    jne load_limit
    lda load_byte_end
    cmp basic_end_cap
    jcs load_limit
:
@commit:
    lda load_phase
    beq @next
    jsr load_append_line
@next:
    jmp @line
@end:
    lda load_streaming
    bne @stream_end
    ; Existing R49 PRGs can include a two-byte trailer after the zero link.
    sec
    lda load_cache_end
    sbc save_out
    tax
    lda load_cache_end+1
    sbc save_out+1
    jne load_invalid
    txa
    beq @complete
    cmp #2
    jne load_invalid
    bra @complete
@stream_end:
    ; A validated zero link ends ordinary BASIC. Only a one-line SYS
    ; stub can claim the bytes after it as a native payload.
    lda dir_status
    and #$40
    bne @complete
    lda stream_lfn
    beq @complete
    lda $0801
    cmp basic_program_end
    bne @complete
    lda $0802
    cmp basic_program_end+1
    bne @complete
    lda save_out+1
    cmp #$a0
    bne @complete
    lda save_out
    cmp #hybrid_prefix_max+1
    bcs @complete
    jsr load_check_sys
    jcc load_hybrid
@complete:
    clc
@done:
    rts

; Append a previously validated record with a 16-bit next pointer.
load_append_line:
    lda basic_program_end
    sta basic_record
    lda basic_program_end+1
    sta basic_record+1
    lda load_byte_end
    sta basic_program_end
    sta (basic_record)
    lda load_byte_end+1
    sta basic_program_end+1
    ldy #1
    sta (basic_record),y
    iny
    lda load_line_no
    sta (basic_record),y
    iny
    lda load_line_no+1
    sta (basic_record),y
    jsr file_call_basic_record_body
    ldy #0
@body:
    lda load_raw_body,y
    sta (basic_pointer),y
    beq @sentinel
    iny
    bra @body
@sentinel:
    ldx basic_program_end
    stx basic_pointer
    ldx basic_program_end+1
    stx basic_pointer+1
    sta (basic_pointer)
    ldy #1
    sta (basic_pointer),y
    rts

load_read_byte:
    lda load_streaming
    bne @disk
    lda save_out+1
    cmp load_cache_end+1
    bne @bounds
    lda save_out
    cmp load_cache_end
@bounds:
    bcs @done
    jsr basload_cache_get
    bra @advance
@disk:
    jsr file_call_directory_chrin
    bcs @done
    pha
    jsr file_call_directory_readst
    and #$bf
    bne @disk_error
    pla
    ; Preserve the serialized header and short stub until the file type is known.
    phy
    ldy save_out+1
    cpy #$a0
    bne @restore_y
    ldy save_out
    cpy #hybrid_prefix_max
    bcs @restore_y
    sta hybrid_prefix,y
@restore_y:
    ply
@advance:
    clc
    inc save_out
    bne @done
    inc save_out+1
@done:
    rts
@disk_error:
    pla
    sec
    rts

rom_gate load_read_address, load_read_address_rom, 11
rom_gate load_absolute_gate, load_absolute_rom, 11

.segment "LIST_UI"
rom_gate load_absolute_setlfs, kernal_setlfs, 0
rom_gate load_absolute_transfer, binary_transfer, 12
rom_gate load_wire_byte, load_read_byte, 2
rom_gate load_absolute_error, line_input_error, 2
rom_gate load_absolute_clear, basic_clr_state, 0

load_read_address_rom:
    lda load_header_mode
    cmp #2
    bne @header
    ; Keep the virtual wire offsets used to validate links and SYS stubs.
    lda #2
    sta save_out
    clc
    rts
@header:
    jsr load_wire_byte
    bcs @done
    ldx load_header_mode
    beq @discard
    cmp #<basic_program_start
    bne @bad
    jsr load_wire_byte
    bcs @done
    cmp #>basic_program_start
    bne @bad
    clc
@done:
    rts
@discard:
    jmp load_wire_byte
@bad:
    sec
    rts

load_absolute_rom:
    lda #load_channel
    jsr directory_close_rom
    lda basic_ram_bank
    sta disk_transfer_bank
    lda #1
    ldx #8
    ldy #1
    jsr load_absolute_setlfs
    lda #0
    ldx #<basic_program_start
    ldy #>basic_program_start
    jsr load_absolute_transfer
    bcs @failed
    stx sys_x
    sty sys_y
    ; Stock R49 clears variables on a native header load before restart.
    jmp load_absolute_clear
@failed:
    cmp #4
    bne @bounds
    lda #5
    sta save_error_code
    sec
    rts
@bounds:
    lda #error_illegal_quantity
    jmp load_absolute_error

.segment "DOS_TAIL"
; Capture original wire bytes while validating the decoded form.
load_body_byte:
    jsr load_read_byte
    bcs @done
    phy
    ldy load_raw_length
    sta load_raw_body,y
    cmp #0
    beq @stored
    cpy #255
    bcs @full
    inc load_raw_length
@stored:
    clc
    ply
@done:
    rts
@full:
    ply
    sec
    rts

.segment "DOS_CORE"
load_decode_line:
    stz load_raw_length
    stz save_line_length
    stz save_state
@byte:
    jsr load_body_byte
    jcs load_invalid
    cmp #0
    beq @end
    ldy save_state
    cpy #4
    beq @literal
    cpy #2
    bcc @quotes
    cmp #':'
    bne @quote_data
    cpy #2
    bne @literal
    stz save_state
    bra @literal
@quote_data:
    cmp #34
    bne @literal
    bra @toggle
@quotes:
    cmp #34
    bne @word
@toggle:
    pha
    tya
    eor #1
    sta save_state
    pla
    bra @literal
@word:
    cpy #0
    bne @literal
    cmp #$80
    bcc @literal
    cmp #$ff
    beq @literal             ; PETSCII pi token.
    jsr load_decode_word
    bcs @done
    bra @byte
@literal:
    jsr load_emit_char
    bcs @done
    bra @byte
@end:
    ldy save_line_length
    sta save_line_buffer,y
    clc
@done:
    rts

load_emit_char:
    ldy save_line_length
    cpy #255
    jcs load_limit
    sta save_line_buffer,y
    inc save_line_length
    clc
    rts

load_decode_word:
    sta load_prefix
    stz load_second_token
    cmp #$ce
    beq @extended
    cmp #$fe
    bne @search
@extended:
    jsr load_body_byte
    jcs load_invalid
    cmp #0
    jeq load_invalid
    ldy load_prefix
    cpy #$ce
    bne @save_second
    ; Early Flint builds emitted the provisional function IDs C1..CE.
    ; The R49 function IDs D0..DD occupy a disjoint range.
    cmp #$c1
    bcc @save_second
    cmp #$cf
    bcs @save_second
    clc
    adc #$0f
@save_second:
    sta load_second_token
@search:
    jmp load_lookup_token

rom_gate load_lookup_token, load_lookup_token_rom, 2

.segment "DOS_CORE"
load_lookup_token_rom:
    lda load_prefix
    cmp #$ce
    bne @standard
    lda load_second_token
    reject_foreign_keyword @standard
    ldy basic_hook_list+1
    beq @standard
    jsr keyword_list
    bcc @standard
    sta save_src
    sty save_src+1
    ldy #0
@extension:
    lda (save_src),y
    beq @success
    phy
    jsr load_emit_char
    ply
    bcs @done
    iny
    bne @extension
    jmp load_invalid
@standard:
    jsr keyword_find
    jcs load_invalid
    bra @text
@text:
    lda (save_src),y
    phy
    jsr load_emit_char
    ply
    bcs @done
    iny
    dec save_token_len
    bne @text
    lda load_prefix
    cmp #$8f
    bne @data
    lda #4
    sta save_state
    bra @success
@data:
    cmp #$83
    bne @success
    lda #2
    sta save_state
@success:
    clc
@done:
    rts
keyword_find:
    lda #<save_tokens
    sta save_src
    lda #>save_tokens
    sta save_src+1
@row:
    lda (save_src)
    beq @missing
    sta save_token_len
    ldy #1
    lda (save_src),y
    cmp load_prefix
    bne @next
    iny
    lda (save_src),y
    cmp load_second_token
    bne @next
    iny
    clc
    rts
@missing:
    sec
    rts
@next:
    lda save_token_len
    clc
    adc #3
    adc save_src
    sta save_src
    bcc @row
    inc save_src+1
    bra @row


.segment "DOS_TAIL"
rom_gate load_check_sys, load_parse_sys, 8
.segment "DOS_CORE"

; The cursor is immediately after the zero link. Keep a native tail
; only if the SYS entry is actually inside the file's appended LoRAM
; image. Restore the raw prefix, then put editable BASIC after the code.
load_hybrid:
    lda save_out
    dec a
    sta hybrid_destination
    lda #8
    sta hybrid_destination+1
    lda basic_number+1
    cmp #>disk_ram_limit
    jcs load_basic_tail_ignored
    cmp hybrid_destination+1
    jcc load_basic_tail_ignored
    bne @size
    lda basic_number
    cmp hybrid_destination
    jcc load_basic_tail_ignored
@size:
    lda stream_length+2
    ora stream_length+3
    jne load_limit
    clc
    lda hybrid_destination
    adc stream_length
    sta basic_record
    lda hybrid_destination+1
    adc stream_length+1
    jcs load_limit
    sta basic_record+1
    cmp basic_number+1
    jcc load_basic_tail_ignored
    bne @room
    lda basic_record
    cmp basic_number
    jcc load_basic_tail_ignored
    jeq load_basic_tail_ignored
@room:
    clc
    lda basic_record
    adc #5
    bcc :+
    inc basic_record+1
:
    clc
    adc load_raw_length
    sta load_byte_end
    lda basic_record+1
    adc #0
    sta load_byte_end+1
    cmp basic_end_cap+1
    bcc @restore_stub
    jne load_limit
    lda load_byte_end
    cmp basic_end_cap
    jcs load_limit
@restore_stub:
    ldx #2
@prefix:
    lda hybrid_prefix,x
    sta $07ff,x
    inx
    cpx save_out
    bcc @prefix
@payload:
    jsr load_read_byte
    bcs @damaged
    jsr load_hybrid_store
    lda dir_status
    and #$40
    beq @payload
    lda hybrid_destination
    sta basic_program_origin
    sta basic_program_end
    lda hybrid_destination+1
    sta basic_program_origin+1
    sta basic_program_end+1
    jsr load_append_line
    clc
    rts
@damaged:
    jsr file_call_basic_clear_program
    jmp load_invalid

load_basic_tail_ignored:
    clc
    rts

load_hybrid_store:
    pha
    lda hybrid_destination
    sta basic_pointer
    lda hybrid_destination+1
    sta basic_pointer+1
    pla
    sta (basic_pointer)
    inc hybrid_destination
    bne :+
    inc hybrid_destination+1
:
    rts

.segment "DOS_FILES"
load_parse_sys:
    ldx #0
@spaces:
    lda save_line_buffer,x
    cmp #' '
    bne @sys
    inx
    bra @spaces
@sys:
    cmp #'S'
    jne @invalid
    lda save_line_buffer+1,x
    cmp #'Y'
    jne @invalid
    lda save_line_buffer+2,x
    cmp #'S'
    jne @invalid
    inx
    inx
    inx
@argument:
    lda save_line_buffer,x
    cmp #' '
    bne @first_digit
    inx
    bra @argument
@first_digit:
    stz basic_number
    stz basic_number+1
    bra @decode
@next_digit:
    inx
    lda save_line_buffer,x
@decode:
    sec
    sbc #'0'
    cmp #10
    bcs @end_digits
    jsr load_parse_sys_decimal_digit
    jcs @invalid
    bra @next_digit
@end_digits:
    lda save_line_buffer,x
    beq @valid
    cmp #':'
    beq @remark
    cmp #' '
    jne @invalid
    inx
    bra @end_digits
@remark:
    inx
    lda save_line_buffer,x
    cmp #' '
    beq @remark
    cmp #'R'
    jne @invalid
    lda save_line_buffer+1,x
    cmp #'E'
    jne @invalid
    lda save_line_buffer+2,x
    cmp #'M'
    jne @invalid
    ; REM consumes the rest of the BASIC line. Keep its text for LIST.
@valid:
    clc
    rts
@invalid:
    sec
    rts

rom_gate load_parse_sys_decimal_digit, sanctum_decimal_digit, 0

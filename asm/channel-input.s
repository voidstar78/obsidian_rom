; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; BASIC channel input. A record is local to one INPUT# statement.
; The upper part of the existing 256-byte field buffer is idle here.
ch_mode = input_field_buffer+240
ch_target = ch_mode+1
ch_end = ch_mode+2
ch_more = ch_mode+3
ch_stop = ch_mode+4
ch_string = ch_mode+5
ch_int = ch_mode+6
ch_addr = ch_mode+7
ch_bad_direct = 19
ch_bad_data = 20
ch_too_long = 21

.segment "DOS_CORE"
rom_gate ch_field, channel_field, 8
rom_gate ch_decimal, mb_val, 4
rom_gate ch_pack, mb_write_slot, 4
rom_gate ch_fixed, mb_to_legacy, 4

seq_input:
    lda basic_running
    bne @command
    lda #ch_bad_direct
    bra @error
@command:
    lda file_operation
    cmp #18
    beq @get
    stz ch_mode
    ldy #0
@keyword:
    lda basic_line,x
    cmp file_basic_input_word,y
    jne seq_bad
    inx
    iny
    cpy #6
    bne @keyword
    bra @channel
@get:
    sta ch_mode
    txa
    clc
    adc #4
    tax
@channel:
    jsr file_call_basic_file_byte
    jcs seq_bad
    sta basic_file_lfn
    jsr file_call_basic_file_comma
    jcs seq_bad
    stx input_source_index
    jsr channel_select
    bcc @start
    lda #error_unopened
@error:
    sta num_error
    sec
    rts
@start:
    stz basic_io_status
    stz ch_more
    stz ch_stop
@target:
    ldx input_source_index
    jsr file_call_basic_spaces
    stz num_depth
    stz ch_string
    jsr file_call_string_check
    bcs @number
    jsr file_call_string_reference
    bcs @bad
    sty ch_target
    inc ch_string
    bra @read
@number:
    jsr file_call_var_reference
    bcs @bad
    lda var_pointer
    sta ch_addr
    lda var_pointer+1
    sta ch_addr+1
    lda var_integer
    sta ch_int
@read:
    stx input_source_index
    jsr ch_field
    bcs @bad
    lda ch_string
    beq @store_num
    ldy ch_target
    jsr file_call_input_store_string
    bra @next
@store_num:
    jsr channel_number
@next:
    bcs @bad
    ldx input_source_index
    jsr file_call_basic_spaces
    cmp #0
    beq @done
    cmp #','
    bne @bad
    inx
    stx input_source_index
    jmp @target
@done:
    jsr channel_clear
    clc
    rts
@bad:
    jsr channel_clear
    sec
    rts
channel_select:
    ldx basic_file_lfn
    ; BASIC statements select and clear on every call. Keep the command
    ; cursor across those selections until a new command or complete reply.
    cpx fat_cmd_lfn
    bne @regular
    lda command_length
    bne @regular
    lda basload_status_cursor
    pha
    jsr file_call_directory_chkin
    pla
    sta basload_status_cursor
    rts
@regular:
    jmp file_call_directory_chkin

channel_clear:
    lda basic_file_lfn
    cmp fat_cmd_lfn
    bne @clear
    lda basic_io_status
    and #$40
    beq @clear
    stz basload_status_cursor
    stz command_reply
    stz position_reply
@clear:
    jmp file_call_directory_clrchn

; Parse a bounded decimal literal, never execute file text as BASIC.
channel_number:
    lda input_field_length
    ldx input_field_start
    ldy #>input_field_buffer
    jsr ch_decimal
    lda md_cursor
    cmp input_field_length
    bne channel_invalid_number
channel_store_number:
    lda ch_addr
    sta var_pointer
    lda ch_addr+1
    sta var_pointer+1
    bit ch_int
    jpl ch_pack
    jsr ch_fixed
    bcs @range
    ; Require sign extension from the 16-bit integer destination.
    lda num_value+1
    asl
    lda #0
    bcc :+
    lda #$ff
:
    cmp num_wide
    bne @range
    lda ch_addr
    sta var_pointer
    lda ch_addr+1
    sta var_pointer+1
    lda ch_int
    sta var_integer
    jmp file_call_var_write
@range:
    lda #error_illegal_quantity
    bra channel_number_error
channel_invalid_number:
    lda ch_mode
    bne channel_syntax
    lda #ch_bad_data
channel_number_error:
    sta num_error
channel_syntax:
    sec
    rts

.segment "DOS_FILES"
; BSAVE shares VERIFY's expression grammar, but requires a nonempty name.
; A lone ,A is a type field. Only ,type,A requests an append.
binary_output_name:
    jsr disk_filename
    bcs @bad
    ldy bsave_length
    beq @bad
    cpy #3
    bcc @done
    lda bsave_name-1,y
    and #$df
    cmp #'A'
    bne @done
    lda bsave_name-2,y
    cmp #','
    bne @done
    dey
    dey
    phy
@scan:
    dey
    lda bsave_name,y
    cmp #','
    beq @typed
    cpy #0
    bne @scan
    ply
    sty bsave_length
@done:
    clc
    rts
@typed:
    ply
    clc
    rts
@bad:
    sec
    rts

channel_field:
    stz input_field_start
    stz input_field_length
    lda ch_mode
    jeq ch_input
    lda ch_stop
    bne @empty
    lda basic_io_status
    bne @ended
    jsr verify_read
    bcs ch_io_error
    ldx dir_status
    stx basic_io_status
    cpx #$42
    beq @empty
    cmp #0
    beq @empty
    ldx ch_string
    bne @save
    cmp #','
    beq @stop
    cmp #':'
    beq @stop
@save:
    sta input_field_buffer
    inc input_field_length
@empty:
    clc
    rts
@stop:
    inc ch_stop
    bra @empty
@ended:
    lda #13
    bra @save
ch_io_error:
    lda #ch_bad_data
    sta num_error
    sec
    rts

ch_input:
    lda ch_stop
    jne ch_parse_empty
    lda ch_more
    jne ch_parse
    lda basic_io_status
    jne ch_parse_empty
    ; Collect a whole CR record, discarding unrequested fields at exit.
    stz ch_end
    stz input_field_offset
@byte:
    jsr verify_read
    bcs ch_io_error
    ldx dir_status
    stx basic_io_status
    cpx #$42
    beq @line
    cmp #13
    beq @line
    ldy ch_end
    cpy #80
    bcs @too_long
    sta input_field_buffer,y
    inc ch_end
    cpx #0
    beq @byte
@line:
    ldy ch_end
    bne ch_parse
    lda basic_io_status
    beq @byte
    bra ch_parse_empty
@too_long:
    lda #ch_too_long
    sta num_error
    sec
    rts
ch_parse_empty:
    clc
    rts
ch_parse:
    stz ch_more
    ldy input_field_offset
@leading:
    cpy ch_end
    bcs @empty
    lda input_field_buffer,y
    cmp #' '
    bne @begin
    iny
    bra @leading
@begin:
    cmp #34
    bne @bare
    lda ch_string
    jeq ch_io_error
    iny
    sty input_field_start
@quoted:
    cpy ch_end
    bcs @length
    lda input_field_buffer,y
    cmp #34
    beq @close
    iny
    bra @quoted
@close:
    jsr ch_count
    iny
@tail:
    cpy ch_end
    bcs @empty
    lda input_field_buffer,y
    cmp #' '
    bne @separator
    iny
    bra @tail
@bare:
    sty input_field_start
@scan:
    cpy ch_end
    bcs @length
    lda input_field_buffer,y
    cmp #','
    beq @cut
    cmp #':'
    beq @cut
    iny
    bra @scan
@length:
    jsr ch_count
@empty:
    clc
    rts
@cut:
    jsr ch_count
    lda input_field_buffer,y
@separator:
    cmp #':'
    beq @stop
    cmp #','
    jne ch_io_error
    iny
    sty input_field_offset
    inc ch_more
    clc
    rts
@stop:
    inc ch_stop
    clc
    rts
ch_count:
    tya
    sec
    sbc input_field_start
    sta input_field_length
    rts

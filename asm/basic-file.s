; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

basic_file_lfn = basic_low_workspace+5
basic_file_device = basic_low_workspace+6
basic_file_sa = basic_low_workspace+7
basic_file_start = basic_low_workspace+8
basic_io_status = basic_low_workspace+9

; The file-number, device and secondary fields are byte-valued expressions.
basic_file_byte:
    stz num_depth
    jsr num_expression
    bcs basic_file_bad
    lda num_value+1
    bne basic_file_bad
    lda num_value
    clc
    rts
basic_file_bad:
    sec
    rts

basic_file_comma:
    jsr basic_spaces
    cmp #','
    bne basic_file_bad
    inx
    clc
    rts

basic_open:
    ldy #0
@keyword:
    lda basic_line,x
    cmp basic_open_word,y
    bne basic_file_bad
    inx
    iny
    cpy #4
    bne @keyword
    jsr basic_file_byte
    bcs basic_file_bad
    sta basic_file_lfn
    jsr basic_file_comma
    bcs basic_file_bad
    jsr basic_file_byte
    bcs basic_file_bad
    sta basic_file_device
    jsr basic_file_comma
    bcs basic_file_bad
    jsr basic_file_byte
    bcs basic_file_bad
    sta basic_file_sa
    jsr basic_spaces
    cmp #0
    beq @setname
    cmp #','
    bne basic_file_bad
    inx
    jsr basic_open_filename
    bcs basic_file_bad
@setname:
    stz basic_io_status
    jsr kernal_setnam
    lda basic_file_lfn
    ldx basic_file_device
    ldy basic_file_sa
    jsr kernal_setlfs
    lda load_secondary
    cmp #1
    beq @writer
    cmp #15
    beq @reader
    ldy load_name_length
    cpy #3
    bcc @reader
    dey
    lda (load_name_pointer),y
    and #$df
    cmp #'A'
    beq :+
    cmp #'W'
    bne @reader
:
    dey
    lda (load_name_pointer),y
    cmp #','
    beq @writer
@reader:
    jmp basic_open_reader
@writer:
    lda #12
    jmp file_overlay

basic_close:
    ldy #0
@keyword:
    lda basic_line,x
    cmp basic_close_word,y
    jne basic_file_bad
    inx
    iny
    cpy #5
    bne @keyword
    jsr basic_file_byte
    jcs basic_file_bad
    pha
    jsr basic_spaces
    tay
    pla
    cpy #0
    jne basic_file_bad
    cmp seq_lfn
    bne @reader
    lda #13
    jmp file_overlay
@reader:
    jmp directory_close

basic_get:
    lda basic_line+1,x
    cmp #'E'
    jne basic_file_bad
    lda basic_line+2,x
    cmp #'T'
    jne basic_file_bad
    lda basic_line+3,x
    cmp #'#'
    jne basic_get_keyboard
    lda #18
    jmp file_overlay

basic_open_word: .byte "OPEN"
basic_close_word: .byte "CLOSE"

basic_input:
    lda basic_line+5,x
    cmp #'#'
    jne basic_input_console
    lda #15
    jmp file_overlay

basic_input_flags = basic_low_workspace+10


.segment "BASIC_CORE"
basic_open_filename_rom:
    stz num_depth
    jsr string_save_operand
    bcs @bad
    jsr extension_call_string_concat
    bcs @bad
    jsr bank4_basic_spaces
    cmp #0
    bne @bad
    lda $00
    pha
    ldx string_source_bank
    ldy #0
@copy:
    cpy string_first_length
    beq @ready
    stx $00
    lda (string_source),y
    stz $00
    sta val_buffer,y
    iny
    bra @copy
@ready:
    pla
    sta $00
    lda string_first_length
    ldx #<val_buffer
    ldy #>val_buffer
    clc
    rts
@bad:
    sec
    rts

.segment "BANNEX"
basic_open_reader_rom:
    jsr console_disk_open
    bcc @done
    cmp #4
    bne @failed
    lda command_reply
    cmp #3
    bne @failed
    jmp stream_open_empty_rom
@done:
    rts
@failed:
    sec
    rts

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; BSAVE streams an exclusive RAM range through the existing close/commit path.
bsave_start = $ac90
bsave_end = $ac92
bsave_bank = $ac94
bsave_length = $ac95
bsave_name = $aca0
bsave_source = $af

.segment "BSAVE_JUMP"
    jmp kernal_bsave

.segment "CODE"
basic_bsave:
    lda #16
    jmp file_overlay


.segment "DOS_CORE"
rom_gate seq_name_byte, load_name_byte_rom, 12
rom_gate bsave_filename, bsave_filename_rom, 4
rom_gate bsave_address, video_expression, 0
rom_gate bsave_put, seq_emit_body, 8

rom_gate bsave_disk_name, binary_output_name, 8
basic_bsave_rom:
    jsr bsave_disk_name
    jcs bsave_invalid
    jsr file_call_basic_file_comma
    jcs bsave_invalid
    jsr file_call_basic_file_byte
    jcs bsave_invalid
    cmp #8
    jne bsave_invalid
    jsr file_call_basic_file_comma
    jcs bsave_invalid
    jsr file_call_basic_file_byte
    jcs bsave_invalid
    sta bsave_bank
    jsr bsave_parse_address
    jcs bsave_invalid
    lda num_value
    sta bsave_start
    lda num_value+1
    sta bsave_start+1
    jsr bsave_parse_address
    jcs bsave_invalid
    lda num_value
    sta bsave_end
    lda num_value+1
    sta bsave_end+1
    jsr file_call_video_end
    jcs bsave_invalid
    lda bsave_length
    ldx #<bsave_name
    ldy #>bsave_name
    jsr file_call_kernal_setnam
    lda #1
    ldx #8
    ldy #1
    jsr file_call_kernal_setlfs
    stz basload_status_cursor
    stz command_reply
    stz position_reply
    stz save_error_code
    jsr bsave_stream
    bcc @done
    ; An append to an absent file leaves DOS 62 for the status channel.
    lda command_reply
    cmp #3
    beq @reported
    ldx save_error_code
    cpx #2                   ; SAVE's duplicate-destination result.
    bne @failed
    stz position_reply
    lda #command_file_exists_reply
    sta command_reply
@reported:
    clc
    rts
@failed:
    sec
@done:
    rts

bsave_parse_address:
    jsr file_call_basic_file_comma
    bcs @done
    jsr bsave_address
    bcs @done
    lda num_wide
    ora num_fraction
    ora num_fraction+1
    beq @done
    sec
@done:
    rts

; SAVE prefixes a load address. BSAVE uses the identical exclusive
; range but emits no header. Keep the BASLOAD capture path separate.
bsave_header = bsave_length
kernal_save_rom:
    stx bsave_end
    sty bsave_end+1
    ldx #1
    stx bsave_header
    bra bsave_pointer
kernal_bsave_rom:
    stz bsave_header
    stx bsave_end
    sty bsave_end+1
bsave_pointer:
    tax
    lda $00,x
    sta bsave_start
    inx
    lda $00,x
    sta bsave_start+1
    lda disk_transfer_bank
    sta bsave_bank
    bra bsave_range
bsave_stream:
    stz bsave_header
bsave_range:
    lda stream_lfn
    jne bsave_invalid
    lda bsave_start+1
    cmp bsave_end+1
    bcc @upper
    jne bsave_invalid
    lda bsave_start
    cmp bsave_end
    jcs bsave_invalid
@upper:
    lda bsave_end+1
    cmp #$c0
    bcc @open
    jne bsave_invalid
    lda bsave_end
    jne bsave_invalid
@open:
    lda load_logical_file
    pha
    lda #1
    sta load_logical_file
    jsr seq_open
    bcs :+
    lda seq_replace
    cmp #4
    bne :+
    stz seq_lfn
    stz seq_open_flag
    sec
:
    pla
    sta load_logical_file
    jcs bsave_invalid
    lda bsave_header
    beq @next
    lda bsave_start
    jsr bsave_put
    lda bsave_start+1
    jsr bsave_put
@next:
    lda bsave_start
    sta bsave_source
    lda bsave_start+1
    sta bsave_source+1
    cmp #$a0
    bcc @plain
    lda bsave_bank
    sta $00
@plain:
    lda (bsave_source)
    stz $00
    jsr bsave_put
    lda seq_error
    bne @finish
    inc bsave_start
    bne :+
    inc bsave_start+1
:
    lda bsave_start
    cmp bsave_end
    bne @next
    lda bsave_start+1
    cmp bsave_end+1
    bne @next
@finish:
    jsr seq_close
    jcs bsave_invalid
    lda #0
    rts
bsave_invalid:
    lda #4
    sec
    rts

.segment "BASIC_CORE"
bsave_filename_rom:
    jsr string_operand_ext_rom
    bcs @fail
    cmp #1
    bcc @fail
    cmp #64
    bcs @fail
    sta bsave_length
    phx
    ldx string_payload_bank
    ldy #0
@copy:
    stx $00
    lda (string_pointer),y
    stz $00
    sta bsave_name,y
    iny
    cpy bsave_length
    bne @copy
    plx
    clc
@fail:
    rts

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; BASIC VERIFY. No load is performed. The reader owns a temporary file
; channel and borrows the SAVE workspace only for the life of this call.
.segment "DOS_FILES"
verify_failed = save_scratch+8
verify_sa = save_scratch+9
verify_bank = save_scratch+10
verify_addr = save_scratch+11
verify_lfn = save_scratch+13
verify_device = save_scratch+14
verify_skip = save_scratch+15
verify_ptr = bsave_source
rom_gate verify_spaces, basic_spaces, 0
rom_gate verify_operand, string_operand_ext_rom, 4
rom_gate verify_num, video_expression, 0
rom_gate verify_setnam, kernal_setnam, 0
rom_gate verify_setlfs, kernal_setlfs, 0
rom_gate verify_open, directory_open, 0
rom_gate verify_select, directory_chkin, 0
rom_gate verify_close, directory_close, 0
rom_gate verify_read, directory_chrin, 0
rom_gate verify_emit, console_putc, 0
rom_gate verify_body, save_body, 2

; Same transient workspace as VERIFY, mutually exclusive with FAT writes.
verify_binary = save_scratch+17
verify_binary_statement:
    lda #1
    bra verify_common
verify_statement:
    lda #0
verify_common:
    sta verify_binary
    ; Expressions and SAVE's record iterator both use the program cursor.
    ; Keep the current line, its colon offset and the control stacks live.
    .repeat 2,i
        lda basic_candidate+i
        pha
        lda basic_number+i
        pha
        lda basic_record+i
        pha
        lda basic_pointer+i
        pha
    .endrepeat
    lda basic_record_index
    pha
    lda file_operation
    pha
    jsr verify_args
    bcs @restore
    lda #17
    sta file_operation
    jsr verify_file
    bcs @restore
    ; Direct mode restores BANK. A successful running BVERIFY publishes
    ; the bank of the next byte, including an exact end at $BFFF.
    lda verify_binary
    beq @restore
    lda basic_running
    beq @restore
    lda verify_bank
    sta basic_ram_bank
    sta basic_bank_register
@restore:
    ; PLA and STA preserve the result carry.
    pla
    sta file_operation
    pla
    sta basic_record_index
    .repeat 2,i
        pla
        sta basic_pointer+1-i
        pla
        sta basic_record+1-i
        pla
        sta basic_number+1-i
        pla
        sta basic_candidate+1-i
    .endrepeat
    rts

verify_args:
    jsr disk_filename
    bcs @bad
    jmp verify_fields
@bad:
    rts
disk_filename:
    stz bsave_length
    jsr verify_spaces
    cmp #0
    beq @name
    cmp #','
    jeq @invalid
@part:
    jsr verify_operand
    jcs @invalid
    clc
    adc bsave_length
    jcs @quantity
    cmp #64
    jcs @quantity
    phx
    ldx bsave_length
    sta bsave_length
    ldy #0
@append:
    cpx bsave_length
    beq @end
    lda string_payload_bank
    sta $00
    lda (string_pointer),y
    stz $00
    sta bsave_name,x
    inx
    iny
    bra @append
@end:
    plx
    jsr verify_spaces
    cmp #'+'
    bne @name
    inx
    bra @part
@name:
    clc
    rts
@quantity:
    lda #error_illegal_quantity
    sta num_error
@invalid:
    sec
    rts
verify_fields:
    lda bsave_length
    bne @fields
    lda #'*'
    sta bsave_name
    inc bsave_length
@fields:
    lda default_disk_device
    sta verify_device
    stz verify_sa
    lda basic_ram_bank
    sta verify_bank
    lda #<basic_program_start
    sta verify_addr
    lda #>basic_program_start
    sta verify_addr+1
    jsr verify_spaces
    cmp #0
    beq @ready
    jsr verify_byte_arg
    bcs @invalid
    sta verify_device
    jsr verify_spaces
    cmp #0
    beq @ready
    jsr verify_byte_arg
    bcs @invalid
    sta verify_sa
    jsr verify_spaces
    cmp #0
    beq @ready
    ; A fourth field turns the third into a bank number. Skip the
    ; two PRG header bytes for VERIFY only. Compare at the caller's address.
    jsr verify_field
    bcs @invalid
    lda num_wide
    ora num_fraction
    ora num_fraction+1
    bne @quantity
    lda num_value
    sta verify_addr
    lda num_value+1
    sta verify_addr+1
    lda verify_sa
    sta verify_bank
    lda verify_binary
    beq :+
    lda #2                   ; BVERIFY consumes no PRG header.
:
    sta verify_sa
    jsr verify_spaces
    cmp #0
    bne @invalid
    bra @device
@ready:
    lda verify_binary
    bne @invalid             ; binary forms require all four fields
@device:
    lda verify_device
    cmp #8
    beq @ok
    lda #14
    bra verify_error
@ok:
    clc
    rts
@quantity:
    lda #error_illegal_quantity
    bra verify_error
@invalid:
    sec
    rts
verify_byte_arg:
    jsr verify_field
    bcs @end
    lda num_wide
    ora num_value+1
    ora num_fraction
    ora num_fraction+1
    bne @range
    lda num_value
    clc
@end:
    rts
@range:
    lda #error_illegal_quantity
    bra verify_error
verify_field:
    cmp #','
    bne @invalid
    inx
    jsr verify_spaces
    cmp #0
    beq @invalid
    cmp #','
    beq @invalid
    jmp verify_num
@invalid:
    sec
    rts
verify_error:
    sta num_error
    sec
    rts

verify_file:
    ; Use the existing two-reader switch and never claim an active LFN.
    ldx #load_channel
@slot:
    cpx stream_lfn
    beq @next
    cpx fat_cmd_lfn
    bne @found
@next:
    dex
    bra @slot
@found:
    stx verify_lfn
    lda bsave_length
    ldx #<bsave_name
    ldy #>bsave_name
    jsr verify_setnam
    lda verify_lfn
    ldx #8
    ldy #0
    jsr verify_setlfs
    jsr verify_open
    bcs @missing
    ldx verify_lfn
    jsr verify_select
    bcs @close
    jsr verify_payload
@close:
    php
    lda verify_lfn
    jsr verify_close
    plp
    bcs @different
    lda #'O'
    jsr verify_emit
    lda #'K'
    jsr verify_emit
    lda #13
    jsr verify_emit
    clc
    rts
@missing:
    lda #15
    bra verify_error
@different:
    lda #16
    bra verify_error

verify_payload:
    lda verify_sa
    cmp #2
    bcs @target
    ; Relocated and absolute forms consume the little-endian PRG header.
    ldx #0
@header:
    phx
    jsr verify_read
    plx
    bcs @bad
    ldy dir_status
    bne @short
    ldy verify_sa
    beq :+
    sta verify_addr,x
:
    inx
    cpx #2
    bne @header
@target:
    ; Native stubs retain their byte image. Other addresses inside the
    ; editor's records refer to offsets in the tokenized representation.
    lda basic_program_origin
    cmp #<basic_program_start
    jne verify_memory
    lda basic_program_origin+1
    cmp #>basic_program_start
    jne verify_memory
    sec
    lda verify_addr
    sbc #<basic_program_start
    sta verify_skip
    lda verify_addr+1
    sbc #>basic_program_start
    sta verify_skip+1
    jcc verify_memory
    sec
    lda verify_addr
    sbc basic_program_end
    tay
    lda verify_addr+1
    sbc basic_program_end+1
    bcc @inside
    bne verify_memory
    cpy #2
    bcs verify_memory
@inside:
    ; Source records expand tokens. Feed their linked SAVE byte stream to
    ; the comparator, counting the virtual header for link calculations.
    lda #2
    sta seq_length
    stz seq_length+1
    lda #1
    sta verify_failed
    jsr verify_body
    lda verify_failed
    lsr
    rts
@short:
    ; No partial header may select an arbitrary comparison address.
    cpy #$40
    bne @bad
    cpx #1
    bne @bad
    lda verify_sa
    bne @bad
    clc
    rts
@bad:
    sec
    rts

verify_memory:
    lda verify_addr
    sta verify_ptr
    lda verify_addr+1
    sta verify_ptr+1
@byte:
    lda verify_ptr+1
    cmp #$9f
    beq @bad                ; Never read side-effecting I/O.
    cmp #$c0
    bcs @bad
    jsr verify_read
    bcs @bad
    ldx dir_status
    beq @read
    cpx #$40
    bne @bad
@read:
    ldy verify_ptr+1
    cpy #$a0
    bcc @compare
    ldy verify_bank
    sty $00
@compare:
    cmp (verify_ptr)
    stz $00
    bne @bad
    inc verify_ptr
    bne @next
    inc verify_ptr+1
    lda verify_ptr+1
    cmp #$c0
    bne @next
    lda #$a0
    sta verify_ptr+1
    inc verify_bank
@next:
    cpx #$40
    bne @byte
    clc
    rts
@bad:
    sec
    rts

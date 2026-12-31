; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
rom_gate native_open_channel, native_open_channel_rom, 12
.segment "BANNEX"
rom_gate native_seq_open, seq_open, 2
.segment "CODE"
; edit_close_gate executes in bank zero.
rom_gate native_seq_close, seq_close, 2
.segment "BANNEX"

; Drive 8 can open a sequential output using secondary 1, or ,S,W
; ,SEQ,W or ,P,W on an ordinary data channel. The writer validates the type,
; filename, destination and overwrite request before accepting any bytes.
native_open_channel_rom:
    lda load_device
    cmp #8
    bne @ordinary
    lda load_secondary
    cmp #1
    beq @write
    cmp #15
    bcs @ordinary
    ldy load_name_length
    cpy #3
    bcc @ordinary
    dey
    jsr load_name_byte_rom
    and #$df
    cmp #'A'
    beq :+
    cmp #'W'
    bne @ordinary
:
    dey
    jsr load_name_byte_rom
    cmp #','
    bne @ordinary
@write:
    lda load_logical_file
    jsr console_channel_find
    bcc @duplicate
    lda load_logical_file
    cmp fat_cmd_lfn
    beq @duplicate
    cmp dir_open_file
    beq @duplicate
    cmp parked_lfn
    beq @duplicate
    cmp browse_lfn
    beq @duplicate
    cmp seq_lfn
    beq @duplicate
    jsr native_seq_open
    bcc @done
    lda #4
    sec
    rts
@ordinary:
    jmp console_open_rom
@duplicate:
    lda #2
    sec
@done:
    rts

.segment "CODE"


; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"
.segment "CODE"
edit_chkout_gate:
    bit edit_charset
    jvs edit_write_select
    phx
    jsr command_finish
    plx
    stz seq_selected
    cpx #0
    beq @ordinary
    cpx fat_cmd_lfn
    beq @command
    cpx seq_lfn
    bne @ordinary
    stx seq_selected
    stz dir_status
    clc
    rts
@command:
    stx command_output
    stz dir_status
    clc
    rts
@ordinary:
    jmp console_chkout_gate


.segment "CODE"
; Public CHROUT preserves A/X/Y and returns carry as channel status.
kernal_chrout:
edit_output_gate:
    pha
    phx
    phy
    bit edit_write_selected
    bvs @edit
    ldx command_output
    bne @command
    ldx seq_selected
    bne @seq
    jsr native_console_character
    clc
    bra @restore
@command:
    jsr command_write
    bra @restore
@seq:
    jsr seq_emit_byte
    lda seq_error
    beq @seq_ok
    lda #$42
    sta dir_status
    sec
    bra @restore
@seq_ok:
    clc
    bra @restore
@edit:
    jsr edit_write_byte
    bra @restore
@restore:
    ply
    plx
    pla
    rts

.segment "BANNEX"
edit_write_lfn = native_workspace+$dc
edit_write_selected = native_workspace+$15
edit_write_length = native_workspace+$dd
edit_write_error = native_workspace+$df
edit_write_name = val_buffer
edit_write_open_rom:
    lda edit_write_lfn
    bne @busy
    lda load_logical_file
    beq @busy
    lda load_device
    cmp #8
    jne edit_bank_device_error
    lda fat_enabled
    jeq directory_device_error
    jsr edit_bank_load_short_name
    bcs @done
    lda $00
    pha
    stz $00
    ldx #10
@name:
    lda load_name,x
    sta edit_write_name,x
    dex
    bpl @name
    pla
    sta $00
    lda load_logical_file
    sta edit_write_lfn
    stz edit_write_length
    stz edit_write_length+1
    stz edit_write_error
    stz dir_status
    clc
@done:
    rts
@busy:
    lda #1
    sec
    rts

edit_write_select_rom:
    cpx #0
    jeq edit_bank_channel_error
    cpx edit_write_lfn
    jne edit_bank_channel_error
    lda #$40
    sta edit_write_selected
    stz edit_cached_status
    clc
    rts

.segment "BANNEX"
edit_write_byte_rom:
    phy
    tay
    lda save_out
    pha
    lda save_out+1
    pha
    lda load_cache_page
    pha
    tya
    pha
    lda edit_write_length+1
    cmp #$0f
    bcs @full
    clc
    adc #$a0
    sta save_out+1
    lda edit_write_length
    sta save_out
    lda $00
    tay
    pla
    jsr edit_bank_load_cache_put
    sty $00
    pla
    sta load_cache_page
    pla
    sta save_out+1
    pla
    sta save_out
    ply
    inc edit_write_length
    bne @done
    inc edit_write_length+1
@done:
    clc
    rts
@full:
    pla
    pla
    pla
    pla
    ply
    lda #$42
    sta edit_cached_status
    sta edit_write_error
    sec
    rts

.segment "BANNEX"
edit_write_close_rom:
    stz edit_write_selected
    stz edit_write_lfn
    lda edit_write_error
    bne @failed
    lda edit_write_length
    ora edit_write_length+1
    beq @failed
    lda #10
    jsr edit_bank_file_overlay
    bcc @done
@failed:
    lda #$42
    sta dir_status
    sec
@done:
    jmp edit_bank_disk_return

.segment "CODE"

.segment "FAT_CORE"
; Keep the editor's replace intent beside its saved 8.3 name in bank 0.
edit_replace = edit_write_name+11
edit_output_name:
    stz position_reply
    lda #7                  ; Fail closed until the directory commit succeeds.
    sta command_reply
    stz edit_replace
    lda load_name_length
    cmp #3
    bcc @plain
    ldy #0
    jsr fat_lfn_read_name
    cmp #'@'
    bne @plain
    iny
    jsr fat_lfn_read_name
    cmp #':'
    bne @plain
    inc edit_replace
    lda load_name_pointer+1
    pha
    lda load_name_pointer
    pha
    clc
    adc #2
    sta load_name_pointer
    bcc :+
    inc load_name_pointer+1
:
    dec load_name_length
    dec load_name_length
    jsr short_name_rom
    tax
    pla
    sta load_name_pointer
    pla
    sta load_name_pointer+1
    inc load_name_length
    inc load_name_length
    txa
    rts
@plain:
    jmp short_name_rom
.segment "CODE"

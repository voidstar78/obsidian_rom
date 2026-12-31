; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; BASLOAD can keep source files open while reading nested #INCLUDEs.
; Reuse obsolete BASIC scalar metadata after the utility owns the arena.
; The normal DOS path still uses a single sector cache and logical stream.
.segment "BANNEX"
bas_files = scalar_low
bas_file_lfn = bas_files
bas_file_length = bas_files+1
bas_file_pointer = bas_files+5
bas_file_cluster = bas_files+7
bas_file_sector = bas_files+11
bas_file_offset = bas_files+15
bas_saved_slot = bas_files+$fa
bas_pending_slot = bas_files+$fb
bas_slot_size = 32

rom_gate bas_disk_close, edit_close_gate, 0
rom_gate bas_disk_chkin, edit_chkin_gate, 0
rom_gate bas_disk_stream_open, stream_open, 0
rom_gate bas_disk_reload, fat_read_sector, 3

.segment "DOS_CORE"
rom_gate bas_disk_open, edit_open_gate, 0
rom_gate bas_stream_open, basload_open_stream, 12

basload_open_dispatch_rom:
    lda load_device
    cmp #8
    bne @normal
    lda basload_active
    bne @session
    ; EDIT uses file 1. Its BASLOAD command opens the main source as
    ; logical file 2, secondary 2, for each pass, then includes as 3+.
    bit edit_charset
    bvc @normal
    lda load_logical_file
    cmp #2
    bne @normal
    cmp load_secondary
    bne @normal
    lda dir_open_file
    bne @normal
    jsr basload_streams_reset
    jsr bas_stream_open
    bcs @done
    inc basload_active
@done:
    rts
@session:
    lda load_secondary
    cmp #15
    beq @normal
    lda load_name_length
    cmp #1
    beq @normal
    jmp bas_stream_open
@normal:
    jmp bas_disk_open

.segment "BANNEX"
basload_close_dispatch_rom:
    pha
    lda basload_active
    beq @inactive
    pla
    cmp fat_cmd_lfn
    beq @normal
    cmp #0
    beq @normal
    jsr bas_find_slot
    bcs @normal
    stz bas_file_lfn,x
    ; The editor owns the disk again once the outer source closes.
    ; Direct BASLOAD keeps its session across both passes.
    bit edit_charset
    bvc :+
    cmp #2
    bne :+
    stz basload_active
    stz edit_cached_status
:
    cmp stream_lfn
    bne @done
    stz stream_lfn
    stz dir_open_file
@done:
    stz dir_selected
    stz dir_status
    clc
    rts
@inactive:
    pla
@normal:
    jmp bas_disk_close

basload_chkin_dispatch_rom:
    pha
    lda basload_active
    beq @inactive
    pla
    txa
    beq @normal
    cmp fat_cmd_lfn
    beq @normal
    cmp stream_lfn
    beq @normal
    phx
    phy
    jsr bas_find_slot
    bcs @failed
    stx bas_pending_slot
    jsr bas_save_cursor
    ldx bas_pending_slot
    jsr bas_restore_cursor
    bcs @failed
    ply
    plx
    stx dir_selected
    clc
    rts
@failed:
    ply
    plx
    lda #3
    sec
    rts
@inactive:
    pla
@normal:
    jmp bas_disk_chkin

basload_open_stream:
    lda load_logical_file
    beq @bad_file
    cmp fat_cmd_lfn
    beq @busy
    jsr bas_find_slot
    bcc @busy
    lda #0
    jsr bas_find_slot
    bcs @busy
    stx bas_pending_slot
    jsr bas_save_cursor
    jsr bas_disk_stream_open
    bcs @restore
    ldx bas_pending_slot
    lda stream_lfn
    sta bas_file_lfn,x
    stz dir_selected
    clc
    rts
@restore:
    pha
    ldx bas_saved_slot
    cpx #$ff
    beq @error
    jsr bas_restore_cursor
@error:
    pla
    sec
    rts
@busy:
    lda #2
    sec
    rts
@bad_file:
    lda #4
    sec
    rts

bas_find_slot:
    ldx #0
@slot:
    cmp bas_file_lfn,x
    beq @found
    pha
    txa
    clc
    adc #bas_slot_size
    tax
    pla
    cpx #0
    bne @slot
    sec
    rts
@found:
    clc
    rts

bas_save_cursor:
    lda #$ff
    sta bas_saved_slot
    lda stream_lfn
    beq @done
    jsr bas_find_slot
    bcs @done
    stx bas_saved_slot
    ldy #0
@save:
    lda stream_length,y
    sta bas_file_length,x
    lda fat_cluster,y
    sta bas_file_cluster,x
    lda fat_sector,y
    sta bas_file_sector,x
    inx
    iny
    cpy #4
    bne @save
    ldx bas_saved_slot
    lda stream_pointer
    sta bas_file_pointer,x
    lda stream_pointer+1
    sta bas_file_pointer+1,x
    lda fat_offset
    sta bas_file_offset,x
@done:
    rts

bas_restore_cursor:
    lda bas_file_lfn,x
    sta stream_lfn
    sta dir_open_file
    lda bas_file_pointer,x
    sta stream_pointer
    lda bas_file_pointer+1,x
    sta stream_pointer+1
    lda bas_file_offset,x
    sta fat_offset
    stz fat_eoc
    ldy #0
@restore:
    lda bas_file_length,x
    sta stream_length,y
    lda bas_file_cluster,x
    sta fat_cluster,y
    lda bas_file_sector,x
    sta fat_sector,y
    inx
    iny
    cpy #4
    bne @restore
    stz dir_status
    lda stream_length
    ora stream_length+1
    ora stream_length+2
    ora stream_length+3
    bne @reload
    lda #$40
    sta dir_status
    clc
    rts
@reload:
    jmp bas_disk_reload

basload_streams_reset_rom:
    ldx #0
@clear:
    stz bas_file_lfn,x
    txa
    clc
    adc #bas_slot_size
    tax
    bne @clear
    stz stream_lfn
    stz dir_open_file
    stz dir_selected
    stz dir_status
    stz fat_cmd_lfn
    rts

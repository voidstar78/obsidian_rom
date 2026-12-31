; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; A generated directory can coexist with the current and parked file readers.
; The cursor is bank-0 state. SAVE scratch holds the live sector only during
; a foreground directory call. No extra system RAM bank is reserved.
browse_lfn = dos_workspace+$10
browse_secondary = browse_lfn+1
browse_cursor = browse_lfn+2
.assert browse_cursor+13 <= entropy_seed, error, "Browse cursor overlaps entropy seed"
.assert entropy_seed < dir_lfn_name, error, "Browse cursor overlaps long names"

.segment "CODE"
rom_gate browse_open_gate, browse_open, 11
rom_gate browse_refill_gate, browse_refill, 11

.segment "LIST_UI"
rom_gate browse_name_byte, load_name_byte_rom, 12
rom_gate browse_raw_command, fat_cd_command_rom, 3
rom_gate browse_build, directory_build_selected, 0
rom_gate browse_next, directory_refill, 0
rom_gate browse_sector, fat_read_sector, 3

browse_command:
    lda seq_lfn
    ora browse_lfn
    bne browse_busy
    lda stream_lfn
    bne @reader
    lda dir_open_file
    bne browse_busy
    jmp browse_raw_command
@reader:
    ; With a reader open, only CD is admitted here. Other commands use
    ; the existing writer and open-channel restrictions.
    ldy #0
    jsr browse_name_byte
    and #$5f
    cmp #'C'
    bne browse_busy
    iny
    cpy load_name_length
    bcs browse_busy
    jsr browse_name_byte
    and #$5f
    cmp #'D'
    bne browse_busy
    ldx #0
    bra browse_with_reader
browse_busy:
    lda #3
    sec
    rts

browse_open:
    ldx #2
    jsr browse_with_reader
    bcs @done
    lda load_logical_file
    sta browse_lfn
    lda load_secondary
    sta browse_secondary
    clc
@done:
    rts

browse_refill:
    ldx #4
    lda stream_lfn
    beq browse_dispatch
browse_with_reader:
    ; Preserve the current file's sector and position across resolve,
    ; build and refill. A parked file's saved cursor is independent.
    .repeat 4, i
        lda fat_cluster+i
        pha
        lda fat_sector+i
        pha
    .endrepeat
    lda fat_offset
    pha
    lda fat_eoc
    pha
    ldy #0
@save:
    lda SD_BUFFER,y
    sta save_buffer,y
    lda SD_BUFFER+$100,y
    sta save_buffer+$100,y
    iny
    bne @save
    jsr browse_dispatch
    tax
    php
    ply
    pla
    sta fat_eoc
    pla
    sta fat_offset
    .repeat 4, i
        pla
        sta fat_sector+3-i
        pla
        sta fat_cluster+3-i
    .endrepeat
    phy
    ldy #0
@restore:
    lda save_buffer,y
    sta SD_BUFFER,y
    lda save_buffer+$100,y
    sta SD_BUFFER+$100,y
    iny
    bne @restore
    txa
    plp
    rts

browse_dispatch:
    jmp (browse_ops,x)
browse_ops:
    .addr browse_raw_command, browse_build_cursor, browse_next_cursor

browse_build_cursor:
    lda dir_selected
    pha
    jsr browse_build
    pla
    sta dir_selected
    bra browse_save_cursor
browse_next_cursor:
    ldx #10
@cursor:
    lda browse_cursor,x
    sta fat_cluster,x
    dex
    bpl @cursor
    lda browse_cursor+11
    sta fat_eoc
    lda browse_cursor+12
    sta dir_entry
    ; The pointer's high byte is one of the two SD sector pages.
    lda browse_page
    sta dir_entry+1
    jsr browse_sector
    bcs browse_cursor_done
    jsr browse_next
browse_save_cursor:
    php
    ldx #10
@cursor:
    lda fat_cluster,x
    sta browse_cursor,x
    dex
    bpl @cursor
    lda fat_eoc
    sta browse_cursor+11
    lda dir_entry
    sta browse_cursor+12
    lda dir_entry+1
    sta browse_page
    plp
browse_cursor_done:
    rts

browse_page = dos_workspace+$0f
.assert browse_page < browse_lfn, error, "Browse page overlaps channel"

rom_gate browse_close_stream, stream_close_shared_rom, 12
rom_gate browse_finish, command_finish_session_rom, 12
rom_gate browse_clear, directory_clrchn, 0
directory_close_rom:
    cmp #0
    jeq browse_busy
    cmp fat_cmd_lfn
    beq @command
    cmp browse_lfn
    beq @browse
    cmp parked_lfn
    jeq browse_close_stream
    cmp dir_open_file
    jne browse_busy
    ldx stream_lfn
    bne @stream
    stz dir_open_file
    jmp browse_clear
@stream:
    jsr browse_close_stream
    bcs @result
    jmp browse_clear
@result:
    rts
@command:
    jsr browse_finish
    stz fat_cmd_lfn
    jmp browse_clear
@browse:
    stz browse_lfn
    jmp browse_clear

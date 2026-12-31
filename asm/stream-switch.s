; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Two ordinary DOS read channels share the live FAT cursor and sector cache.
; The parked record lives in bank 0, in SAVE staging (SAVE excludes readers).
parked_cursor = $af00
parked_lfn = parked_cursor
parked_secondary = parked_cursor+1

.segment "CODE"
rom_gate stream_open_shared, stream_open_shared_rom, 12
rom_gate stream_close_shared, stream_close_shared_rom, 12

.segment "BANNEX"
rom_gate stream_open_live, stream_open, 0
rom_gate stream_reload_sector, fat_read_sector, 3

.macro swap_stream_byte live, saved
    lda saved
    ldx live
    sta live
    stx saved
.endmacro

stream_swap_rom:
    swap_stream_byte stream_lfn, parked_lfn
    swap_stream_byte position_secondary, parked_secondary
    swap_stream_byte stream_pointer, parked_cursor+2
    swap_stream_byte stream_pointer+1, parked_cursor+3
    .repeat 4, i
        swap_stream_byte stream_length+i, parked_cursor+4+i
        swap_stream_byte position_size+i, parked_cursor+8+i
        swap_stream_byte position_first+i, parked_cursor+12+i
        swap_stream_byte fat_cluster+i, parked_cursor+16+i
        swap_stream_byte fat_sector+i, parked_cursor+20+i
    .endrepeat
    swap_stream_byte fat_offset, parked_cursor+24
    swap_stream_byte fat_eoc, parked_cursor+25
    swap_stream_byte position_eof, parked_cursor+26
    lda stream_lfn
    sta dir_open_file
    rts

stream_open_shared_rom:
    lda stream_lfn
    beq @first
    cmp load_logical_file
    beq @busy
    lda parked_lfn
    bne @busy
    jsr stream_swap_rom
    jsr stream_open_live
    bcc @opened
    pha
    jsr stream_swap_rom
    jsr stream_reload_rom
    pla
    sec
    rts
@opened:
    jsr stream_restore_selection_rom
    clc
    rts
@first:
    jmp stream_open_live
@busy:
    lda #2
    sec
    rts

; Disk status 62 can still establish an empty BASIC input channel.
stream_open_empty_rom:
    lda stream_lfn
    beq @new
    lda parked_lfn
    bne @busy
    jsr stream_swap_rom
@new:
    lda load_logical_file
    sta stream_lfn
    sta dir_open_file
    lda load_secondary
    sta position_secondary
    stz position_eof
    .repeat 4, i
        stz stream_length+i
        stz position_size+i
    .endrepeat
    jsr stream_restore_selection_rom
    clc
    rts
@busy:
    lda #2
    sec
    rts

stream_select_parked_rom:
    phx
    phy
    jsr stream_swap_rom
    jsr stream_reload_rom
    bcc @done
    ; The failed refill may have overwritten the shared cache.
    jsr stream_swap_rom
    jsr stream_reload_rom
    sec
@done:
    ply
    plx
    rts

stream_reload_rom:
    lda stream_length
    ora stream_length+1
    ora stream_length+2
    ora stream_length+3
    beq @done
    lda stream_pointer+1
    cmp #>SD_BUFFER_END
    beq @done
    jmp stream_reload_sector
@done:
    clc
    rts

stream_close_shared_rom:
    cmp parked_lfn
    bne @live
    stz parked_lfn
    clc
    rts
@live:
    stz stream_lfn
    jsr stream_swap_rom
    lda stream_lfn
    beq @empty
    jmp stream_reload_rom
@empty:
    clc
    rts

; A secondary address selects a stream for POSITION or TELL even before CHKIN.
stream_select_secondary_rom:
    ldx stream_lfn
    beq @absent
    cmp position_secondary
    beq @ready
    ldx parked_lfn
    beq @absent
    cmp parked_secondary
    bne @absent
    jsr stream_select_parked_rom
    bcs @absent
@ready:
    clc
    rts
@absent:
    sec
    rts

stream_restore_selection_rom:
    lda dir_selected
    beq @unchanged
    cmp parked_lfn
    bne @unchanged
    jsr stream_select_parked_rom
    bcc @unchanged
    stz dir_selected
@unchanged:
    rts

.segment "CODE"
rom_gate stream_select_secondary, stream_select_secondary_rom, 12
rom_gate stream_restore_selection, stream_restore_selection_rom, 12

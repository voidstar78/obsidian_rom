; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; POSITION uses the retained directory size and first cluster of the
; single ordinary input stream. BASLOAD's multiplexed streams are separate.
position_size = $ac70
position_first = $ac74
position_secondary = $ac78
position_request = $ac79
position_steps = $ac7d
position_sector_offset = $ac80
position_reply = $ac81
position_eof = $ac82
position_fat_cache = $ac83
position_cache_valid = $ac87
tell_result = $ac88 ; four-byte position followed by four-byte size

.segment "CODE"
rom_gate fl_command, fl_command_rom, 12
rom_gate position_seek, position_seek_rom, 3
rom_gate tell_command, tell_command_rom, 12
rom_gate tell_status_byte, tell_status_byte_rom, 12

position_command:
    lda load_name_length
    cmp #6
    bne @bad_syntax
    lda basload_active
    ora seq_lfn
    bne @no_channel
    lda stream_lfn
    beq @no_channel
    ldy #1
    jsr load_name_byte
    jsr stream_select_secondary
    bcs @no_channel
    ldy #2
@copy:
    jsr load_name_byte
    sta position_request-2,y
    iny
    cpy #6
    bne @copy
    jsr position_seek
    bcc @done
@no_channel:
    inc position_reply
@done:
    jsr stream_restore_selection
    clc
    rts
@bad_syntax:
    lda #4
    sec
    rts

.segment "FAT_CORE"
position_seek_rom:
    fat_compare position_request, position_size
    jeq position_set_eof
    jcs position_out_of_range
    stz position_eof
    stz position_cache_valid
    fat_copy position_first, fat_cluster

    ; The four-byte byte offset provides a 23-bit sector index.
    lda position_request+3
    lsr
    sta position_steps+2
    lda position_request+2
    ror
    sta position_steps+1
    lda position_request+1
    ror
    sta position_steps
    lda fat_spc
    dec
    and position_steps
    sta position_sector_offset
    lda fat_spc
position_cluster_shift:
    lsr
    beq position_walk
    lsr position_steps+2
    ror position_steps+1
    ror position_steps
    bra position_cluster_shift

position_walk:
    lda position_steps
    ora position_steps+1
    ora position_steps+2
    beq position_sector
    jsr fat_link_address_rom
    jcs position_media_error
    lda position_cache_valid
    beq position_read_fat
    fat_compare fat_work, position_fat_cache
    beq position_decode
position_read_fat:
    fat_copy fat_work, position_fat_cache
    jsr fat_read_lba_rom
    jcs position_media_error
    inc position_cache_valid
    bne position_decode
    inc position_cache_valid
position_decode:
    jsr fat_link_decode_rom
    jcs position_media_error
    lda position_steps
    bne :+
    lda position_steps+1
    bne position_middle
    dec position_steps+2
position_middle:
    dec position_steps+1
:
    dec position_steps
    bra position_walk

position_sector:
    jsr fat32_cluster_lba_rom
    jcs position_media_error
    ldx position_sector_offset
    stx fat_offset
    txa
    clc
    adc fat_work
    sta fat_work
    bcc :+
    inc fat_work+1
    bne :+
    inc fat_work+2
    bne :+
    inc fat_work+3
:
    fat_copy fat_work, fat_sector
    stz fat_eoc
    jsr fat_read_sector
    jcs position_media_error
    lda position_request
    sta stream_pointer
    lda position_request+1
    and #1
    clc
    adc #>SD_BUFFER
    sta stream_pointer+1
    sec
    .repeat 4, i
        lda position_size+i
        sbc position_request+i
        sta stream_length+i
    .endrepeat
    stz dir_status
    clc
    rts

position_set_eof:
    stz stream_length
    stz stream_length+1
    stz stream_length+2
    stz stream_length+3
    lda #1
    sta position_eof
    clc
    rts
position_media_error:
    ; The shared sector cache may already have been overwritten.
    stz stream_length
    stz stream_length+1
    stz stream_length+2
    stz stream_length+3
position_out_of_range:
    sec
    rts


.segment "BANNEX"
rom_gate tell_channel_byte, load_name_byte, 0

tell_command_rom:
    lda load_name_length
    cmp #2
    bne @syntax
    lda stream_lfn
    beq @no_channel
    ldy #1
    jsr tell_channel_byte
    jsr stream_select_secondary_rom
    bcs @no_channel
    php
    cld
    sec
    .repeat 4, i
        lda position_size+i
        sta tell_result+4+i
        sbc stream_length+i
        sta tell_result+i
    .endrepeat
    plp
    lda #2
    sta position_reply
    jsr stream_restore_selection_rom
    clc
    rts
@no_channel:
    inc position_reply
    clc
    rts
@syntax:
    lda #4
    sec
    rts

tell_status_byte_rom:
    cpx #3
    bcc @literal
    cpx #11
    bcc @position
    beq @literal
    cpx #20
    bcs @literal
    txa
    sec
    sbc #4
    bra @hex
@position:
    txa
    sec
    sbc #3
@hex:
    phy
    lsr
    php
    eor #3                 ; Convert each little-endian word to display order.
    tay
    lda tell_result,y
    plp
    bcs @low
    lsr
    lsr
    lsr
    lsr
@low:
    and #15
    tay
    lda tell_digits,y
    ply
    rts
@literal:
    lda tell_template,x
    rts

tell_digits: .byte "0123456789ABCDEF"
tell_template: .byte "07,00000000 00000000,00,00",13

.include "fatlba.s"

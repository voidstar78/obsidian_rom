; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Host integration. TELL and FATLBA share response state and snapshot space.
; Once the command is decoded, its CHROUT buffer can hold the status reply.
fl_reply = command_buffer
fl_data = tell_result
fl_sector = $ac2e
fl_shift = $ac2f
fl_last = fl_shift

; Integration aliases provided to the generated snapshot.
current_lba = fat_sector
current_cluster = fat_cluster
sector_index = fat_offset
sectors_per_cluster = fat_spc

.segment "BANNEX"
rom_gate fl_prepare, fl_prepare_rom, 3

fl_command_rom:
    lda load_name_length
    cmp #3
    bne @syntax
    ldy #1
    jsr load_name_byte_rom
    cmp #'L'
    bne @syntax
    lda stream_lfn
    beq @no_channel
    ldy #2
    jsr load_name_byte_rom
    jsr stream_select_secondary_rom
    bcs @no_channel
    php
    cld
    jsr fl_prepare
    bcs @prep_error
    jsr fl_format
    dex
    stx fl_last
    plp
    lda #3
    sta position_reply
    jsr stream_restore_selection_rom
    clc
    rts
@prep_error:
    plp
@no_channel:
    inc position_reply
    jsr stream_restore_selection_rom
    clc
    rts
@syntax:
    jmp fl_other_command
rom_gate fl_other_command, fat_cd_command, 0

.segment "FAT_CORE"
fl_prepare_rom:
    lda position_size
    ora position_size+1
    ora position_size+2
    ora position_size+3
    beq @error
    lda position_eof
    ; Stock reports the cached sector at a read boundary, until the
    ; next read advances the stream. A query never advances it.
    beq @snapshot
    ; A seek to exact EOF leaves the old data sector cached. Resolve the
    ; last real sector, then put the logical cursor back at EOF.
    sec
    .repeat 4, index
        lda position_size+index
        .if index = 0
            sbc #1
        .else
            sbc #0
        .endif
        sta position_request+index
    .endrepeat
    jsr position_seek_rom
    php
    jsr position_set_eof
    plp
    bcs @error
    bra @snapshot
@snapshot:
    jsr fl_snapshot
    clc
    rts
@error:
    sec
    rts

; Capture the FATLBA status fields before formatting the reply.
; fl_data holds the LBA and cluster. fl_shift is log2(sectors per cluster).
fl_snapshot:
    ldx #0
@loop:
    lda current_lba,x
    sta fl_data,x
    inx
    cpx #4
    bne @loop

    ldx #0
@loop2:
    lda current_cluster,x
    sta fl_data+4,x
    inx
    cpx #4
    bne @loop2

    ; Capture the sector index and compute the cluster shift.
    lda sector_index
    sta fl_sector
    lda sectors_per_cluster
    ldx #0
@shift:
    lsr
    beq @done
    inx
    bra @shift
@done:
    stx fl_shift
    rts

.segment "BANNEX"
; Format the status line from the captured FAT fields.
fl_format:
    lda #'0'
    sta fl_reply
    lda #'7'
    sta fl_reply+1
    lda #','
    sta fl_reply+2
    ldx #3
    ldy #3
    jsr fl_hex_word
    lda #' '
    sta fl_reply,x
    inx
    ldy #7
    jsr fl_hex_word
    lda #','
    sta fl_reply,x
    inx
    lda fl_sector
    jsr fl_decimal
    lda #','
    sta fl_reply,x
    inx
    lda fl_shift
    jsr fl_decimal
    lda #13
    sta fl_reply,x
    inx
    rts

fl_hex_word:
    lda #4
    sta fl_last
@byte:
    lda fl_data,y
    lsr
    lsr
    lsr
    lsr
    jsr fl_hex_digit
    lda fl_data,y
    and #15
    jsr fl_hex_digit
    dey
    dec fl_last
    bne @byte
    rts

fl_hex_digit:
    phx
    tax
    lda tell_digits,x
    plx
    sta fl_reply,x
    inx
    rts

fl_decimal:
    cmp #200
    bcc @one
    sbc #200
    ldy #'2'
    bra @hundreds
@one:
    cmp #100
    bcc @tens
    sbc #100
    ldy #'1'
@hundreds:
    pha
    tya
    sta fl_reply,x
    pla
    inx
@tens:
    ldy #'0'
@count:
    cmp #10
    bcc @digits
    sbc #10
    iny
    bra @count
@digits:
    pha
    tya
    sta fl_reply,x
    inx
    pla
    ora #'0'
    sta fl_reply,x
    inx
    rts

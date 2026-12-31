; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

stream_length = $b4a6
stream_lfn = $b4aa
stream_pointer = $a3

; The channel owns the SD sector buffer until CLOSE.
stream_open:
    stz command_reply
    stz position_reply
    lda fat_enabled
    jeq directory_device_error
    lda load_secondary
    cmp #1
    jeq stream_unsupported
    cmp #15
    jcs stream_unsupported
    ; Accept drive 0 and an optional file type with read access.
    lda load_name_length
    jeq stream_invalid
    lda load_name_pointer
    pha
    lda load_name_pointer+1
    pha
    lda load_name_length
    pha
    ldy #1
    cpy load_name_length
    bcs stream_scan_start
    jsr load_name_byte
    cmp #':'
    bne stream_scan_start
    ldy #0
    jsr load_name_byte
    cmp #'0'
    bne stream_bad_name
    clc
    lda load_name_pointer
    adc #2
    sta load_name_pointer
    bcc stream_drive
    inc load_name_pointer+1
stream_drive:
    dec load_name_length
    dec load_name_length
stream_scan_start:
    ldy #0
stream_name_scan:
    cpy load_name_length
    beq stream_convert
    jsr load_name_byte
    cmp #','
    beq stream_suffix
    iny
    bra stream_name_scan
stream_suffix:
    tya
    tax
    iny
    cpy load_name_length
    bcs stream_bad_name
    jsr load_name_byte
    cmp #'?'
    beq stream_modify_suffix
    and #$5f
    cmp #'R'
    beq stream_suffix_mode_end
    cmp #'S'
    beq stream_suffix_end
    cmp #'P'
    bne stream_bad_name
stream_suffix_end:
    iny
    cpy load_name_length
    beq stream_trim
    jsr load_name_byte
    cmp #','
    bne stream_bad_name
    iny
    cpy load_name_length
    bcs stream_bad_name
    jsr load_name_byte
    and #$5f
    cmp #'R'
    bne stream_bad_name
    bra stream_suffix_mode_end

; Accept the documented modify-mode spelling for a read/seek stream.
; This channel has no output handler, so CHKOUT still rejects writes.
stream_modify_suffix:
    iny
    cpy load_name_length
    bcs stream_bad_name
    jsr load_name_byte
    cmp #','
    bne stream_bad_name
    iny
    cpy load_name_length
    bcs stream_bad_name
    jsr load_name_byte
    and #$df
    cmp #'M'
    bne stream_bad_name
stream_suffix_mode_end:
    iny
    cpy load_name_length
    bne stream_bad_name
stream_trim:
    stx load_name_length
stream_convert:
    jsr disk_find_file
    bra stream_restore
stream_bad_name:
    sec
stream_restore:
    pla
    sta load_name_length
    pla
    sta load_name_pointer+1
    pla
    sta load_name_pointer
stream_match:
    bcs stream_missing
    ldy #28
    ldx #0
stream_size:
    lda (dir_entry),y
    sta stream_length,x
    inx
    iny
    cpx #4
    bne stream_size
    lda stream_length
    ora stream_length+1
    ora stream_length+2
    ora stream_length+3
    beq stream_attach
    jsr fat_start
    bcs stream_invalid
stream_attach:
    lda load_secondary
    sta position_secondary
    fat_copy fat_cluster, position_first
    fat_copy stream_length, position_size
    stz position_eof
    stz stream_pointer
    lda #>SD_BUFFER
    sta stream_pointer+1
    lda load_logical_file
    sta stream_lfn
    sta dir_open_file
    stz dir_status
    clc
    rts
stream_unsupported:
    jmp load_unsupported
stream_missing:
    lda #3
    sta command_reply
stream_invalid:
    jmp directory_file_error

.segment "FAT_CORE"
stream_read_rom:
    lda stream_length
    ora stream_length+1
    ora stream_length+2
    ora stream_length+3
    beq stream_eof
    lda stream_pointer+1
    cmp #>SD_BUFFER_END
    bne stream_byte
    phx
    phy
    jsr fat_advance_rom
    ply
    plx
    bcs stream_error
    stz stream_pointer
    lda #>SD_BUFFER
    sta stream_pointer+1
stream_byte:
    lda (stream_pointer)
    pha
    inc stream_pointer
    bne stream_decrement
    inc stream_pointer+1
stream_decrement:
    lda stream_length
    bne stream_low
    lda stream_length+1
    bne stream_second
    lda stream_length+2
    bne stream_third
    dec stream_length+3
stream_third:
    dec stream_length+2
stream_second:
    dec stream_length+1
stream_low:
    dec stream_length
    lda stream_length
    ora stream_length+1
    ora stream_length+2
    ora stream_length+3
    bne stream_return
    lda #$40
    sta dir_status
stream_return:
    pla
    clc
    rts
stream_eof:
    lda position_eof
    beq :+
    stz position_eof
    lda #$40
    bra @status
:
    lda #$42
@status:
    sta dir_status
    lda #0
    clc
    rts
stream_error:
    lda #$42
    sta dir_status
    lda #4
    sec
    rts

; Bulk read uses the same cursor and EOF state as CHRIN. Keep the SD
; buffer in bank 0 while only the destination store maps a user bank.
macptr_zero_page = $acec
macptr_low_offset = $aced
macptr_low_page = $acee
macptr_count_high = $acf0
macptr_sector_read = $acf1
macptr_chunk = $acf3

stream_macptr_rom:
    sta edit_limit
    lda #0
    rol
    sta edit_increment
    stz macptr_zero_page
    cpy #0
    bne @normal_pointer
    inc macptr_zero_page
    stx macptr_low_offset
    stz macptr_low_page
    bra @pointer_ready
@normal_pointer:
    stx a:edit_file_pointer
    sty a:edit_file_pointer+1
@pointer_ready:
    stz edit_count
    stz macptr_count_high
    stz macptr_sector_read
    lda dir_selected
    jeq @unsupported
    cmp fat_cmd_lfn
    jeq @unsupported
    cmp stream_lfn
    bne @other_channel
    lda edit_limit
    bne @explicit_count
    inc macptr_sector_read
    lda macptr_zero_page
    bne @read
    lda edit_increment
    beq @read
    bra @fixed_batch
@explicit_count:
    lda macptr_zero_page
    bne @read
    lda edit_increment
    beq @advance_batch
@fixed_batch:
    jsr macptr_fixed_batch
    jcc @done
    jne @stopped
    bra @read
@advance_batch:
    jsr macptr_banked_batch
    jcc @done
    jne @stopped
    bra @read
@other_channel:
    cmp macptr_dir_lfn
    beq @directory
    cmp browse_lfn
    beq @directory
    bit edit_charset
    bvc @unsupported
@read:
    lda dir_selected
    cmp browse_lfn
    beq @directory
    lda stream_lfn
    beq @directory
    jsr stream_read_rom
    bra @byte
@directory:
    jsr macptr_directory_read
@byte:
    bcs @stopped
    ldx dir_status
    cpx #$42
    beq @stopped
    jsr macptr_store
    inc edit_count
    bne :+
    inc macptr_count_high
:
    lda edit_increment
    bne @status
    lda macptr_zero_page
    bne @advance_low
    inc a:edit_file_pointer
    bne @status
    inc a:edit_file_pointer+1
    lda a:edit_file_pointer+1
    cmp #$c0
    bne @status
    lda #$a0
    sta a:edit_file_pointer+1
    inc disk_transfer_bank
    bra @status
@advance_low:
    inc macptr_low_offset
    bne @status
    inc macptr_low_page
@status:
    lda dir_status
    bne @done
    lda macptr_sector_read
    beq @limit
    lda stream_pointer+1
    cmp #>SD_BUFFER_END
    bne @read
    bra @done
@limit:
    lda edit_count
    cmp edit_limit
    bne @read
@done:
    ldx edit_count
    ldy macptr_count_high
    clc
    bra @return
@stopped:
    lda edit_count
    ora macptr_count_high
    bne @done
@unsupported:
    sec
@return:
    lda dir_status
    sta edit_cached_status
    rts

; VERA data ports remain fixed while the source advances. Copy contiguous
; page fragments and account for each fragment once, preserving the
; ordinary stream's request size, status, and cursor across sector reads.
; A zero-sized fragment represents a full 256-byte source page.
macptr_fixed_batch:
    lda dir_status
    jne macptr_batch_miss
    lda a:edit_file_pointer+1
    cmp #$9f
    jne macptr_batch_miss
    lda a:edit_file_pointer
    cmp #$23
    beq @remaining
    cmp #$24
    beq @remaining
    cmp #$3d
    jne macptr_batch_miss
@remaining:
    lda stream_length
    ora stream_length+1
    ora stream_length+2
    ora stream_length+3
    jeq macptr_batch_miss
@fragment:
    lda stream_pointer+1
    cmp #>SD_BUFFER_END
    bne @limit
    jsr fat_advance_rom
    jcs macptr_batch_error
    stz stream_pointer
    lda #>SD_BUFFER
    sta stream_pointer+1
@limit:
    lda edit_limit
    sec
    sbc edit_count
    sta macptr_chunk
    lda #0
    sec
    sbc stream_pointer
    beq @file_limit
    ldx macptr_chunk
    beq @clamp_source
    cmp macptr_chunk
    bcs @file_limit
@clamp_source:
    sta macptr_chunk
@file_limit:
    lda stream_length+1
    ora stream_length+2
    ora stream_length+3
    bne @copy
    lda stream_length
    ldx macptr_chunk
    beq @clamp_file
    cmp macptr_chunk
    bcs @copy
@clamp_file:
    sta macptr_chunk
@copy:
    ldy #0
    lda macptr_chunk
    beq @full_page
    and #7
    tax
    beq @groups
@tail:
    lda (stream_pointer),y
    sta (edit_file_pointer)
    iny
    dex
    bne @tail
@groups:
    lda macptr_chunk
    lsr
    lsr
    lsr
    tax
    beq @account
    bra @group
@full_page:
    ldx #32
@group:
    .repeat 8
        lda (stream_pointer),y
        sta (edit_file_pointer)
        iny
    .endrepeat
    dex
    bne @group
@account:
    lda macptr_chunk
    bne @partial_page
    inc stream_pointer+1
    inc macptr_count_high
    bra @subtract
@partial_page:
    tya
    clc
    adc stream_pointer
    sta stream_pointer
    bcc :+
    inc stream_pointer+1
:
    tya
    clc
    adc edit_count
    sta edit_count
    bcc @subtract
    inc macptr_count_high
@subtract:
    lda stream_length
    sec
    sbc macptr_chunk
    sta stream_length
    bcc @decrement_high
    lda macptr_chunk
    bne @check
@decrement_high:
    lda stream_length+1
    bne @borrow
    lda stream_length+2
    bne :+
    dec stream_length+3
:
    dec stream_length+2
@borrow:
    dec stream_length+1
@check:
    lda stream_length
    ora stream_length+1
    ora stream_length+2
    ora stream_length+3
    bne @request
    lda #$40
    sta dir_status
    bra @done
@request:
    lda macptr_sector_read
    beq @explicit
    lda stream_pointer+1
    cmp #>SD_BUFFER_END
    jne @fragment
    bra @done
@explicit:
    lda edit_count
    cmp edit_limit
    jne @fragment
@done:
    clc
    rts

; Fast path for a whole advancing batch inside the current source sector
; and destination RAM window. X is free to hold the destination bank.
; C clear: completed. C set, Z set: fall back. C set, Z clear: I/O error.
macptr_banked_batch:
    lda edit_increment
    jne macptr_batch_miss
    lda dir_status
    jne macptr_batch_miss
    lda a:edit_file_pointer+1
    cmp #$a0
    jcc macptr_batch_miss
    cmp #$c0
    jcs macptr_batch_miss
    cmp #$bf
    bne @amount
    lda a:edit_file_pointer
    jsr macptr_page_limit
    jcs macptr_batch_miss
@amount:
    lda stream_length+3
    ora stream_length+2
    ora stream_length+1
    bne @sector
    lda edit_limit
    jeq macptr_batch_miss
    lda stream_length
    cmp edit_limit
    jcc macptr_batch_miss
@sector:
    lda stream_pointer+1
    cmp #>SD_BUFFER_END
    bne @sector_limit
    jsr fat_advance_rom
    jcs macptr_batch_error
    stz stream_pointer
    lda #>SD_BUFFER
    sta stream_pointer+1
@sector_limit:
    cmp #>(SD_BUFFER_END-$100)
    bne @copy
    lda stream_pointer
    jsr macptr_page_limit
    jcs macptr_batch_miss
@copy:
    ldy #0
    ldx disk_transfer_bank
@byte:
    lda (stream_pointer),y
    stx $00
    sta (edit_file_pointer),y
    stz $00
    iny
    cpy edit_limit
    bne @byte
    sty edit_count

    tya
    clc
    adc stream_pointer
    sta stream_pointer
    lda stream_pointer+1
    adc #0
    sta stream_pointer+1
    lda stream_length
    sec
    sbc edit_count
    sta stream_length
    lda stream_length+1
    sbc #0
    sta stream_length+1
    lda stream_length+2
    sbc #0
    sta stream_length+2
    lda stream_length+3
    sbc #0
    sta stream_length+3
    ora stream_length+2
    ora stream_length+1
    ora stream_length
    bne @bank_end
    lda #$40
    sta dir_status
@bank_end:
    lda a:edit_file_pointer+1
    cmp #$bf
    bne @done
    lda a:edit_file_pointer
    clc
    adc edit_count
    bcc @done
    inc disk_transfer_bank
@done:
    clc
    rts

; A is the offset in the final page. Ending exactly on its boundary is OK.
macptr_page_limit:
    clc
    adc edit_limit
    bcc @within
    beq @ok
    rts
@within:
    ldx edit_limit
    bne @ok
    cmp #1
    rts
@ok:
    clc
    rts

macptr_batch_miss:
    lda #0
    sec
    rts

macptr_batch_error:
    jsr stream_error
    lda #1
    sec
    rts


macptr_store:
    ldx macptr_zero_page
    bne @low
    pha
    lda a:edit_file_pointer+1
    cmp #$a0
    bcc @fixed
    cmp #$c0
    bcs @fixed
    lda disk_transfer_bank
    sta $00
    pla
    sta (edit_file_pointer)
    stz $00
    rts
@fixed:
    pla
    sta (edit_file_pointer)
    rts
@low:
    ; A sector can reach page two from a destination in page zero.
    ; Do not borrow a zero-page pointer within the destination itself.
    ldy macptr_low_offset
    ldx macptr_low_page
    beq @page_zero
    dex
    beq @page_one
    sta $0200,y
    rts
@page_zero:
    sta $0000,y
    rts
@page_one:
    sta $0100,y
    rts

.segment "CODE"

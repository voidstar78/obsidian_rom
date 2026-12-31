; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; VFAT sequential output. Directory display and channel reads exclude
; sequential writers. Borrow their unused display storage, then 31 bytes
; of the mutually exclusive raw SAVE chain. No caller buffer is retained.
.segment "DOS_CORE"
rom_gate seq_long_open, sl_open, 3
rom_gate seq_long_close, sl_close, 3
.segment "FAT_CORE"
rom_gate sl_grow, directory_grow, 2
rom_gate sl_fill, save_fill_entry, 2

sl_tail = save_old_chain
sl_length = sl_tail+31
sl_base = dir_display
sl_cut = fn_nested_lines-sl_base
.assert sl_cut = 224, error, "Check long writer name split"
.assert sl_length < save_old_chain+4*save_old_max, error, "SAVE chain overflow"

; Only used before accepting data and again after the final sector flush.
sl_text = seq_buffer
sl_slots = seq_buffer+$100   ; 21 directory locations, six bytes each
sl_count = sl_slots+126
sl_need = sl_count+1
sl_end = sl_count+2
sl_serial = sl_count+3
sl_index = sl_count+4
sl_grows = sl_count+5
sl_suffix = sl_count+6
sl_commit = sl_count+7       ; 0 probe, 1 stream, 2 long rename, 3 short rename
sl_matched = sl_count+8
.assert sl_matched < seq_buffer+512, error, "Long output scratch overflow"

sl_open:
    stz sl_matched
    lda load_name_length
    jeq sl_bad
    sta sl_length
    ldy #0
@copy:
    jsr fat_lfn_read_name
    cmp #$c1
    bcc :+
    cmp #$db
    bcs :+
    and #$7f
:
    cmp #32
    jcc sl_bad
    cmp #127
    jcs sl_bad
    ldx #sl_forbidden_end-sl_forbidden-1
@check:
    cmp sl_forbidden,x
    jeq sl_bad
    dex
    bpl @check
    cpy #sl_cut
    bcs @tail
    sta sl_base,y
    bra @next
@tail:
    sta sl_tail-sl_cut,y
@next:
    iny
    cpy sl_length
    bne @copy
    cmp #'.'
    beq sl_bad
    cmp #' '
    beq sl_bad
    stz sl_commit
    bra sl_prepare
sl_forbidden:
    .byte 34,"*/:<>?",92,"|"
sl_forbidden_end:

sl_close:
    lda #1
    sta sl_commit
sl_prepare:
    ; Restore SETNAM state even on error. Recheck the directory at CLOSE.
    lda load_name_pointer
    pha
    lda load_name_pointer+1
    pha
    lda load_name_length
    pha
    lda load_name_bank
    pha
    ldy #0
@copy:
    cpy #sl_cut
    bcs @tail
    lda sl_base,y
    bra @put
@tail:
    lda sl_tail-sl_cut,y
@put:
    sta sl_text,y
    iny
    cpy sl_length
    bne @copy
    sty load_name_length
    stz load_name_bank
    lda #<sl_text
    sta load_name_pointer
    lda #>sl_text
    sta load_name_pointer+1
    jsr sl_find
    pla
    sta load_name_bank
    pla
    sta load_name_length
    pla
    sta load_name_pointer+1
    pla
    sta load_name_pointer
    rts
sl_bad:
    sec
    rts

; Search by the complete name including its alias checksum. Never substitute
; a similarly spelled short entry. A matching directory is also a conflict.
sl_find:
    stz sl_grows
    lda sl_length
    jsr fat_long_setup
    jsr fat_dir_first_rom
    bcs sl_bad
@entry:
    lda (dir_entry)
    jeq sl_create
    cmp #$e5
    beq @reset
    ldy #11
    lda (dir_entry),y
    cmp #$0f
    beq @slot
    jsr fat_lfn_complete
    beq @existing
@reset:
    stz lfn_active
    bra @next
@slot:
    jsr fat_match_lfn_slot
    bcs @reset
@next:
    jsr fat_dir_next_rom
    bcc @entry
    lda fat_eoc
    beq sl_bad
    bra sl_create
@existing:
    inc sl_matched
    lda seq_replace
    bne :+
    lda #2
    sta save_error_code
    jmp sl_bad
:
    ldy #11
    lda (dir_entry),y
    bit #1
    beq :+
    lda #11
    sta command_reply
    jmp sl_bad
:
    and #$18
    jne sl_bad
    lda sl_commit
    beq sl_ok
    ldy #10
@alias:
    lda (dir_entry),y
    sta load_name,y
    dey
    bpl @alias
    jsr fat_found_entry
    fat_copy fat_cluster, seq_old
    jsr sl_set_file
    jsr sl_fill
    fat_copy fat_sector, fat_work
    jsr fat_read_lba_address_rom
    bcs sl_error
    inc seq_publish_attempted
    jmp sd_write_wide_rom
sl_error:
    sec
    rts
sl_ok:
    clc
    rts

sl_set_file:
    fat_copy seq_first, save_cluster_first
    fat_copy seq_length, save_publish_size
    rts

sl_create:
    lda sl_commit
    beq sl_ok
    stz seq_old
    stz seq_old+1
    stz seq_old+2
    stz seq_old+3
    lda lfn_initial_order
    inc a
    sta sl_need
    ; A short rename destination must publish its exact alias.
    lda sl_commit
    cmp #3
    bne :+
    stz lfn_initial_order
    lda #1
    sta sl_need
    jmp sl_scan
:
    ; Build a deterministic alias, keeping the extension and avoiding
    ; all live short entries, including directory and volume names.
    ldx #10
    lda #' '
@pad:
    sta load_name,x
    dex
    bpl @pad
    ldy #0
    ldx #0
    stz sl_suffix
@stem:
    lda sl_text,y
    cmp #'.'
    bne @not_dot
    sty sl_suffix
    bra @advance
@not_dot:
    cpx #5
    bcs @advance
    jsr sl_clean
    sta load_name,x
    inx
@advance:
    iny
    cpy sl_length
    bne @stem
@fill:
    cpx #5
    bcs @extension
    lda #'_'
    sta load_name,x
    inx
    bra @fill
@extension:
    lda #'~'
    sta load_name+5
    ldy sl_suffix
    beq @start
    ldx #8
@ext:
    iny
    cpy sl_length
    beq @start
    lda sl_text,y
    jsr sl_clean
    sta load_name,x
    inx
    cpx #11
    bne @ext
@start:
    stz sl_serial
    bra sl_retry
sl_clean:
    jsr fat_lfn_fold
    cmp #'0'
    bcc @underscore
    cmp #':'
    bcc @out
    cmp #'A'
    bcc @underscore
    cmp #'Z'+1
    bcc @out
@underscore:
    lda #'_'
@out:
    rts
sl_hex: .byte "0123456789ABCDEF"

sl_retry:
    inc sl_serial
    jeq sl_error
    lda sl_serial
    and #15
    tax
    lda sl_hex,x
    sta load_name+7
    lda sl_serial
    lsr
    lsr
    lsr
    lsr
    tax
    lda sl_hex,x
    sta load_name+6
sl_scan:
    stz sl_count
    stz sl_end
    stz sl_index
    jsr fat_dir_first_rom
    jcs sl_error
sl_scan_entry:
    lda sl_end
    bne @available
    lda (dir_entry)
    beq @end
    cmp #$e5
    beq @available
    ldy #11
    lda (dir_entry),y
    cmp #$0f
    beq @busy
    ldy #10
@match:
    lda (dir_entry),y
    cmp load_name,y
    bne @busy
    dey
    bpl @match
    lda sl_commit
    cmp #3
    jeq dn_conflict
    jmp sl_retry
@busy:
    lda sl_count
    cmp sl_need
    jeq sl_scan_next
    stz sl_count
    stz sl_index
    jmp sl_scan_next
@end:
    lda sl_count
    cmp sl_need
    jeq sl_publish
    inc sl_end
@available:
    lda sl_count
    cmp sl_need
    jeq sl_scan_next
    ldx sl_index
    ldy #0
@loc:
    lda fat_sector,y
    sta sl_slots,x
    inx
    iny
    cpy #4
    bne @loc
    lda dir_entry
    sta sl_slots,x
    lda dir_entry+1
    sta sl_slots+1,x
    inx
    inx
    stx sl_index
    inc sl_count
    lda sl_count
    cmp sl_need
    bne sl_scan_next
    lda sl_end
    jeq sl_scan_next
    ; The new run consumes the end marker. Establish its successor first.
    jsr fat_dir_next_rom
    bcc @successor
    lda fat_eoc
    jeq sl_error
    bra sl_publish
@successor:
    lda (dir_entry)
    beq sl_publish
    lda #0
    sta (dir_entry)
    fat_copy fat_sector, fat_work
    jsr fat_read_lba_address_rom
    jcs sl_error
    jsr sd_write_wide_rom
    jcs sl_error
    bra sl_publish
sl_scan_next:
    fat_copy fat_cluster, directory_growth_tail
    jsr fat_dir_next_rom
    jcc sl_scan_entry
    lda fat_eoc
    jeq sl_error
    lda sl_count
    cmp sl_need
    beq sl_publish
    ; At most two new one-sector clusters are needed for 20 slots + SFN.
    inc sl_grows
    lda sl_grows
    cmp #3
    jcs sl_error
    jsr sl_grow
    jcs sl_error
    jmp sl_scan

; Write each sector once. The last sector is the only one that can
; publish the live short entry. Never free a possibly published chain.
sl_publish:
    jsr sl_set_file
    lda #0
    ldy #0
@sum:
    lsr
    bcc :+
    ora #$80
:
    clc
    adc load_name,y
    iny
    cpy #11
    bne @sum
    sta lfn_checksum
    lda lfn_initial_offset
    sta lfn_offset
    lda lfn_initial_order
    sta lfn_expected
    stz sl_index
@sector:
    ldx sl_index
    ldy #0
@lba:
    lda sl_slots,x
    sta fat_work,y
    inx
    iny
    cpy #4
    bne @lba
    jsr fat_read_lba_rom
    jcs sl_error
@record:
    ldx sl_index
    lda sl_slots+4,x
    sta dir_entry
    lda sl_slots+5,x
    sta dir_entry+1
    lda lfn_expected
    beq @short
    jsr sl_render
    clc
    lda sl_index
    adc #6
    sta sl_index
    tax
    lda sl_slots+4,x
    bne @record
    lda sl_slots+5,x
    cmp #>SD_BUFFER
    bne @record
    jsr sd_write_wide_rom
    jcs sl_error
    bra @sector
@short:
    jsr sl_fill
    lda sl_commit
    cmp #2
    bcc :+
    ; Rename retains allocation, size, timestamps and attributes.
    ldy #31
@metadata:
    lda dn_entry,y
    sta (dir_entry),y
    dey
    cpy #10
    bne @metadata
    ldy #12
    lda #0
    sta (dir_entry),y
:
    inc seq_publish_attempted
    jmp sd_write_wide_rom

sl_render:
    ldy #31
    lda #0
@clear:
    sta (dir_entry),y
    dey
    bpl @clear
    lda lfn_expected
    cmp lfn_initial_order
    bne :+
    ora #$40
:
    sta (dir_entry)
    ldy #11
    lda #$0f
    sta (dir_entry),y
    ldy #13
    lda lfn_checksum
    sta (dir_entry),y
    ldx #0
@unit:
    ldy fat_lfn_offsets,x
    txa
    clc
    adc lfn_offset
    bcs @pad
    cmp sl_length
    beq @next
    bcs @pad
    phx
    tax
    lda sl_text,x
    plx
    sta (dir_entry),y
    bra @next
@pad:
    lda #$ff
    sta (dir_entry),y
    iny
    sta (dir_entry),y
@next:
    inx
    cpx #13
    bcc @unit
    sec
    lda lfn_offset
    sbc #13
    sta lfn_offset
    dec lfn_expected
    rts

.segment "DOS_CORE"

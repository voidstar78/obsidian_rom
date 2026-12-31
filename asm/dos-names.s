; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Exact and patterned commands. No open stream owns these two buffers.
.segment "FAT_CORE"
rom_gate dn_files, df_main, 8
rom_gate dn_empty, df_empty, 8
rom_gate dn_release, seq_release_chain, 2
dn_records = save_buffer       ; 21 (sector, address) pairs
dn_entry = seq_buffer+420
dn_op = dn_entry+32
dn_split = dn_op+1
dn_index = dn_op+2
dn_short = dn_op+3
dn_order = dn_op+4
dn_sum = dn_op+5
dn_equal = dn_op+6
dn_cmd = save_buffer+256
.assert <dn_cmd = 0, error, "DOS command must be page aligned"
.assert dn_records+126 <= mon_pc, error, "DOS overlaps monitor"
.assert dn_equal < seq_buffer+512, error, "DOS scratch overrun"
.assert dn_entry > sl_matched, error, "DOS overlaps VFAT state"

dn_command:
    sta dn_op
    stz position_reply
    stz command_reply
    lda load_name_length
    cmp #3
    jcc dn_syntax
    pha
    lda load_name_pointer
    pha
    lda load_name_pointer+1
    pha
    lda load_name_bank
    pha
    ldy #0
@copy:
    jsr fat_lfn_read_name
    sta dn_cmd,y
    iny
    cpy load_name_length
    bne @copy
    stz load_name_bank
    lda #>dn_cmd
    sta load_name_pointer+1
    fat_copy fat_cwd, dm_origin
    jsr dn_execute
    fat_copy dm_origin, fat_cwd
    pla
    sta load_name_bank
    pla
    sta load_name_pointer+1
    pla
    sta load_name_pointer
    pla
    sta load_name_length
    clc
    rts

dn_syntax:
    lda #2
    bra dn_status
dn_conflict:
    lda #command_file_exists_reply
    bra dn_status
dn_failed:
    lda #7
    bra dn_status
dn_missing:
    lda dn_op
    cmp #'D'
    jeq dm_count
    cmp #'S'
    bne :+
    jmp dm_count
:
    lda #3
dn_status:
    sta command_reply
    sec
    rts

dn_execute:
    lda dn_op
    cmp #'S'
    beq @ordinary
    cmp #'R'
    bne @files
    lda dn_cmd+1
    and #$5f
    cmp #'D'
    beq @files
    cmp #'M'
    bne @ordinary
    lda #9
    jmp dn_status
@files:
    jmp dn_files
@ordinary:
    ldy #1
    lda dn_cmd,y
    cmp #'0'
    bne :+
    iny
    lda dn_cmd,y
:
    cmp #':'
    bne dn_syntax
    iny
    sty dn_split
    lda dn_op
    cmp #'S'
    jne @rename
    jmp dm_patterns
@rename:
@equal:
    cpy load_name_length
    bcs dn_syntax
    lda dn_cmd,y
    cmp #'='
    beq @rhs
    iny
    bra @equal
@rhs:
    cpy dn_split
    beq dn_syntax
    sty dn_equal
    iny
@source:
    cpy load_name_length
    jcs dn_syntax
    sty load_name_pointer
    sec
    lda load_name_length
    sbc load_name_pointer
    sta load_name_length
    stz dm_wild
    jsr dm_leaf
    jcs dn_missing
dn_lookup:
    jsr short_name_rom
    lda #0
    rol
    sta dn_short
    lda load_name_length
    jsr fat_long_setup
    jsr fat_dir_first_rom
    jcs dn_failed
dn_reset:
    stz dn_index
    stz lfn_active
    lda #$ff
    sta dn_order
dn_scan:
    lda (dir_entry)
    jeq dn_missing
    cmp #$e5
    jeq @skip
    ldy #11
    lda (dir_entry),y
    cmp #$0f
    jeq @slot
    bit #8
    bne @skip
    ldx dn_op
    cpx #'R'
    beq @read
    cpx #'L'
    beq @read
    cpx #'C'
    beq @read
    bit #1
    bne @skip
@read:
    bit #$10
    bne @directory
    cpx #'D'
    beq @skip
    bra @regular
@directory:
    cpx #'L'
    beq :+
    cpx #'D'
    beq :+
    cpx #'R'
    bne @skip
:
    lda (dir_entry)
    cmp #'.'
    beq @skip
@regular:
    lda dm_wild
    beq @exact
    jsr dm_match
    jcc dn_found
    bra @skip
@exact:
    jsr fat_lfn_complete
    jeq dn_found
    lda dn_short
    bne @skip
    ldy #10
@match:
    lda (dir_entry),y
    cmp load_name,y
    bne @skip
    dey
    bpl @match
    ; An alias may own a valid LFN even when its spelling differs.
    lda dn_index
    jeq dn_found
    lda dn_order
    jne dn_missing
    sta lfn_expected
    inc a
    sta lfn_active
    lda dn_sum
    sta lfn_checksum
    jsr fat_lfn_complete
    jeq dn_found
    jmp dn_missing
@skip:
    stz lfn_active
    stz dn_index
    lda #$ff
    sta dn_order
    bra @advance
@slot:
    lda (dir_entry)
    and #$40
    beq @continue
    stz dn_index
    lda (dir_entry)
    eor #$40
    sta dn_order
    ldy #13
    lda (dir_entry),y
    sta dn_sum
@continue:
    lda (dir_entry)
    and #$bf
    beq @invalid
    cmp dn_order
    bne @invalid
    ldy #13
    lda (dir_entry),y
    cmp dn_sum
    bne @invalid
    dey
    lda (dir_entry),y
    ldy #26
    ora (dir_entry),y
    iny
    ora (dir_entry),y
    bne @invalid
    dec dn_order
    bra @remember
@invalid:
    lda #$ff
    sta dn_order
@remember:
    ldx dn_index
    cpx #120
    bcs @invalid_chain
    jsr dn_record
    lda dm_wild
    beq :+
    jsr dm_slot
    bra @advance
:
    jsr fat_match_lfn_slot
    bcc @advance
    stz lfn_active
    bra @advance
@invalid_chain:
    stz lfn_active
    lda #$ff
    sta dn_order
@advance:
    jsr fat_dir_next_rom
    jcc dn_scan
    lda fat_eoc
    jne dn_missing
    jmp dn_failed

dn_record:
    ldx dn_index
    ldy #0
@copy:
    lda fat_sector,y
    sta dn_records,x
    inx
    iny
    cpy #4
    bne @copy
    lda dir_entry
    sta dn_records,x
    lda dir_entry+1
    sta dn_records+1,x
    inx
    inx
    stx dn_index
    rts

dn_found:
    lda dn_op
    cmp #'L'
    jeq lock_update
    cmp #'C'
    bne :+
    jmp fat_found_entry
:
    ; FAT operations reuse both the directory cursor and sector buffer.
    ldx #10
@cursor:
    lda fat_cluster,x
    sta dm_cursor,x
    dex
    bpl @cursor
    lda dir_entry
    sta dm_ptr
    lda dir_entry+1
    sta dm_ptr+1
    jsr dn_record
    ldy #31
@copy:
    lda (dir_entry),y
    sta dn_entry,y
    dey
    bpl @copy
    jsr fat_found_entry
    fat_copy fat_cluster, seq_entry_cluster
    lda dn_op
    cmp #'S'
    jeq dn_delete
    cmp #'D'
    bne @move
    jsr dn_empty
    jcs dm_next_skip
    jmp dn_delete
@move:
    fat_copy fat_cwd, dm_source
    fat_copy fat_cluster, dm_dir
    ; Probe the entire destination, including LFNs with 8.3 spellings.
    lda dn_split
    sta load_name_pointer
    sec
    lda dn_equal
    sbc dn_split
    sta load_name_length
    jsr dm_leaf
    jcs dn_missing
    jsr dm_check_move
    jcs dn_syntax
    stz seq_replace
    stz save_error_code
    jsr sl_open
    bcc @valid
    lda save_error_code
    jne dn_conflict
    jmp dn_syntax
@valid:
    jsr short_name_rom
    lda #2
    bcs :+
    inc a
:
    sta sl_commit
    stz sl_grows
    stz seq_publish_attempted
    jsr sl_create
    bcs @error
    jsr dm_reparent
    jcs dn_failed
    bra dn_delete
@error:
    lda command_reply
    bne @return
    jmp dn_failed
@return:
    rts

; Retire the source short entry first, then only the validated slots.
; Re-read after publishing as the destination may share this sector.
dn_delete:
    ldx dn_index
@sector:
    dex
    dex
    lda dn_records,x
    sta dir_entry
    lda dn_records+1,x
    sta dir_entry+1
    ldy #4
@lba:
    dex
    dey
    lda dn_records,x
    sta fat_work,y
    cpy #0
    bne @lba
    stx dn_index
    jsr fat_read_lba_rom
    jcs dn_failed
    ; Coalesce adjacent records within this sector. At its first
    ; slot use the previous recorded LBA, even across fragmented chains.
@mark:
    lda #$e5
    sta (dir_entry)
    lda dn_index
    beq @write
    lda dir_entry
    bne @previous
    lda dir_entry+1
    cmp #>SD_BUFFER
    beq @write
@previous:
    sec
    lda dn_index
    sbc #6
    sta dn_index
    tax
    lda dn_records+4,x
    sta dir_entry
    lda dn_records+5,x
    sta dir_entry+1
    bra @mark
@write:
    jsr sd_write_wide_rom
    jcs dn_failed
    ldx dn_index
    bne @sector
    lda dn_op
    cmp #'R'
    beq @done
    ; Empty files have no FAT allocation or FSInfo delta.
    lda seq_entry_cluster
    ora seq_entry_cluster+1
    ora seq_entry_cluster+2
    ora seq_entry_cluster+3
    beq :+
    jsr dn_release
    jcs dn_failed
:
    jmp dm_next
@done:
    clc
    rts
.segment "DOS_CORE"

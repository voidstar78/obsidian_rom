; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"
save_dir_lba = save_scratch+8
save_dir_ptr = save_scratch+12
save_dir_empty = save_scratch+14
save_fat_lba = save_scratch+16
save_fat_ptr = save_scratch+20
save_cluster_first = save_scratch+22
save_scan_cluster = save_scratch+26
save_needed = save_scratch+30
save_run = save_scratch+31
save_sectors = save_scratch+32
save_fat_left = save_scratch+33
save_second_lba = save_scratch+34
save_sector_left = save_scratch+38
save_info_offset = save_scratch+40
save_remaining = save_scratch+42
save_publish_size = $b7a0
save_staging_byte = $b7a4
directory_growth_tail = $ace0
directory_growth_new = $ace4
directory_growth_count = $ace8

save_directory:
    stz save_prev_attr
    stz save_dir_empty
    stz save_dir_ptr+1
    jsr file_call_fat_dir_first
    jcs save_io_error
save_directory_entry:
    lda (dir_entry)
    jeq save_directory_end_marker
    cmp #$e5
    beq save_directory_deleted
    ldy #11
    lda (dir_entry),y
    and #8
    bne save_directory_next
    ldy #10
save_directory_match:
    lda (dir_entry),y
    cmp load_name,y
    bne save_directory_next
    dey
    bpl save_directory_match
    lda save_replace
    jeq save_exists
    cmp #2
    bne :+
    lda save_prev_attr
    cmp #$0f
    jeq save_exists
:
    ldy #11
    lda (dir_entry),y
    bit #1
    beq :+
    lda #11
    sta command_reply
    jmp save_exists
:
    and #$10              ; A folder cannot be replaced.
    jne save_exists
    stz save_dir_empty
    jsr file_call_save_record_dir
    ldy #26
    lda (dir_entry),y
    sta fat_cluster
    iny
    lda (dir_entry),y
    sta fat_cluster+1
    ldy #20
    lda (dir_entry),y
    sta fat_cluster+2
    iny
    lda (dir_entry),y
    sta fat_cluster+3
    clc
    rts
save_directory_deleted:
    lda save_dir_ptr+1
    bne save_directory_next
    stz save_dir_empty
    jsr file_call_save_record_dir
save_directory_next:
    lda (dir_entry)
    cmp #$e5
    beq @deleted
    ldy #11
    lda (dir_entry),y
    bra @record
@deleted:
    lda #0
@record:
    sta save_prev_attr
    fat_copy fat_cluster, directory_growth_tail
    jsr file_call_fat_dir_next
    jcc save_directory_entry
    lda fat_eoc
    jeq save_io_error
    lda save_replace
    cmp #2
    jeq save_scratch_not_found
    lda save_dir_ptr+1
    beq directory_grow
    bra save_directory_slot
save_directory_end_marker:
    lda save_replace
    cmp #2
    jeq save_scratch_not_found
    lda save_dir_ptr+1
    bne save_directory_slot
    ; A final-slot marker may have a successor in another sector.
    lda dir_entry
    cmp #$e0
    bne save_directory_remember_end
    lda dir_entry+1
    cmp #>(SD_BUFFER+$100)
    beq save_directory_sector_end
save_directory_remember_end:
    inc save_dir_empty
    jsr file_call_save_record_dir
save_directory_slot:
    stz save_replace
    lda save_dir_ptr+1
    jeq save_full
    clc
    rts

save_directory_sector_end:
    jsr file_call_save_record_dir
    jsr file_call_fat_dir_next
    bcc @successor
    lda fat_eoc
    beq @io_error
    ; A full final cluster is terminated by the end of its FAT chain.
    bra save_directory_slot
@successor:
    lda SD_BUFFER
    beq save_directory_slot
    stz SD_BUFFER
    jsr file_call_sd_write_wide
    bcc save_directory_slot
@io_error:
    jmp save_io_error

; Reserve one FAT cluster, zero its directory sectors, and then link it.
; The old directory stays valid until the new cluster is initialized.
directory_grow:
    lda save_length
    pha
    lda save_length+1
    pha
    lda #1
    sta save_length
    stz save_length+1
    jsr save_allocate
    pla
    sta save_length+1
    pla
    sta save_length
    jcs save_io_error
    jsr save_commit_allocation
    jcs save_io_error
    fat_copy save_cluster_first, directory_growth_new
    jsr info_debit
    jsr info_adjust
    jcs directory_growth_release
    fat_copy directory_growth_new, fat_cluster
    jsr file_call_fat32_cluster_lba
    jcs directory_growth_release
    fat_copy fat_work, save_dir_lba
    lda fat_spc
    sta directory_growth_count
    ldx #0
@zero:
    stz SD_BUFFER,x
    stz SD_BUFFER+$100,x
    inx
    bne @zero
@sector:
    jsr file_call_fat_read_lba_address
    jcs directory_growth_release
    jsr file_call_sd_write_wide
    jcs directory_growth_release
    dec directory_growth_count
    beq @link
    inc fat_work
    bne @sector
    inc fat_work+1
    bne @sector
    inc fat_work+2
    bne @sector
    inc fat_work+3
    bra @sector
@link:
    fat_copy directory_growth_tail, seq_entry_cluster
    fat_copy directory_growth_new, seq_entry_value
    jsr seq_write_entry
    ; Once publication was attempted, the cluster may be reachable.
    jcs save_io_error
    stz save_dir_ptr
    lda #>SD_BUFFER
    sta save_dir_ptr+1
    lda #1
    sta save_dir_empty
    stz save_replace
    clc
    rts

directory_growth_release:
    fat_copy directory_growth_new, seq_entry_cluster
    jsr seq_release_chain
    jmp save_io_error

save_scratch_not_found:
    stz save_replace
    clc
    rts

.segment "CODE"
save_record_dir:
    lda dir_entry
    sta save_dir_ptr
    lda dir_entry+1
    sta save_dir_ptr+1
    fat_copy fat_sector, save_dir_lba
    rts
.segment "DOS_CORE"

; Allocate a contiguous run wholly inside one FAT sector. This makes
; each FAT copy a single sector update and bounds the partial-write window.
save_prepare_counts:
    lda save_length+1
    lsr
    tax
    lda save_length+1
    and #1
    ora save_length
    beq :+
    inx
:
    stx save_sectors
    txa
    dec a
    ldx fat_shift
    beq save_allocate_count
save_allocate_divide:
    lsr
    dex
    bne save_allocate_divide
save_allocate_count:
    inc a
    sta save_needed
    rts

; Reuse the commit counter until a run is found. A negative value
; requests one adjacent sector first (old file or current stream tail).
; Positive probes every 257th FAT sector. Zero scans exhaustively.
save_probe = save_fat_left
save_editor_allocate:
    lda save_old_count
    beq save_allocate
    jsr save_prepare_counts
    fat_copy save_old_chain, save_scan_cluster
save_allocate_near:
    lda save_scan_cluster
    and #$80
    sta save_scan_cluster
    lda #$ff
    bra save_set_probe
save_allocate:
    jsr save_prepare_counts
save_allocate_first:
    lda #1
    bra save_restart
save_exhausted:
    lda save_probe
    jeq save_full
    lda #0
save_restart:
    ldx #3
@zero:
    stz save_scan_cluster,x
    dex
    bpl @zero
save_set_probe:
    sta save_probe
save_allocate_sector:
    ; Check the primary FAT extent before reading even a speculative LBA.
    fat_copy save_scan_cluster, fat_work
    jsr save_sector_address
    bcs save_exhausted
    fat_copy fat_work, save_fat_lba
    jsr file_call_fat_read_lba
    jcs save_io_error
    stz dir_entry
    lda #>SD_BUFFER
    sta dir_entry+1
    stz save_run
save_allocate_entry:
    fat_compare save_scan_cluster, fat_cluster_max
    bcc save_allocate_range
    jne save_exhausted
save_allocate_range:
    lda save_scan_cluster+1
    ora save_scan_cluster+2
    ora save_scan_cluster+3
    bne save_allocate_inspect
    lda save_scan_cluster
    cmp #2
    bcc save_allocate_occupied
save_allocate_inspect:
    jsr save_fat_free
    bne save_allocate_occupied
    lda save_run
    bne save_allocate_continue
    fat_copy save_scan_cluster, save_cluster_first
    lda dir_entry
    sta save_fat_ptr
    lda dir_entry+1
    sta save_fat_ptr+1
save_allocate_continue:
    inc save_run
    lda save_run
    cmp save_needed
    beq save_allocate_found
    bra save_allocate_next
save_allocate_occupied:
    stz save_run
save_allocate_next:
    inc save_scan_cluster
    bne :+
    inc save_scan_cluster+1
    bne :+
    inc save_scan_cluster+2
    bne :+
    inc save_scan_cluster+3
:
    jsr save_step_entry
    lda dir_entry+1
    cmp #>SD_BUFFER_END
    bcc save_allocate_entry
    ; The completed sector already advanced 128 entries. Skip another
    ; 256 sectors (32768 clusters) only during the sparse pass.
    lda save_probe
    jeq save_allocate_sector
    bpl @stride
    lda #1
    sta save_probe
    jmp save_allocate_sector
@stride:
    clc
    lda save_scan_cluster+1
    adc #$80
    sta save_scan_cluster+1
    jcc save_allocate_sector
    inc save_scan_cluster+2
    jne save_allocate_sector
    inc save_scan_cluster+3
    jmp save_allocate_sector
save_allocate_found:
    ; Bound the primary sector against the start of the end of FAT 1.
    fat_copy fat_table, save_second_lba
    fat_add fat_size, save_second_lba
    fat_compare save_fat_lba, save_second_lba
    jcs save_full
    fat_copy save_fat_lba, save_second_lba
    fat_add fat_size, save_second_lba
    clc
    rts

save_fat_free:
    ldy #3
    lda (dir_entry),y
    and #15
    dey
    ora (dir_entry),y
    dey
    ora (dir_entry),y
    ora (dir_entry)
    rts

save_step_entry:
    clc
    lda dir_entry
    adc #4
    sta dir_entry
    bcc save_step_entry_done
    inc dir_entry+1
save_step_entry_done:
    rts

save_commit:
    jsr save_validate_mirror
    jcs save_io_error
    jsr save_payload
    jcs save_io_error
save_commit_metadata:
    jsr save_commit_allocation
    jcs save_io_error
    jsr save_invalidate_info
    jcs save_io_error
    lda save_length
    sta save_publish_size
    lda save_length+1
    sta save_publish_size+1
    stz save_publish_size+2
    stz save_publish_size+3
    jsr save_publish_directory
    jcs save_io_error
    jmp save_release_old

save_commit_allocation:
    ; Preserve unrelated entries independently in each FAT copy.
    jsr save_validate_mirror
    bcs save_commit_alloc_done
    fat_copy save_fat_lba, fat_work
    jsr save_commit_fat
    bcs save_commit_alloc_done
    lda fat_table_count
    cmp #2
    bne save_commit_alloc_single
    fat_copy save_second_lba, fat_work
    jmp save_commit_fat
save_commit_alloc_single:
    clc
save_commit_alloc_done:
    rts

save_publish_directory:
    fat_copy save_dir_lba, fat_work
    jsr file_call_fat_read_lba
    jcs save_io_error
    lda save_dir_ptr
    sta dir_entry
    lda save_dir_ptr+1
    sta dir_entry+1
    lda (dir_entry)
    cmp #$e5
    beq save_commit_clear
    cmp #0
    beq save_commit_clear
    lda save_replace
    jeq save_io_error
save_commit_clear:
    jsr save_fill_entry
    lda save_dir_empty
    beq save_commit_publish
    ldy #32
    lda #0
    sta (dir_entry),y
save_commit_publish:
    inc seq_publish_attempted
    jmp file_call_sd_write_wide

save_fill_entry:
    lda #0
    ldy #31
save_commit_zero:
    sta (dir_entry),y
    dey
    bpl save_commit_zero
    ldy #10
save_commit_name:
    lda load_name,y
    sta (dir_entry),y
    dey
    bpl save_commit_name
    ldy #11
    lda #$20
    sta (dir_entry),y
    ldy #20
    lda save_cluster_first+2
    sta (dir_entry),y
    iny
    lda save_cluster_first+3
    sta (dir_entry),y
    ldy #24
    lda #$21              ; Jan 1, 1980 when a timestamp is unavailable.
    sta (dir_entry),y
    ldy #26
    lda save_cluster_first
    sta (dir_entry),y
    iny
    lda save_cluster_first+1
    sta (dir_entry),y
    iny
    ldx #0
save_publish_size_byte:
    lda save_publish_size,x
    sta (dir_entry),y
    iny
    inx
    cpx #4
    bne save_publish_size_byte
    rts

save_validate_mirror:
    lda fat_table_count
    cmp #2
    bne save_validate_single
    fat_copy save_second_lba, fat_work
    jsr file_call_fat_read_lba
    bcs save_validate_done
    jmp save_check_run
save_validate_single:
    clc
save_validate_done:
    rts

save_check_run:
    jsr file_call_save_load_fat_ptr
    ldx save_needed
save_check_run_entry:
    jsr save_fat_free
    bne save_check_run_occupied
    jsr save_step_entry
    dex
    bne save_check_run_entry
    clc
    rts
save_check_run_occupied:
    sec
    rts

.segment "CODE"
save_load_fat_ptr:
    lda save_fat_ptr
    sta dir_entry
    lda save_fat_ptr+1
    sta dir_entry+1
    rts

.segment "DOS_CORE"
save_commit_fat:
    jsr file_call_fat_read_lba
    bcs save_commit_fat_done
    jsr save_check_run
    bcs save_commit_fat_done
    jsr file_call_save_load_fat_ptr
    fat_copy save_cluster_first, save_scan_cluster
    lda save_needed
    sta save_fat_left
save_commit_fat_entry:
    dec save_fat_left
    beq save_commit_fat_last
    inc save_scan_cluster
    bne :+
    inc save_scan_cluster+1
    bne :+
    inc save_scan_cluster+2
    bne :+
    inc save_scan_cluster+3
:
    ldy #0
    lda save_scan_cluster
    sta (dir_entry),y
    iny
    lda save_scan_cluster+1
    sta (dir_entry),y
    iny
    lda save_scan_cluster+2
    sta (dir_entry),y
    iny
    lda (dir_entry),y
    and #$f0
    ora save_scan_cluster+3
    sta (dir_entry),y
    jsr save_step_entry
    bra save_commit_fat_entry
save_commit_fat_last:
    ldy #3
    lda (dir_entry),y
    ora #15
    sta (dir_entry),y
    dey
    lda #$ff
save_commit_fat_eoc:
    sta (dir_entry),y
    dey
    bpl save_commit_fat_eoc
    jmp file_call_sd_write_wide
save_commit_fat_done:
    rts

save_payload:
    fat_copy save_cluster_first, fat_cluster
    jsr file_call_fat32_cluster_lba
    fat_copy fat_work, fat_sector
    stz save_out
    lda #>save_buffer
    ldx file_operation
    cpx #10
    bne :+
    lda #$a0 ; EDIT has already staged raw bytes for this file.
:
    sta save_out+1
    lda save_length
    sta save_remaining
    lda save_length+1
    sta save_remaining+1
    lda save_sectors
    sta save_sector_left
save_payload_sector:
    ldy #0
save_payload_first:
    jsr save_payload_byte
    sta SD_BUFFER+$000,y
    iny
    bne save_payload_first
save_payload_second:
    jsr save_payload_byte
    sta SD_BUFFER+$100,y
    iny
    bne save_payload_second
    fat_copy fat_sector, fat_work
    jsr file_call_fat_read_lba_address
    bcs save_payload_done
    jsr file_call_sd_write_wide
    bcs save_payload_done
    dec save_sector_left
    beq save_payload_done
    inc fat_sector
    bne save_payload_sector
    inc fat_sector+1
    bne save_payload_sector
    inc fat_sector+2
    bne save_payload_sector
    inc fat_sector+3
    bra save_payload_sector
save_payload_done:
    rts

save_payload_byte:
    lda save_remaining
    ora save_remaining+1
    beq save_payload_byte_empty
    lda save_remaining
    bne :+
    dec save_remaining+1
:
    dec save_remaining
    lda file_operation
    cmp #10
    bne @basic
    jsr file_call_load_cache_get
    bra @advance
@basic:
    lda save_out+1
    pha
    jsr save_staging_page
    sta save_out+1
    lda (save_out)
    sta save_staging_byte
    pla
    sta save_out+1
    lda save_staging_byte
@advance:
    inc save_out
    bne save_payload_byte_done
    inc save_out+1
save_payload_byte_done:
    rts
save_payload_byte_empty:
    lda #0
    rts

; Keep a known FSInfo count usable by other writers. Count allocations
; once per chain and free each only after both FAT copies were updated.
; The raw SAVE path uses save_old_chain, so keep shared accounting in
; idle sequential storage outside the 32-byte retained VFAT name tail.
info_pending = save_old_chain+32
info_delta = seq_buffer+480
info_count = info_delta+4
info_mode = info_count+4
.assert info_delta > dn_equal, error, "FSInfo overlaps command state"

info_zero:
    ldx #3
@clear:
    stz info_delta,x
    dex
    bpl @clear
    rts

info_debit:
    ldx #3
@minus:
    lda #$ff
    sta info_delta,x
    dex
    bpl @minus
    rts

info_adjust:
    lda #1
    bra info_begin
save_invalidate_info:
    lda #0
info_begin:
    sta info_mode
    ldx #3
@unknown:
    lda #$ff
    sta info_count,x
    dex
    bpl @unknown
    lda fat_fsinfo
    sta save_info_offset
    lda fat_fsinfo+1
    sta save_info_offset+1
    jsr save_update_info
    bcs save_invalidate_info_done
    stz info_mode
    lda fat_backup_boot
    ora fat_backup_boot+1
    beq save_invalidate_info_done
    clc
    lda fat_fsinfo
    adc fat_backup_boot
    sta save_info_offset
    lda fat_fsinfo+1
    adc fat_backup_boot+1
    sta save_info_offset+1
    bcs save_invalidate_info_skip
    jmp save_update_info
save_invalidate_info_skip:
    clc
save_invalidate_info_done:
    rts

save_update_info:
    lda save_info_offset
    ora save_info_offset+1
    jeq save_update_info_skip
    fat_copy fat_partition, fat_work
    clc
    lda fat_work
    adc save_info_offset
    sta fat_work
    lda fat_work+1
    adc save_info_offset+1
    sta fat_work+1
    bcc save_update_info_bound
    inc fat_work+2
    bne save_update_info_bound
    inc fat_work+3
    beq save_update_info_skip
save_update_info_bound:
    fat_compare fat_work, fat_table
    bcs save_update_info_skip
    jsr file_call_fat_read_lba
    bcs save_update_info_done
    ldx #3
save_update_info_signatures:
    lda SD_BUFFER+$000,x
    cmp file_fat_fsinfo_lead,x
    bne save_update_info_skip
    lda SD_BUFFER+$1e4,x
    cmp file_fat_fsinfo_struct,x
    bne save_update_info_skip
    dex
    bpl save_update_info_signatures
    ; The live primary is authoritative. Stock can leave a stale backup.
    lda info_mode
    cmp #1
    bne @publish
    inc info_mode
    lda SD_BUFFER+$1eb
    cmp #$10
    bcs @publish             ; Unknown or beyond FAT32 cluster range.
    clc
    ldx #0
@add:
    lda SD_BUFFER+$1e8,x
    adc info_delta,x
    sta info_count,x
    inx
    txa
    eor #4
    bne @add
    lda info_count+3
    cmp #$10
    bcc @publish
    ; A stale input count underflowed or overflowed.
    ldx #3
    lda #$ff
@invalid:
    sta info_count,x
    dex
    bpl @invalid
@publish:
    ldx #3
@store:
    lda info_count,x
    sta SD_BUFFER+$1e8,x
    lda #$ff
    sta SD_BUFFER+$1ec,x
    dex
    bpl @store
    jmp file_call_sd_write_wide
save_update_info_skip:
    clc
save_update_info_done:
    rts

; Capture the existing chain before allocating. No old data is touched
; until after a verified directory write publishes the replacement.
save_collect_old:
    lda save_replace
    beq @done
    lda fat_cluster
    ora fat_cluster+1
    ora fat_cluster+2
    ora fat_cluster+3
    beq @done
    stz fat_eoc
@cluster:
    jsr file_call_fat_valid_cluster
    jcs save_io_error
    ldx save_old_count
    cpx #save_old_max*4
    jcs save_full
    lda fat_cluster
    sta save_old_chain,x
    lda fat_cluster+1
    sta save_old_chain+1,x
    lda fat_cluster+2
    sta save_old_chain+2,x
    lda fat_cluster+3
    sta save_old_chain+3,x
    txa
    clc
    adc #4
    sta save_old_count
    jsr file_call_fat_follow
    bcc @cluster
    lda fat_eoc
    jeq save_io_error
@done:
    clc
    rts

save_release_old:
    stz save_old_index
save_release_old_cluster:
    ldx save_old_index
    cpx save_old_count
    beq save_release_old_done
    lda save_old_chain,x
    sta fat_work
    and #$7f
    asl
    asl
    sta save_fat_ptr
    lda #>SD_BUFFER
    adc #0
    sta save_fat_ptr+1
    lda save_old_chain+1,x
    sta fat_work+1
    lda save_old_chain+2,x
    sta fat_work+2
    lda save_old_chain+3,x
    sta fat_work+3
    ldy #7
save_release_old_sector:
    lsr fat_work+3
    ror fat_work+2
    ror fat_work+1
    ror fat_work
    dey
    bne save_release_old_sector
    fat_add fat_table, fat_work
    jsr file_call_save_release_entry
    jcs save_io_error
    lda fat_table_count
    cmp #2
    bne save_release_old_next
    fat_add fat_size, fat_work
    jsr file_call_save_release_entry
    jcs save_io_error
save_release_old_next:
    lda save_old_index
    clc
    adc #4
    sta save_old_index
    jmp save_release_old_cluster
save_release_old_done:
    clc
    rts

.segment "CODE"
save_release_entry:
    jsr fat_read_lba
    bcs @done
    jsr save_load_fat_ptr
    ldy #3
    lda (dir_entry),y
    and #$f0
    sta (dir_entry),y
    dey
    lda #0
@clear:
    sta (dir_entry),y
    dey
    bpl @clear
    jmp sd_write_wide
@done:
    rts
.segment "DOS_CORE"


; Locate a 28-bit FAT entry in the primary table, without touching data sectors.
seq_entry_address:
    fat_copy seq_entry_cluster, fat_cluster
    jsr file_call_fat_valid_cluster
    jcs seq_entry_bad
    lda seq_entry_cluster
    and #$7f
    asl
    asl
    sta save_fat_ptr
    lda #>SD_BUFFER
    adc #0
    sta save_fat_ptr+1
    fat_copy seq_entry_cluster, fat_work
save_sector_address:
    ldy #7
seq_entry_shift:
    lsr fat_work+3
    ror fat_work+2
    ror fat_work+1
    ror fat_work
    dey
    bne seq_entry_shift
    fat_compare fat_work, fat_size
    bcs seq_entry_bad
    fat_add fat_table, fat_work
    rts
seq_entry_bad:
    sec
    rts

seq_write_entry:
    jsr seq_entry_address
    bcs seq_entry_done
    jsr seq_write_entry_copy
    bcs seq_entry_done
    lda fat_table_count
    cmp #2
    bne seq_entry_single
    fat_add fat_size, fat_work
    bcs seq_entry_done
    bra seq_write_entry_copy
seq_entry_single:
    clc
seq_entry_done:
    rts

seq_write_entry_copy:
    jsr file_call_fat_read_lba
    bcs seq_entry_done
    jsr file_call_save_load_fat_ptr
    ldy #3
    lda (dir_entry),y
    and #$f0
    ora seq_entry_value,y
    sta (dir_entry),y
    dey
seq_write_entry_byte:
    lda seq_entry_value,y
    sta (dir_entry),y
    dey
    bpl seq_write_entry_byte
    jmp file_call_sd_write_wide

; Release a detached chain with constant workspace. Once an entry is
; cleared, a damaged cycle will encounter a free entry and fail.
seq_release_chain:
    jsr info_zero
    bra seq_release_start
seq_release_output:
    fat_copy info_pending, info_delta
seq_release_start:
    lda seq_entry_cluster
    ora seq_entry_cluster+1
    ora seq_entry_cluster+2
    ora seq_entry_cluster+3
    jeq info_adjust
seq_release_next:
    jsr seq_entry_address
    bcs seq_entry_done
    jsr file_call_fat_read_lba
    bcs seq_entry_done
    jsr file_call_save_load_fat_ptr
    jsr save_fat_free
    beq seq_entry_bad
    stz seq_entry_value
    stz seq_entry_value+1
    stz seq_entry_value+2
    stz seq_entry_value+3
    ldy #3
seq_release_read:
    lda (dir_entry),y
    sta seq_successor,y
    dey
    bpl seq_release_read
    lda seq_successor+3
    and #$0f
    sta seq_successor+3
    jsr seq_write_entry
    jcs seq_entry_done
    inc info_delta
    bne :+
    inc info_delta+1
    bne :+
    inc info_delta+2
    bne :+
    inc info_delta+3
:
    lda seq_successor+3
    cmp #$0f
    bne seq_release_advance
    lda seq_successor+2
    and seq_successor+1
    cmp #$ff
    bne seq_release_advance
    lda seq_successor
    cmp #$f8
    jcs info_adjust
seq_release_advance:
    fat_copy seq_successor, seq_entry_cluster
    bra seq_release_next

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "FAT_CORE"

fat_enabled = $b468
fat_shift = $b469
fat_spc = $b46a
fat_eoc = $b46b
fat_partition = $b46c
fat_end = $b470
fat_table = $b474
fat_data_lba = $b478
fat_size = $b47c
fat_root = $b480
fat_cwd = $b484
fat_cluster = $b488
fat_sector = $b48c
fat_offset = $b490
fat_budget = $b491
fat_want_dir = $b493
fat_cmd_lfn = $b494
fat_total = $b495
fat_cluster_max = $b499
fat_work = $b49d
fat_fsinfo = $b4a1
fat_free_hint = $b4a3
fat_table_count = $b4f4
fat_backup_boot = $b4f5
fat_kib_valid = $b4f7
fat_kib_cached = $b4f8

; Copy a four-byte little-endian word. X is scratch.
.macro fat_copy source, target
    .local loop
    ldx #3
loop:
    lda source,x
    sta target,x
    dex
    bpl loop
.endmacro

; Compare two unsigned 32-bit words, returning the CMP flags.
.macro fat_compare left, right
    .local loop, done
    ldx #3
loop:
    lda left,x
    cmp right,x
    bne done
    dex
    bpl loop
    lda #0
    cmp #0
done:
.endmacro

; Add a four-byte word, preserving carry between bytes.
.macro fat_add source, target
    .local loop
    clc
    ldx #0
    ldy #4
loop:
    lda target,x
    adc source,x
    sta target,x
    inx
    dey
    bne loop
.endmacro

; Move a contiguous disk LBA word to the VERA SPI driver's split workspace.
fat_read_lba_rom:
    jsr fat_read_lba_address_rom
    bcs fat_bad
    jmp sd_read_wide_rom
fat_read_lba_address_rom:
    fat_compare fat_work, fat_end
    bcs fat_bad
    fat_compare fat_work, fat_partition
    bcc fat_bad
    lda fat_work
    sta ZP_LBA_LOW
    lda fat_work+1
    sta ZP_LBA_HIGH
    lda fat_work+2
    sta SD_LBA_EXT
    lda fat_work+3
    sta SD_LBA_EXT+1
    clc
    rts
fat_bad:
    sec
    rts

fat32_mount_rom:
    stz fat_kib_valid
    stz ZP_LBA_LOW
    stz ZP_LBA_HIGH
    jsr sd_read_rom
    jcs fat_bad
    lda SD_BUFFER+$1fe
    cmp #$55
    jne fat_bad
    lda SD_BUFFER+$1ff
    cmp #$aa
    jne fat_bad
    lda SD_BUFFER+$1c2
    cmp #$0b
    beq fat32_mount_partition
    cmp #$0c
    jne fat_bad
fat32_mount_partition:
    fat_copy SD_BUFFER+$1c6, fat_partition
    fat_copy SD_BUFFER+$1ca, fat_end
    fat_add fat_partition, fat_end
    jcs fat_bad
    fat_copy fat_partition, fat_work
    jsr fat_read_lba_rom
    jcs fat_bad
    lda SD_BUFFER+$1fe
    cmp #$55
    jne fat_bad
    lda SD_BUFFER+$1ff
    cmp #$aa
    jne fat_bad
    lda SD_BUFFER+$00b
    ora SD_BUFFER+$011
    ora SD_BUFFER+$012
    ora SD_BUFFER+$016
    ora SD_BUFFER+$017
    ora SD_BUFFER+$02a
    ora SD_BUFFER+$02b
    jne fat_bad
    lda SD_BUFFER+$00c
    cmp #2
    jne fat_bad
    lda SD_BUFFER+$00d
    jeq fat_bad
    sta fat_spc
    ldx #0
fat32_mount_log:
    cmp #1
    beq fat32_mount_log_done
    lsr a
    jcs fat_bad
    inx
    bra fat32_mount_log
fat32_mount_log_done:
    stx fat_shift
    lda SD_BUFFER+$010
    sta fat_table_count
    jeq fat_bad
    cmp #3
    jcs fat_bad
    lda SD_BUFFER+$028                 ; Only use a mirrored FAT.
    and #$80
    jne fat_bad
    fat_copy SD_BUFFER+$020, fat_total
    fat_add fat_partition, fat_total
    jcs fat_bad
    fat_compare fat_total, fat_end
    bcc fat32_mount_end_ok
    beq fat32_mount_end_ok
    jmp fat_bad
fat32_mount_end_ok:
    fat_copy fat_total, fat_end
    fat_copy SD_BUFFER+$024, fat_size
    lda SD_BUFFER+$00e
    ora SD_BUFFER+$00f
    jeq fat_bad
    lda SD_BUFFER+$00e
    sta fat_table
    lda SD_BUFFER+$00f
    sta fat_table+1
    stz fat_table+2
    stz fat_table+3
    fat_add fat_partition, fat_table
    jcs fat_bad
    fat_copy fat_table, fat_data_lba
    fat_add fat_size, fat_data_lba
    jcs fat_bad
    lda SD_BUFFER+$010
    cmp #2
    bne fat32_mount_data
    fat_add fat_size, fat_data_lba
    jcs fat_bad
fat32_mount_data:
    ; Last usable cluster = floor((end - first_data) / SPC) + 1.
    sec
    ldx #0
    ldy #4
fat32_mount_subtract:
    lda fat_end,x
    sbc fat_data_lba,x
    sta fat_cluster_max,x
    inx
    dey
    bne fat32_mount_subtract
    jcc fat_bad
    ldx fat_shift
    beq fat32_mount_total
fat32_mount_shr:
    lsr fat_cluster_max+3
    ror fat_cluster_max+2
    ror fat_cluster_max+1
    ror fat_cluster_max
    dex
    bne fat32_mount_shr
fat32_mount_total:
    ; Enforce FAT32's minimum data-cluster count and 28-bit address space.
    lda fat_cluster_max+3
    cmp #$10
    jcs fat_bad
    lda fat_cluster_max+2
    ora fat_cluster_max+3
    bne fat32_mount_max
    lda fat_cluster_max+1
    cmp #$ff
    jne fat_bad
    lda fat_cluster_max
    cmp #$f5
    jcc fat_bad
fat32_mount_max:
    inc fat_cluster_max
    bne fat32_mount_root
    inc fat_cluster_max+1
    bne fat32_mount_root
    inc fat_cluster_max+2
    bne fat32_mount_root
    inc fat_cluster_max+3
fat32_mount_root:
    fat_copy SD_BUFFER+$02c, fat_root
    fat_copy fat_root, fat_cwd
    fat_copy fat_root, fat_cluster
    jsr fat_valid_cluster_rom
    jcs fat_bad
    lda SD_BUFFER+$030
    sta fat_fsinfo
    lda SD_BUFFER+$031
    sta fat_fsinfo+1
    lda SD_BUFFER+$032
    sta fat_backup_boot
    lda SD_BUFFER+$033
    sta fat_backup_boot+1
    ldx #10
fat32_mount_label:
    lda SD_BUFFER+$047,x
    sta dir_volume_label,x
    dex
    bpl fat32_mount_label
    inc fat_enabled
    clc
    rts

fat_valid_cluster_rom:
    lda fat_cluster+3
    and #$f0
    bne fat_bad_cluster
    lda fat_cluster+3
    cmp #$0f
    bne fat_valid_cluster_minimum
    lda fat_cluster+2
    and fat_cluster+1
    cmp #$ff
    bne fat_valid_cluster_minimum
    lda fat_cluster
    cmp #$f0
    bcs fat_bad_cluster
fat_valid_cluster_minimum:
    lda fat_cluster+1
    ora fat_cluster+2
    ora fat_cluster+3
    bne fat_valid_cluster_range
    lda fat_cluster
    cmp #2
    bcc fat_bad_cluster
fat_valid_cluster_range:
    fat_compare fat_cluster, fat_cluster_max
    bcc fat_valid_cluster_valid
    bne fat_bad_cluster
fat_valid_cluster_valid:
    clc
    rts
fat_bad_cluster:
    sec
    rts

fat_start_rom:
    stz fat_offset
    stz fat_eoc
    jsr fat_valid_cluster_rom
    bcs fat_bad_cluster
    jsr fat32_cluster_lba_rom
    fat_copy fat_work, fat_sector
    jmp fat_read_sector

fat_read_sector:
    fat_copy fat_sector, fat_work
    jmp fat_read_lba_rom

fat_advance_rom:
    inc fat_offset
    lda fat_offset
    cmp fat_spc
    bcs fat_follow_rom
    inc fat_sector
    bne fat_read_sector
    inc fat_sector+1
    bne fat_read_sector
    inc fat_sector+2
    bne fat_read_sector
    inc fat_sector+3
    bra fat_read_sector

fat_follow_rom:
    jsr fat_link_address_rom
    jcs fat_follow_fail
    jsr fat_read_lba_rom
    jcs fat_follow_fail
    jsr fat_link_decode_rom
    jcs fat_follow_fail
    jmp fat_start_rom

fat_link_address_rom:
    ; Entry offset within its FAT sector: (cluster & 127) * 4.
    lda fat_cluster
    and #$7f
    asl a
    asl a
    sta dir_entry
    lda #>SD_BUFFER
    adc #0
    sta dir_entry+1
    fat_copy fat_cluster, fat_work
    ldy #7
fat_follow_shift:
    lsr fat_work+3
    ror fat_work+2
    ror fat_work+1
    ror fat_work
    dey
    bne fat_follow_shift
    fat_compare fat_work, fat_size
    jcs fat_follow_fail
    fat_add fat_table, fat_work
    jcs fat_follow_fail
    clc
    rts

fat_link_decode_rom:
    ldy #3
fat_follow_cluster:
    lda (dir_entry),y
    sta fat_cluster,y
    dey
    bpl fat_follow_cluster
    lda fat_cluster+3
    and #$0f
    sta fat_cluster+3
    cmp #$0f
    bne fat_follow_continue
    lda fat_cluster+2
    and fat_cluster+1
    cmp #$ff
    bne fat_follow_continue
    lda fat_cluster
    cmp #$f8
    bcc fat_follow_continue
    inc fat_eoc
fat_follow_fail:
    sec
    rts
fat_follow_continue:
    jmp fat_valid_cluster_rom

fat_dir_first_rom:
    fat_copy fat_cwd, fat_cluster
    stz fat_budget
    lda #4
    sta fat_budget+1
    jsr fat_start_rom
    bcs fat_dir_result
fat_dir_buffer:
    stz dir_entry
    lda #>SD_BUFFER
    sta dir_entry+1
    clc
fat_dir_result:
    rts

fat_dir_next_rom:
    clc
    lda dir_entry
    adc #32
    sta dir_entry
    bcc fat_dir_next_ok
    inc dir_entry+1
    lda dir_entry+1
    cmp #>SD_BUFFER_END
    bcc fat_dir_next_ok
    lda fat_budget
    bne fat_dir_next_low
    dec fat_budget+1
fat_dir_next_low:
    dec fat_budget
    lda fat_budget
    ora fat_budget+1
    beq fat_dir_next_fail
    jsr fat_advance_rom
    bcc fat_dir_buffer
fat_dir_next_fail:
    sec
    rts
fat_dir_next_ok:
    clc
    rts

fat_find_rom:
    jsr fat_dir_first_rom
    bcs fat_find_fail
fat_find_entry:
    lda (dir_entry)
    beq fat_find_fail
    cmp #$e5
    beq fat_find_next
    ldy #11
    lda (dir_entry),y
    and #$18
    cmp fat_want_dir
    bne fat_find_next
    ldy #10
fat_find_name:
    lda (dir_entry),y
    cmp (prg_match),y
    bne fat_find_next
    dey
    bpl fat_find_name
fat_found_entry:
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
    and #$0f
    sta fat_cluster+3
    clc
    rts
fat_find_next:
    jsr fat_dir_next_rom
    bcc fat_find_entry
fat_find_fail:
    sec
    rts


; Reuse directory-record scratch while no listing channel is open.
lfn_initial_offset = dir_lfn_name
lfn_initial_order = lfn_initial_offset+1
lfn_last_units = lfn_initial_offset+2
lfn_expected = lfn_initial_offset+3
lfn_offset = lfn_initial_offset+4
lfn_checksum = lfn_initial_offset+5
lfn_active = lfn_initial_offset+6
lfn_unit = lfn_initial_offset+7
lfn_units = lfn_initial_offset+8
lfn_char = lfn_initial_offset+9

fat_find_long_rom:
    ; Native callers can count the final C NUL in the SETNAM length.
    lda load_name_length
    jeq fat_find_fail
    pha
    tay
    dey
    jsr fat_lfn_read_name
    bne @lookup
    dec load_name_length
@lookup:
    jsr fat_find_long_name
    pla
    sta load_name_length
    rts

fat_find_long_name:
    lda load_name_length
    jeq fat_find_fail
    jsr fat_long_setup
    jsr fat_dir_first_rom
    jcs fat_find_fail
@entry:
    lda (dir_entry)
    jeq fat_find_fail
    cmp #$e5
    beq @reset
    ldy #11
    lda (dir_entry),y
    cmp #$0f
    beq @slot
    and #$18
    cmp fat_want_dir
    bne @reset
    jsr fat_lfn_complete
    jeq fat_found_entry
@reset:
    stz lfn_active
    bra @next
@slot:
    jsr fat_match_lfn_slot
    bcs @reset
@next:
    jsr fat_dir_next_rom
    bcc @entry
    sec
    rts

fat_long_setup:
    ldx #1
    ldy #0
@count:
    cmp #14
    bcc @numbered
    sbc #13
    inx
    pha
    tya
    clc
    adc #13
    tay
    pla
    bra @count
@numbered:
    sta lfn_last_units
    stx lfn_initial_order
    sty lfn_initial_offset
    stz lfn_active
    rts

fat_lfn_complete:
    lda lfn_active
    beq @bad
    lda lfn_expected
    bne @bad
    ldy #0
    tya
@sum:
    lsr a
    bcc :+
    ora #$80
:
    clc
    adc (dir_entry),y
    iny
    cpy #11
    bne @sum
    cmp lfn_checksum
    rts
@bad:
    lda #1
    rts

fat_match_lfn_slot:
    lda (dir_entry)
    jmi @bad
    bit #$40
    beq @continued
    ldx lfn_initial_order
    stx lfn_expected
    lda lfn_initial_offset
    sta lfn_offset
    lda lfn_last_units
    sta lfn_units
    ; An exact multiple can end in a full slot or a separate NUL slot.
    lda (dir_entry)
    and #$1f
    cmp lfn_expected
    beq @last_checksum
    dec a
    cmp lfn_expected
    bne @last_checksum
    lda lfn_last_units
    cmp #13
    bne @last_checksum
    inc lfn_expected
    stz lfn_units
    lda lfn_offset
    clc
    adc #13
    sta lfn_offset
@last_checksum:
    ldy #13
    lda (dir_entry),y
    sta lfn_checksum
    lda #1
    sta lfn_active
    lda (dir_entry)
    eor #$40
    bra @ordinal
@continued:
    ldx lfn_active
    jeq @bad
    ldx #13
    stx lfn_units
@ordinal:
    cmp lfn_expected
    jne @bad
    cmp #0
    jeq @bad
    ldy #12
    lda (dir_entry),y
    jne @bad
    iny
    lda (dir_entry),y
    cmp lfn_checksum
    bne @bad
    ldy #26
    lda (dir_entry),y
    iny
    ora (dir_entry),y
    bne @bad
    stz lfn_unit
@unit:
    ldx lfn_unit
    ldy fat_lfn_offsets,x
    cpx lfn_units
    bcs @padding
    lda (dir_entry),y
    jsr fat_lfn_fold
    sta lfn_char
    iny
    lda (dir_entry),y
    bne @bad
    txa
    clc
    adc lfn_offset
    tay
    jsr fat_lfn_read_name
    cmp lfn_char
    beq @advance
    cmp #$c1
    bcc :+
    cmp #$db
    bcs :+
    and #$7f
:
    jsr fat_lfn_fold
    cmp lfn_char
    bne @bad
    bra @advance
@padding:
    lda #$ff
    cpx lfn_units
    bne :+
    lda #0
:
    cmp (dir_entry),y
    bne @bad
    iny
    cmp (dir_entry),y
    bne @bad
@advance:
    inc lfn_unit
    lda lfn_unit
    cmp #13
    bne @unit
    dec lfn_expected
    beq @good
    lda lfn_offset
    sec
    sbc #13
    sta lfn_offset
@good:
    clc
    rts
@bad:
    sec
    rts

fat_lfn_fold:
    cmp #'a'
    bcc @done
    cmp #'z'+1
    bcs @done
    and #$df
@done:
    rts

fat_lfn_offsets: .byte 1,3,5,7,9,14,16,18,20,22,24,28,30

.segment "CODE"
; High byte of the FAT32 reader's 24-bit remaining length. The low
; word lives in prg_length and is also used by the legacy loader.
load_remaining_high = $acef

fat32_load:
    ; Locate and stream the file using the caller’s LOAD destination mode.
    jsr disk_find_file
    jcs directory_file_error
    ldy #30
    lda (dir_entry),y
    sta load_remaining_high
    iny
    lda (dir_entry),y
    jne load_unsupported
    ldy #28
    lda (dir_entry),y
    sta prg_length
    iny
    lda (dir_entry),y
    sta prg_length+1
    ora load_remaining_high
    bne @start
    ; VLOAD discards up to two bytes. Short files, even those with
    ; no allocated cluster, leave VRAM and the requested address intact.
    lda prg_length
    cmp #3
    bcs @start
    lda file_operation
    cmp #basic_binary_read
    bne @regular
    lda load_secondary
    beq @empty
@regular:
    lda prg_length
    bne @start
    lda load_secondary
    cmp #load_raw_secondary
    jne directory_file_error
@empty:
    ldx load_address
    ldy load_address+1
    clc
    rts
@start:
    jsr fat_start
    jcs directory_file_error
    lda load_address
    sta prg_destination
    lda load_address+1
    sta prg_destination+1
    stz prg_source
    lda #>SD_BUFFER
    sta prg_source+1
    lda load_secondary
    cmp #load_raw_secondary
    beq fat32_load_bounds
    lda load_remaining_high
    ora prg_length+1
    bne fat32_load_header
    lda prg_length
    cmp #2
    jcc directory_file_error
fat32_load_header:
    lda load_secondary
    beq fat32_load_skip
    lda SD_BUFFER+$000
    sta prg_destination
    lda SD_BUFFER+$001
    sta prg_destination+1
fat32_load_skip:
    lda #2
    sta prg_source
    sec
    lda prg_length
    sbc #2
    sta prg_length
    lda prg_length+1
    sbc #0
    sta prg_length+1
    bcs fat32_load_bounds
    dec load_remaining_high
; Choose a transfer from the destination window, then validate bounds
; before the first write. Native banked RAM starts outside system bank 0.
fat32_load_bounds:
    lda load_operation
    cmp #load_vram_first_operation
    bcc @cpu
    jmp fat32_vram_load
@cpu:
    lda prg_destination
    sta prg_entry
    lda prg_destination+1
    sta prg_entry+1
    cmp #>disk_ram_start
    jcc load_unsupported
    cmp #>disk_ram_limit
    bcc @loram
    cmp #$a0
    jcc load_unsupported
    cmp #$c0
    jcs load_unsupported
    jmp fat32_banked_load
@loram:
    lda load_remaining_high
    jne load_unsupported
    clc
    lda prg_destination
    adc prg_length
    tax
    lda prg_destination+1
    adc prg_length+1
    jcs load_unsupported
    cmp #>disk_ram_limit
    bcc fat32_load_check
    jne load_unsupported
    cpx #0
    jne load_unsupported
fat32_load_check:
    lda prg_length
    ora prg_length+1
    jeq load_success
fat32_load_byte:
    lda (prg_source)
    ldx load_operation
    bne fat32_load_verify
    sta (prg_destination)
    bra fat32_load_advance
fat32_load_verify:
    cmp (prg_destination)
    bne fat32_load_mismatch
fat32_load_advance:
    jsr load_next_byte
    lda prg_length
    ora prg_length+1
    jeq load_success
    lda prg_source+1
    cmp #>SD_BUFFER_END
    bne fat32_load_byte
    jsr fat_advance
    jcs directory_file_error
    stz prg_source
    lda #>SD_BUFFER
    sta prg_source+1
    bra fat32_load_byte
fat32_load_mismatch:
    lda #$1c
    sec
    rts

; Keep VERA addr0 advancing across SD sectors. Addr1, DCSEL and ADDRSEL
; are independent of this transfer.
fat32_vram_load:
    lda prg_length
    ora prg_length+1
    ora load_remaining_high
    jeq load_success
    ; BASIC VLOAD and raw transfers use the 17-bit VERA wrap.
    ; Preserve the bounds check for native header-based LOAD.
    lda file_operation
    cmp #basic_binary_read
    beq @begin
    lda load_secondary
    cmp #load_raw_secondary
    beq @begin
    ; Add the full payload length before touching VERA. Operations
    ; 2 and 3 encode VRAM banks 0 and 1 with a bias of two.
    clc
    lda prg_destination
    adc prg_length
    tax
    lda prg_destination+1
    adc prg_length+1
    tay
    lda load_operation
    adc load_remaining_high
    jcs @outside
    cmp #4
    bcc @begin
    jne @outside
    ; Only the exclusive end may equal $20000.
    tya
    jne @outside
    cpx #0
    jne @outside
@begin:
    lda $9f25
    pha
    stz $9f25
    lda prg_destination
    sta $9f20
    lda prg_destination+1
    sta $9f21
    lda load_operation
    and #1
    ora #$10
    sta $9f22
@page:
    ; The source must start at a full page within SD_BUFFER.
    ; VERA handles destination advancement and 17-bit wrap.
    lda prg_source
    bne @copy
    lda prg_length+1
    ora load_remaining_high
    beq @copy
    ldy #0
@page_byte:
    .repeat 4
        lda (prg_source),y
        sta $9f23
        iny
    .endrepeat
    bne @page_byte
    inc prg_source+1
    inc prg_destination+1
    lda prg_length+1
    bne :+
    dec load_remaining_high
:
    dec prg_length+1
    bra @remaining
@copy:
    lda (prg_source)
    sta $9f23
    ; Borrow into the high count before the shared 16-bit decrement.
    lda prg_length
    ora prg_length+1
    bne :+
    dec load_remaining_high
:
    jsr load_next_byte
@remaining:
    lda prg_length
    ora prg_length+1
    ora load_remaining_high
    beq @complete
    lda prg_source
    bne @copy
    lda prg_source+1
    cmp #>SD_BUFFER_END
    bne @page
    jsr fat_advance
    bcs @io_error
    lda #>SD_BUFFER
    sta prg_source+1
    bra @page
@complete:
    pla
    sta $9f25
    jmp load_success
@io_error:
    pla
    sta $9f25
    jmp directory_file_error
@outside:
    jmp load_unsupported


.segment "FAT_CORE"
; The 8 KiB destination window and 512-byte sector cache wrap
; independently. FAT navigation and disk error exits run in bank 0.
fat32_banked_load_rom:
    lda prg_length
    ora prg_length+1
    ora load_remaining_high
    jeq @success
@bank:
    lda disk_transfer_bank
    jeq @unsupported
    ldx basic_mem_banks
    beq @page
    cmp basic_mem_banks
    jcs @unsupported
@page:
    ; A full source page stays inside the sector. The destination can
    ; have a different alignment after skipping a PRG header. Only the
    ; final window page needs a check for crossing into ROM space.
    lda prg_source
    ora load_operation
    bne @byte
    tay
    lda prg_destination+1
    cmp #$bf
    bne @page_length
    lda prg_destination
    bne @byte
@page_length:
    lda prg_length+1
    ora load_remaining_high
    beq @byte
    ldx disk_transfer_bank
@copy:
    lda (prg_source),y
    stx $00
    sta (prg_destination),y
    stz $00
    iny
    bne @copy
    inc prg_source+1
    lda prg_length+1
    bne :+
    dec load_remaining_high
:
    dec prg_length+1
    bra @next_page
@byte:
    lda (prg_source)
    ldx disk_transfer_bank
    stx $00
    ldx load_operation
    bne @verify
    sta (prg_destination)
    stz $00
    bra @advance
@verify:
    cmp (prg_destination)
    stz $00
    jne @mismatch
@advance:
    inc prg_source
    bne :+
    inc prg_source+1
:
    lda prg_length
    bne @decrement_low
    lda prg_length+1
    bne @decrement_mid
    dec load_remaining_high
@decrement_mid:
    dec prg_length+1
@decrement_low:
    dec prg_length
    inc prg_destination
    bne @more
@next_page:
    inc prg_destination+1
    lda prg_destination+1
    cmp #$c0
    bne @more
    ; Return an exclusive position in the next RAM bank when it exists.
    ldx disk_transfer_bank
    inx
    beq @bank_end
    lda basic_mem_banks
    beq @wrap
    cpx basic_mem_banks
    bcs @bank_end
@wrap:
    stx disk_transfer_bank
    lda #$a0
    sta prg_destination+1
@more:
    lda prg_length
    ora prg_length+1
    ora load_remaining_high
    beq @success
    ; Only test for a new sector or batch at source page boundaries.
    lda prg_source
    bne @byte
    lda prg_source+1
    cmp #>SD_BUFFER_END
    bne @in_sector
    jsr fat_advance_rom
    bcs @file_error
    ; Both paths reach SD_BUFFER_END with a zero low byte.
    lda #>SD_BUFFER
    sta prg_source+1
@in_sector:
    jmp @page
@bank_end:
    lda prg_length
    ora prg_length+1
    ora load_remaining_high
    bne @unsupported
    ; Publish an exact end at the installed bank boundary, without
    ; allowing the next byte to overwrite the system workspace.
    lda load_secondary
    cmp #2
    bne @success
    stz disk_transfer_bank
    lda #$a0
    sta prg_destination+1
    bra @success
@unsupported:
    lda #$1d
    sec
    rts
@file_error:
    lda #4
    sec
    rts
@mismatch:
    lda #$1c
    sec
    rts
@success:
    ldx prg_destination
    ldy prg_destination+1
    clc
    rts

.segment "FAT_CORE"
fat_cd_remaining = $b666

; Resolve the path one component at a time. Commit the new working
; directory only if every lookup succeeds.
fat_cd_command_rom:
    lda fat_enabled
    jeq fat_cd_device_error
    ldy #0
    jsr fat_lfn_read_name
    and #$5f
    cmp #'L'
    jeq dn_command
    cmp #'F'
    jeq dn_command
    cmp #'M'
    jeq dn_command
    cmp #'S'
    jeq dn_command
    cmp #'R'
    jeq dn_command
    cmp #'I'
    jeq fat_initialize_command
    cmp #'C'
    jne fat_cd_error
    lda load_name_length
    cmp #2
    jcc fat_cd_error
    iny
    jsr fat_lfn_read_name
    and #$5f
    cmp #'D'
    beq :+
    lda #'C'
    jmp dn_command
:
    lda load_name_length
    cmp #4
    jcc fat_cd_error
    iny
    jsr fat_lfn_read_name
    cmp #':'
    jne fat_cd_error
    lda load_name_length
    pha
    lda load_name_pointer
    pha
    lda load_name_pointer+1
    pha
    ldx #3
fat_cd_walk_save_cwd:
    lda fat_cwd,x
    pha
    dex
    bpl fat_cd_walk_save_cwd
    ldy #3
    jsr fat_cd_advance
    ldy #0
    jsr fat_lfn_read_name
    cmp #'/'
    bne fat_cd_walk_next
    fat_copy fat_root, fat_cwd
fat_cd_walk_next:
    lda load_name_length
    beq fat_cd_walk_done
    ldy #0
    jsr fat_lfn_read_name
    cmp #'/'
    bne fat_cd_walk_component
    iny
    jsr fat_cd_advance
    bra fat_cd_walk_next
fat_cd_walk_component:
    iny
    cpy load_name_length
    beq fat_cd_walk_split
    jsr fat_lfn_read_name
    cmp #'/'
    bne fat_cd_walk_component
fat_cd_walk_split:
    lda load_name_length
    sty fat_cd_remaining
    sec
    sbc fat_cd_remaining
    sta fat_cd_remaining
    sty load_name_length
    jsr fat_cd_component_rom
    bcs fat_cd_walk_rollback
    ldy load_name_length
    clc
    tya
    adc fat_cd_remaining
    sta load_name_length
    jsr fat_cd_advance
    bra fat_cd_walk_next
fat_cd_walk_done:
    pla
    pla
    pla
    pla
    clc
    bra fat_cd_walk_restore_name
fat_cd_walk_rollback:
    ldx #0
fat_cd_walk_restore_cwd:
    pla
    sta fat_cwd,x
    inx
    cpx #4
    bne fat_cd_walk_restore_cwd
    sec
fat_cd_walk_restore_name:
    pla
    sta load_name_pointer+1
    pla
    sta load_name_pointer
    pla
    sta load_name_length
    lda #4
    rts

; Consume Y bytes of the original descriptor.
fat_cd_advance:
    tya
    eor #$ff
    sec
    adc load_name_length
    sta load_name_length
    tya
    clc
    adc load_name_pointer
    sta load_name_pointer
    bcc @done
    inc load_name_pointer+1
@done:
    rts

fat_cd_component_rom:
    lda #$10
    sta fat_want_dir
    ldy #0
    jsr fat_lfn_read_name
    cmp #'.'
    bne fat_cd_part_name
    lda load_name_length
    cmp #1
    beq fat_cd_part_unchanged
    cmp #2
    bne fat_cd_part_name
    iny
    jsr fat_lfn_read_name
    cmp #'.'
    bne fat_cd_part_name
    fat_compare fat_cwd, fat_root
    beq fat_cd_part_unchanged
    lda #<fat_parent_name
    sta prg_match
    lda #>fat_parent_name
    sta prg_match+1
    jsr fat_find_rom
    bra fat_cd_part_found
fat_cd_part_name:
    jsr fat_cd_short_name
    bcs fat_cd_part_long
    jsr fat_find_rom
    bcc fat_cd_part_found
fat_cd_part_long:
    jsr fat_find_long_rom
fat_cd_part_found:
    bcs fat_cd_part_return
    lda fat_cluster
    ora fat_cluster+1
    ora fat_cluster+2
    ora fat_cluster+3
    bne fat_cd_part_probe
    ; Only ".." can refer to root by a zero cluster. A damaged child
    ; directory must never redirect a destructive path to the root.
    lda load_name_length
    cmp #2
    bne fat_cd_invalid
    ldy #0
    jsr fat_lfn_read_name
    cmp #'.'
    bne fat_cd_invalid
    iny
    jsr fat_lfn_read_name
    cmp #'.'
    bne fat_cd_invalid
    fat_copy fat_root, fat_cluster
fat_cd_part_probe:
    jsr fat_start_rom
    bcs fat_cd_part_return
    fat_copy fat_cluster, fat_cwd
fat_cd_part_unchanged:
    clc
fat_cd_part_return:
    rts
fat_cd_invalid:
    sec
    rts

fat_cd_device_error:
    lda #5
    sec
    rts
fat_cd_error:
    lda #4
    sec
    rts
fat_parent_name: .byte "..         "

; Validate the FAT32 FSInfo signatures and free-cluster count.
; Success leaves the hint in SD_BUFFER. The last valid cluster number is
; inclusive, so at most fat_cluster_max-1 clusters are available.
fat_read_free_hint:
    lda fat_fsinfo
    and fat_fsinfo+1
    cmp #$ff
    jeq fat_fsinfo_invalid
    fat_copy fat_partition, fat_work
    clc
    lda fat_work
    adc fat_fsinfo
    sta fat_work
    lda fat_work+1
    adc fat_fsinfo+1
    sta fat_work+1
    lda fat_work+2
    adc #0
    sta fat_work+2
    lda fat_work+3
    adc #0
    sta fat_work+3
    bcs fat_fsinfo_invalid
    jsr fat_read_lba_rom
    bcs fat_fsinfo_invalid
    ldx #3
fat_directory_free_signature:
    lda SD_BUFFER+$000,x
    cmp fat_fsinfo_lead,x
    bne fat_fsinfo_invalid
    lda SD_BUFFER+$1e4,x
    cmp fat_fsinfo_struct,x
    bne fat_fsinfo_invalid
    dex
    bpl fat_directory_free_signature
    lda SD_BUFFER+$1fe
    cmp #$55
    bne fat_fsinfo_invalid
    lda SD_BUFFER+$1ff
    cmp #$aa
    bne fat_fsinfo_invalid
    ldx #3
@range:
    lda SD_BUFFER+$1e8,x
    cmp fat_cluster_max,x
    bcc fat_fsinfo_valid
    bne fat_fsinfo_invalid
    dex
    bpl @range
fat_fsinfo_invalid:
    sec
fat_fsinfo_valid:
    rts

; Ordinary listings report saturated 254-byte blocks.
fat_directory_free_rom:
    jsr fat_read_free_hint
    bcs fat_directory_free_unknown
    ; FAT allocation units are power-of-two sectors (512 bytes each).
    lda SD_BUFFER+$1ea
    ora SD_BUFFER+$1eb
    bne fat_directory_free_unknown
    stz dir_size
    lda SD_BUFFER+$1e8
    sta dir_size+1
    lda SD_BUFFER+$1e9
    sta dir_size+2
    stz dir_size+3
    lda fat_shift
    inc a
    tax
fat_directory_free_shift:
    asl dir_size+1
    rol dir_size+2
    rol dir_size+3
    dex
    bne fat_directory_free_shift
    jsr directory_free_divide
    jsr directory_free_count
    clc
    rts
fat_directory_free_unknown:
    lda #$ff
    sta num_value
    sta num_value+1
    clc
    rts
fat_fsinfo_lead: .byte "RRaA"
fat_fsinfo_struct: .byte "rrAa"

.segment "FAT_CORE"
; Count free clusters in the first FAT when FSInfo has no trusted count.
; The directory iterator has reached EOF, so its FAT cursor is available.
directory_free_kib_rom:
    lda fat_kib_valid
    beq @hint
    lda fat_kib_cached
    sta num_value
    lda fat_kib_cached+1
    sta num_value+1
    clc
    rts
@hint:
    jsr fat_read_free_hint
    bcs directory_scan_free_kib
    ldx #3
@copy:
    lda SD_BUFFER+$1e8,x
    sta dir_size,x
    dex
    bpl @copy
    jmp directory_free_kib_units
directory_scan_free_kib:
    fat_copy fat_table, fat_work
    fat_copy fat_cluster_max, fat_cluster
    ; Last cluster is inclusive. Skip FAT entries 0 and 1.
    sec
    lda fat_cluster
    sbc #1
    sta fat_cluster
    lda fat_cluster+1
    sbc #0
    sta fat_cluster+1
    lda fat_cluster+2
    sbc #0
    sta fat_cluster+2
    lda fat_cluster+3
    sbc #0
    sta fat_cluster+3
    ldx #3
@zero:
    stz dir_size,x
    dex
    bpl @zero
    lda #8
    bra @sector
@next_sector:
    lda #0
@sector:
    sta dir_entry
    lda #>SD_BUFFER
    sta dir_entry+1
    jsr fat_read_lba_rom
    jcs directory_free_kib_return
@entry:
    ldy #3
    lda (dir_entry),y
    and #$0f
    dey
@or_low:
    ora (dir_entry),y
    dey
    bpl @or_low
    cmp #0
    bne @counted
    inc dir_size
    bne @counted
    inc dir_size+1
    bne @counted
    inc dir_size+2
    bne @counted
    inc dir_size+3
@counted:
    sec
    lda fat_cluster
    sbc #1
    sta fat_cluster
    lda fat_cluster+1
    sbc #0
    sta fat_cluster+1
    lda fat_cluster+2
    sbc #0
    sta fat_cluster+2
    lda fat_cluster+3
    sbc #0
    sta fat_cluster+3
    ora fat_cluster+2
    ora fat_cluster+1
    ora fat_cluster
    beq directory_free_kib_units
    clc
    lda dir_entry
    adc #4
    sta dir_entry
    bcc @entry
    inc dir_entry+1
    lda dir_entry+1
    cmp #>SD_BUFFER+2
    bne @entry
    inc fat_work
    bne @next_sector
    inc fat_work+1
    bne @next_sector
    inc fat_work+2
    bne @next_sector
    inc fat_work+3
    jmp @next_sector
directory_free_kib_units:
    ; Convert clusters to 512-byte sectors, then truncate to KiB.
    ldx fat_shift
    beq @half
@shift:
    asl dir_size
    rol dir_size+1
    rol dir_size+2
    rol dir_size+3
    dex
    bne @shift
@half:
    lsr dir_size+3
    ror dir_size+2
    ror dir_size+1
    ror dir_size
    jsr directory_free_count
    lda num_value
    sta fat_kib_cached
    lda num_value+1
    sta fat_kib_cached+1
    inc fat_kib_valid
    clc
directory_free_kib_return:
    rts

.segment "FAT_CORE"
; INITIALIZE remounts the volume while retaining the working directory.
; Command dispatch already checks that no data or sequential write is open.
fat_initialize_command:
    lda load_name_length
    cmp #1
    beq @mount
    cmp #2
    jne fat_cd_error
    ldy #1
    jsr fat_lfn_read_name
    cmp #'0'
    jne fat_cd_error
@mount:
    ldx #3
@save:
    lda fat_cwd,x
    pha
    dex
    bpl @save
    stz fat_enabled
    jsr fat32_mount_rom
    ldx #0
@restore:
    pla
    sta fat_cwd,x
    inx
    cpx #4
    bne @restore
    lda fat_enabled
    beq @failed
    clc
    rts
@failed:
    sec
    rts

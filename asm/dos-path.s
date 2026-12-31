; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "FAT_CORE"
; Only while the device is idle. The command descriptor is copied once,
; independent of both the caller bank and the FAT sector cache.
dm_origin = dn_equal+1
dm_wild = dm_origin+4
dm_end = dm_wild+1
dm_stop = dm_end+1
dm_digits = seq_buffer+392
dm_dir = seq_buffer+413
dm_source = seq_buffer+474
dm_rest = dm_stop+1
dm_unit = dm_rest+1
dm_bad = dm_unit+1
dm_length = dm_bad+1
dm_cursor = seq_buffer+400
dm_ptr = dm_cursor+11
.assert dm_source+4 <= info_delta .and dm_length < dm_source, error, "Command state overlaps free counts"
.assert dm_cursor > sl_matched .and dm_ptr+2 <= dn_entry, error, "Cursor overlap"

; Start both operands at the caller's CWD. Keep only the last component
; in SETNAM. Resolve intermediate directories using the CD implementation.
dm_leaf:
    fat_copy dm_origin, fat_cwd
; Also used by read-only lookups with SETNAM in the caller's RAM bank.
; Keep component length on the stack, outside the sequential buffer.
fat_resolve_leaf:
    lda load_name_length
    beq dm_empty_name
    ldy #0
    jsr fat_lfn_read_name
    cmp #'/'
    bne dm_component
    fat_copy fat_root, fat_cwd
dm_component:
    lda load_name_length
    beq dm_empty_name
    ldy #0
    jsr fat_lfn_read_name
    cmp #':'
    beq @leaf
    bra @check
@scan:
    jsr fat_lfn_read_name
@check:
    cmp #'/'
    beq @split
    iny
    cpy load_name_length
    bne @scan
    clc
    rts
@split:
    cpy #0
    beq @slash
    lda load_name_length
    pha
    sty load_name_length
    jsr fat_cd_component_rom
    pla
    bcs dm_empty_name
    ldy load_name_length
    sta load_name_length
@slash:
    iny
    jsr fat_cd_advance
    bra dm_component
@leaf:
    ; The CMDR-DOS colon delimits the filename after the parsed path.
    iny
    jsr fat_cd_advance
    lda load_name_length
    beq dm_empty_name
    clc
    rts
dm_empty_name:
    sec
    rts

; A comma starts a separate scratch operand. Do not apply an empty mask.
dm_patterns:
    lda load_name_length
    sta dm_end
    ; Check every separator before the first removal.
    ldx dn_split
@check:
    cpx dm_end
    jcs dn_syntax
    lda dn_cmd,x
    cmp #','
    jeq dn_syntax
@part:
    inx
    cpx dm_end
    beq @valid
    lda dn_cmd,x
    cmp #','
    bne @part
    inx
    bra @check
@valid:
    lda #'0'
    ldx #4
@zero:
    sta dm_digits,x
    dex
    bpl @zero
@more:
    sty load_name_pointer
    cpy dm_end
    jcs dn_syntax
@find:
    lda dn_cmd,y
    cmp #','
    beq @split
    iny
    cpy dm_end
    bne @find
@split:
    sty dm_stop
    tya
    sec
    sbc load_name_pointer
    jeq dn_syntax
    sta load_name_length
    jsr dm_leaf
    bcs @next
    stz dm_wild
    ldy #0
@test:
    lda (load_name_pointer),y
    cmp #'?'
    beq @wild
    cmp #'*'
    beq @wild
    iny
    cpy load_name_length
    bne @test
    bra @lookup
@wild:
    inc dm_wild
@lookup:
    jsr dn_lookup
    bcs @error
@next:
    ldy dm_stop
    cpy dm_end
    beq dm_count
    iny
    bra @more
@error:
    rts

dm_count:
    ; Decimal status field, at least two digits.
    ldx #0
@skip:
    cpx #3
    beq @begin
    lda dm_digits,x
    cmp #'0'
    bne @begin
    inx
    bra @skip
@begin:
    ldy #0
@copy:
    lda dm_digits,x
    sta command_buffer,y
    iny
    inx
    cpx #5
    bne @copy
    lda #','
    sta command_buffer,y
    lda #'0'
    sta command_buffer+1,y
    sta command_buffer+2,y
    lda #13
    sta command_buffer+3,y
    tya
    clc
    adc #23
    sta command_buffer+10
    lda #5
    sta command_reply
    clc
    rts

dm_next:
    ldx #4
@digit:
    inc dm_digits,x
    lda dm_digits,x
    cmp #':'
    bcc @resume
    lda #'0'
    sta dm_digits,x
    dex
    bpl @digit
@resume:
dm_next_skip:
    lda dm_wild
    beq dm_count
    ldx #10
@cursor:
    lda dm_cursor,x
    sta fat_cluster,x
    dex
    bpl @cursor
    lda dm_ptr
    sta dir_entry
    lda dm_ptr+1
    sta dir_entry+1
    fat_copy fat_sector, fat_work
    jsr fat_read_lba_rom
    jcs dn_failed
    jsr fat_dir_next_rom
    jcc dn_reset
    lda fat_eoc
    jne dm_count
    jmp dn_failed

; Decode descending long slots in the idle stream buffer. Unsupported
; Unicode or malformed padding excludes the entire name from deletion.
dm_slot:
    lda (dir_entry)
    and #$40
    beq @continued
    stz dm_bad
    stz dm_length
@continued:
    lda dn_order
    cmp #20
    bcs @bad
    ; X = 13 * zero-based slot.
    asl
    adc dn_order
    asl
    asl
    adc dn_order
    tax
    stz dm_unit
@read:
    ldy dm_unit
    lda fat_lfn_offsets,y
    tay
    lda (dir_entry),y
    beq @end
    cmp #32
    bcc @bad
    cmp #127
    bcs @bad
    cpx #255
    beq @bad
    jsr fat_lfn_fold
    sta seq_buffer,x
    iny
    lda (dir_entry),y
    bne @bad
    inx
    inc dm_unit
    lda dm_unit
    cmp #13
    bne @read
    lda dm_length
    bne @done
    stx dm_length
@done:
    rts
@end:
    iny
    lda (dir_entry),y
    bne @bad
    lda dm_length
    bne @bad
    stx dm_length
@padding:
    inc dm_unit
    ldy dm_unit
    cpy #13
    beq @done
    lda fat_lfn_offsets,y
    tay
    lda (dir_entry),y
    iny
    and (dir_entry),y
    cmp #$ff
    beq @padding
@bad:
    lda #1
    sta dm_bad
    rts

dm_match:
    lda dn_index
    beq @short
    lda dn_order
    ora dm_bad
    bne @no
    sta lfn_expected
    inc a
    sta lfn_active
    lda dn_sum
    sta lfn_checksum
    jsr fat_lfn_complete
    bne @no
    bra @begin
@short:
    ldx #0
    ldy #0
@part:
    lda (dir_entry),y
    cmp #' '
    beq @advance
    jsr fat_lfn_fold
    sta seq_buffer,x
    inx
@advance:
    iny
    cpy #8
    bne @test
    lda (dir_entry),y
    cmp #' '
    beq @ready
    lda #'.'
    sta seq_buffer,x
    inx
@test:
    cpy #11
    bne @part
@ready:
    stx dm_length
@begin:
    ldy #0
@compare:
    cpy load_name_length
    beq @end
    lda (load_name_pointer),y
    cmp #'*'
    beq @yes
    cpy dm_length
    beq @no
    cmp #'?'
    beq @next
    cmp #$c1
    bcc :+
    cmp #$db
    bcs @no
    and #$7f
:
    jsr fat_lfn_fold
    cmp seq_buffer,y
    bne @no
@next:
    iny
    bra @compare
@end:
    cpy dm_length
    bne @no
@yes:
    clc
    rts
@no:
    sec
    rts
; Validate the original parent and walk the destination's ancestor chain
; before publishing anything. The root does not contain dot entries.
dm_check_move:
    lda dn_entry+11
    and #$10
    beq dm_valid
    fat_copy dm_dir, fat_cluster
    jsr dm_parent
    bcs dm_reject
    fat_compare fat_cluster, dm_source
    bne dm_reject
    fat_copy fat_cwd, fat_cluster
    stz dm_rest
dm_ancestor:
    fat_compare fat_cluster, dm_dir
    beq dm_reject
    fat_compare fat_cluster, fat_root
    beq dm_valid
    dec dm_rest
    beq dm_reject
    jsr dm_parent
    bcc dm_ancestor
dm_reject:
    sec
    rts
dm_valid:
    clc
    rts

dm_parent:
    jsr fat_start_rom
    bcs dm_reject
    ldx #10
@dot:
    lda SD_BUFFER+32,x
    cmp fat_parent_name,x
    bne dm_reject
    lda SD_BUFFER,x
    cmp dm_dot,x
    bne dm_reject
    dex
    bpl @dot
    lda SD_BUFFER+11
    and SD_BUFFER+43
    and #$10
    beq dm_reject
    lda #32
    sta dir_entry
    lda #>SD_BUFFER
    sta dir_entry+1
    jsr fat_found_entry
    lda fat_cluster
    ora fat_cluster+1
    ora fat_cluster+2
    ora fat_cluster+3
    bne dm_valid
    fat_copy fat_root, fat_cluster
    clc
    rts
dm_dot: .byte ".          "

; The parent link of a child of the FAT32 root uses cluster zero.
dm_reparent:
    lda dn_entry+11
    and #$10
    beq dm_valid
    fat_compare dm_source, fat_cwd
    beq dm_valid
    fat_copy dm_dir, fat_cluster
    jsr fat_start_rom
    bcs dm_parent_error
    fat_copy fat_cwd, fat_cluster
    fat_compare fat_cluster, fat_root
    bne dm_store
    ldx #3
@zero:
    stz fat_cluster,x
    dex
    bpl @zero
dm_store:
    lda fat_cluster
    sta SD_BUFFER+32+26
    lda fat_cluster+1
    sta SD_BUFFER+32+27
    lda fat_cluster+2
    sta SD_BUFFER+32+20
    lda fat_cluster+3
    sta SD_BUFFER+32+21
    fat_copy fat_sector, fat_work
    jsr fat_read_lba_address_rom
    bcs dm_parent_error
    jmp sd_write_wide_rom
dm_parent_error:
    sec
    rts

.segment "DOS_CORE"

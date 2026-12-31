; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Device 8 directory creation/removal and concatenating COPY.
; Bank 8 space after the fixed-entry image. All work runs with RAM bank 0.
.segment "DOS_FILES"
rom_gate df_leaf, dm_leaf, 3
rom_gate df_lookup, dn_lookup, 3
rom_gate df_patterns, dm_patterns, 3
rom_gate df_parent, dm_parent, 3
rom_gate df_start, fat_start_rom, 3
rom_gate df_next, fat_advance_rom, 3
rom_gate df_reload, fat_read_sector, 3
rom_gate df_step, fat_dir_next_rom, 3
rom_gate df_probe, sl_open, 3
rom_gate df_short, short_name_rom, 3
rom_gate df_find, fat_find_rom, 3
rom_gate df_publish, sl_create, 3
rom_gate df_alloc, seq_new_cluster, 2
rom_gate df_flush, seq_flush_rom, 2
rom_gate df_finish, seq_release_output, 2
rom_gate df_abort, seq_abort, 2

; Unused tail of the SAVE staging page, below the command text.
df_origin = save_buffer+$b0
df_target = df_origin+4
df_op = df_target+4
df_end = df_op+1
df_begin = df_op+2
df_equal = df_op+3
df_stop = df_op+4
df_mode = df_op+5
df_reply = df_op+6
df_left = df_reply+1
df_cursor = df_left+4
df_page = df_cursor+9
df_stash = df_page+1
.assert df_origin > mon_saved_ptr+1, error, "Command scratch"
.assert df_stash+(dm_length-dn_op)+1 <= dn_cmd, error, "Command overlap"

df_main:
    lda dn_op
    sta df_op
    lda load_name_length
    sta df_end
    fat_copy fat_cwd, df_origin
    jsr df_parse
    fat_copy df_origin, dm_origin
    clc
    rts

df_invalid:
    lda #8                          ; 33, syntax
    bra df_status
df_form:
    lda #9                          ; 34, missing operand
    bra df_status
df_exists:
    lda #4
    bra df_status
df_io:
    lda #7
df_status:
    sta command_reply
    sec
    rts

df_parse:
    ldy #1
    lda df_op
    cmp #'F'
    jeq lock_parse
    cmp #'L'
    jeq lock_parse
    cmp #'C'
    beq @copy
    lda dn_cmd,y
    and #$5f
    cmp #'D'
    beq :+
    lda #10                         ; 31, unsupported command
    bra df_status
:
    iny
    bra @drive
@copy:
    lda dn_cmd,y
    and #$5f
    cmp #'O'
    bne @drive
    lda df_end
    cmp #5
    bcc df_form
    lda dn_cmd+2
    and #$5f
    cmp #'P'
    bne df_invalid
    lda dn_cmd+3
    and #$5f
    cmp #'Y'
    bne df_invalid
    ldy #4
@drive:
    lda dn_cmd,y
    cmp #'0'
    bne :+
    iny
:
    cpy df_end
    bcs df_form
    lda dn_cmd,y
    cmp #':'
    bne df_invalid
    iny
    cpy df_end
    bcs df_form
    sty df_begin
    sty dn_split
    lda df_op
    cmp #'R'
    bne @destination
    lda #'D'
    sta dn_op
    jmp df_patterns
@destination:
    cmp #'M'
    beq @md
@equal:
    cpy df_end
    jcs df_form
    lda dn_cmd,y
    cmp #'='
    beq @have
    iny
    bra @equal
@md:
    ldy df_end
@have:
    sty df_equal
    jsr df_resolve
    bcs df_return
    fat_copy fat_cwd, df_target
    stz seq_publish_attempted
    stz seq_sectors_left
    stz df_reply
    ldx #3
@clear:
    stz seq_length,x
    stz seq_first,x
    stz seq_tail,x
    stz info_pending,x
    dex
    bpl @clear
    lda df_op
    cmp #'M'
    bne @copy_files
    jsr df_make
    bra @finish
@copy_files:
    jsr df_copy
@finish:
    bcs df_cancel
    ; The data sector reused the lookup workspace. Rebuild the visible
    ; name and verify the destination again before publishing the entry.
    jsr df_resolve
    bcs df_cancel
    jsr df_install
    bcs df_cancel
    lda df_reply
    sta command_reply
    clc
df_return:
    rts
df_cancel:
    jsr df_abort
    jmp df_io

df_resolve:
    fat_copy df_origin, dm_origin
    lda df_begin
    sta load_name_pointer
    sec
    lda df_equal
    sbc df_begin
    jeq df_form
    sta load_name_length
    jsr df_leaf
    jcs df_invalid
    stz save_error_code
    stz seq_replace
    jsr df_probe
    bcc @alias
    lda save_error_code
    jne df_exists
    jmp df_invalid
@alias:
    lda #2
    sta df_mode
    jsr df_short
    bcs @ok
    inc df_mode
    stz fat_want_dir
    jsr df_find
    jcc df_exists
    lda #$10
    sta fat_want_dir
    jsr df_find
    jcc df_exists
@ok:
    clc
    rts

df_install:
    ; Reuse rename's metadata-preserving publication path.
    ldx #31
    lda #0
@clear:
    sta dn_entry,x
    dex
    bpl @clear
    lda #$21
    sta dn_entry+24
    lda #$20
    sta dn_entry+11
    lda df_op
    cmp #'M'
    bne :+
    lda #$10
    sta dn_entry+11
:
    lda seq_first
    sta dn_entry+26
    lda seq_first+1
    sta dn_entry+27
    lda seq_first+2
    sta dn_entry+20
    lda seq_first+3
    sta dn_entry+21
    fat_copy seq_length, dn_entry+28
    lda df_mode
    sta sl_commit
    stz sl_grows
    jsr df_publish
    bcs @return
    ldx #3
@none:
    stz seq_entry_cluster,x
    dex
    bpl @none
    jsr df_finish
@return:
    rts

df_zero:
    ldx #0
    txa
@byte:
    sta seq_buffer,x
    sta seq_buffer+256,x
    inx
    bne @byte
    rts

df_make:
    jsr df_alloc
    jcs df_error
    jsr df_zero
    ldx #10
@names:
    lda #' '
    sta seq_buffer,x
    sta seq_buffer+32,x
    dex
    bpl @names
    lda #'.'
    sta seq_buffer
    sta seq_buffer+32
    sta seq_buffer+33
    lda #$10
    sta seq_buffer+11
    sta seq_buffer+43
    lda #$21
    sta seq_buffer+24
    sta seq_buffer+56
    lda seq_first
    sta seq_buffer+26
    lda seq_first+1
    sta seq_buffer+27
    lda seq_first+2
    sta seq_buffer+20
    lda seq_first+3
    sta seq_buffer+21
    fat_compare df_target, fat_root
    beq df_write_dir
    lda df_target
    sta seq_buffer+58
    lda df_target+1
    sta seq_buffer+59
    lda df_target+2
    sta seq_buffer+52
    lda df_target+3
    sta seq_buffer+53
df_write_dir:
    jsr df_flush
    bcs @done
    lda seq_sectors_left
    beq @done
    jsr df_zero
    bra df_write_dir
@done:
    rts

; Validate the dot pair and require every later slot to be deleted or
; beyond the end marker. Even orphaned live VFAT slots block removal.
df_empty:
    ; RD uses the first matching directory per mask. Scratch continues
    ; to scan all matching regular files.
    stz dm_wild
    fat_compare seq_entry_cluster, fat_root
    jeq df_not_empty
    jsr df_parent
    jcs df_not_empty
    fat_compare fat_cluster, fat_cwd
    bne df_not_empty
    fat_copy seq_entry_cluster, fat_cluster
    jsr df_start
    bcs df_not_empty
    lda SD_BUFFER+26
    cmp seq_entry_cluster
    bne df_not_empty
    lda SD_BUFFER+27
    cmp seq_entry_cluster+1
    bne df_not_empty
    lda SD_BUFFER+20
    cmp seq_entry_cluster+2
    bne df_not_empty
    lda SD_BUFFER+21
    and #$0f
    cmp seq_entry_cluster+3
    bne df_not_empty
    lda #32
    sta dir_entry
    lda #>SD_BUFFER
    sta dir_entry+1
@scan:
    jsr df_step
    bcs @end
    lda (dir_entry)
    beq @ok
    cmp #$e5
    beq @scan
    bra df_not_empty
@end:
    lda fat_eoc
    beq df_not_empty
@ok:
    ; Never leave a dangling working-directory cluster.
    fat_compare seq_entry_cluster, df_origin
    bne df_allowed
    fat_copy fat_cwd, df_origin
df_allowed:
    clc
    rts
df_not_empty:
    sec
    rts

; Append comma-delimited sources without padding between files.
df_copy:
    jsr df_zero
    ; R49 creates an empty result and reports 34 for empty operands.
    ldy df_equal
@separator:
    iny
    cpy df_end
    bcs @invalid
    lda dn_cmd,y
    cmp #','
    beq @invalid
@token:
    iny
    cpy df_end
    beq @ready
    lda dn_cmd,y
    cmp #','
    beq @separator
    bra @token
@invalid:
    lda #9
    sta df_reply
    clc
    rts
@ready:
    ldy df_equal
@more:
    iny
    cpy df_end
    bcs @missing
    lda dn_cmd,y
    cmp #'0'
    bne @begin
    iny
    cpy df_end
    beq :+
    lda dn_cmd,y
    cmp #':'
    beq @more
:
    dey
@begin:
    sty load_name_pointer
@scan:
    cpy df_end
    beq @part
    lda dn_cmd,y
    cmp #','
    beq @part
    iny
    bra @scan
@part:
    sty df_stop
    tya
    sec
    sbc load_name_pointer
    beq @missing
    sta load_name_length
    jsr df_input
    bcs @missing
    jsr df_stream
    bcs @error
    ldy df_stop
    cpy df_end
    bne @more
    bra @finish
@missing:
    ; R49 retains the completed prefix if a named source is absent.
    lda command_reply
    cmp #7
    beq @error
    lda #6
    sta df_reply
@finish:
    lda seq_length+1
    and #1
    ora seq_length
    beq @ok
    jmp df_flush
@ok:
    clc
    rts
@error:
    sec
    rts

; Protect the partial output while the wildcard scanner borrows the first
; page and the lookup state. The retained long-name area is idle because
; publication recreates the name from the independent command copy.
df_input:
    ldx #dm_length-dn_op
@stash:
    lda dn_op,x
    sta df_stash,x
    dex
    bpl @stash
    ldx #0
@save:
    lda seq_buffer,x
    cpx #sl_cut
    bcs @tail
    sta sl_base,x
    bra @step
@tail:
    sta sl_tail-sl_cut,x
@step:
    inx
    bne @save
    jsr df_source
    php
    ldx #0
@restore:
    cpx #sl_cut
    bcs @last
    lda sl_base,x
    bra @put
@last:
    lda sl_tail-sl_cut,x
@put:
    sta seq_buffer,x
    inx
    bne @restore
    ldx #dm_length-dn_op
@state:
    lda df_stash,x
    sta dn_op,x
    dex
    bpl @state
    plp
    rts

df_source:
    fat_copy df_origin, dm_origin
    jsr df_leaf
    bcs @bad
    lda #'C'
    sta dn_op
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
    jsr df_lookup
    bcs df_pending
    ldy #28
    ldx #0
@size:
    lda (dir_entry),y
    sta df_left,x
    iny
    inx
    cpx #4
    bne @size
    clc
    rts
@bad:
    sec
    rts

; R49 can read its new, still empty destination. Keep publication deferred
; and consider it only after a genuine miss, after all real wildcard hits.
df_pending:
    lda command_reply
    cmp #3
    bne @no
    ldx #3
@parent:
    lda fat_cwd,x
    cmp df_target,x
    bne @no
    dex
    bpl @parent
    ; Find just the target leaf in the original command.
    ldx df_equal
@leaf:
    cpx df_begin
    beq @start
    lda dn_cmd-1,x
    cmp #'/'
    beq @start
    dex
    bra @leaf
@start:
    ldy #0
@match:
    cpy load_name_length
    beq @end
    lda (load_name_pointer),y
    cmp #'*'
    beq @empty
    cpx df_equal
    beq @no
    cmp #'?'
    beq @next
    jsr df_fold
    sta df_left
    lda dn_cmd,x
    jsr df_fold
    cmp df_left
    bne @no
@next:
    inx
    iny
    bra @match
@end:
    cpx df_equal
    bne @no
@empty:
    ldx #3
@clear:
    stz df_left,x
    dex
    bpl @clear
    stz command_reply
    clc
    rts
@no:
    sec
    rts

df_fold:
    cmp #$c1
    bcc @ascii
    cmp #$db
    bcs @done
    and #$7f
@ascii:
    cmp #'a'
    bcc @done
    cmp #'z'+1
    bcs @done
    and #$df
@done:
    rts

df_stream:
    lda df_left
    ora df_left+1
    ora df_left+2
    ora df_left+3
    jeq df_ok
    jsr df_start
    jcs df_error
df_sector:
    stz df_page
    ldy #0
df_byte:
    ; A full output sector can fall in the middle of an input sector.
    ; Drain and reread the remainder without disturbing the input chain.
    lda df_page
    bne @high
    lda SD_BUFFER,y
    bra @send
@high:
    lda SD_BUFFER+256,y
@send:
    ldx seq_length
    pha
    lda seq_length+1
    and #1
    bne @upper
    pla
    sta seq_buffer,x
    bra @advance
@upper:
    pla
    sta seq_buffer+256,x
@advance:
    inc seq_length
    bne @dec
    inc seq_length+1
    bne @dec
    inc seq_length+2
    bne @dec
    inc seq_length+3
    jeq df_error
@dec:
    lda df_left
    bne @low
    lda df_left+1
    bne @middle
    lda df_left+2
    bne @top
    dec df_left+3
@top:
    dec df_left+2
@middle:
    dec df_left+1
@low:
    dec df_left
    iny
    bne @check
    inc df_page
@check:
    lda seq_length+1
    and #1
    ora seq_length
    bne @remaining
    phy
    jsr df_drain
    ply
    bcs df_error
@remaining:
    lda df_left
    ora df_left+1
    ora df_left+2
    ora df_left+3
    beq df_ok
    lda df_page
    cmp #2
    jcc df_byte
    jsr df_next
    jcc df_sector
df_error:
    sec
    rts
df_ok:
    clc
    rts

df_drain:
    ldx #8
@save:
    lda fat_cluster,x
    sta df_cursor,x
    dex
    bpl @save
    jsr df_flush
    bcs df_error
    jsr df_zero
    ldx #8
@restore:
    lda df_cursor,x
    sta fat_cluster,x
    dex
    bpl @restore
    lda df_page
    cmp #2
    bcs df_ok
    jmp df_reload
.segment "DOS_CORE"

; File attribute commands use the first match of the first operand.
.segment "DOS_FILES"
lock_parse:
    cmp #'L'
    beq @drive
    lda df_end
    cmp #5
    bcc @syntax
    lda dn_cmd+1
    cmp #'-'
    bne @syntax
    lda dn_cmd+2
    and #$5f
    cmp #'L'
    beq :+
    cmp #'U'
    bne @syntax
:
    ldy #3
@drive:
    lda dn_cmd,y
    cmp #'0'
    bne :+
    iny
    cpy df_end
    bcs @syntax
:
    lda dn_cmd,y
    cmp #':'
    bne @syntax
    iny
    sty load_name_pointer
@scan:
    cpy df_end
    beq @ready
    lda dn_cmd,y
    cmp #','
    beq @ready
    iny
    bra @scan
@ready:
    tya
    sec
    sbc load_name_pointer
    beq @syntax
    sta load_name_length
    jsr df_leaf
    bcs @missing
    lda #'L'
    sta dn_op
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
    jmp df_lookup
@wild:
    inc dm_wild
    jmp df_lookup
@missing:
    lda #3
    jmp df_status
@syntax:
    lda #10
    jmp df_status

.segment "FAT_CORE"
lock_update:
    ldy #11
    lda df_op
    cmp #'L'
    beq @toggle
    lda (dir_entry),y
    ; F-L and F-U clear archive. L toggles only bit zero.
    and #$de
    ldx dn_cmd+2
    cpx #'L'
    beq @set
    cpx #'l'
    bne @store
@set:
    ora #1
    bra @store
@toggle:
    lda (dir_entry),y
    eor #1
@store:
    sta (dir_entry),y
    jsr sd_write_wide_rom
    jcs dn_failed
    rts

; A $=C directory stream emits one ancestor per refill. Use the unused
; filter storage and leave the caller's actual directory unchanged.
.segment "DOS_CORE"
rom_gate cwd_console, directory_load_build, 0
cwd_child = dir_pattern
cwd_depth = cwd_child+4
cwd_saved = cwd_depth+1
.segment "DOS_FILES"
rom_gate cwd_first, fat_dir_first_rom, 3
rom_gate cwd_slot, directory_lfn_collect_rom, 3
rom_gate cwd_long, directory_lfn_emit_rom, 3
rom_gate cwd_begin, directory_begin_line_rom, 3
rom_gate cwd_end, directory_end_line_ext_rom, 3
rom_gate cwd_put, directory_append_ext_rom, 3
cwd_next_rom:
    lda dir_advance
    bne :+
    fat_copy fat_cwd, cwd_child
    stz cwd_depth
:
    inc cwd_depth
    jeq df_error
    stz num_value
    stz num_value+1
    jsr cwd_begin
    ldx #3
    lda #' '
cwd_indent:
    jsr cwd_put
    dex
    bne cwd_indent
    lda #34
    jsr cwd_put
    lda #1
    sta dir_advance
    fat_compare cwd_child, fat_root
    bne cwd_up
    inc dir_advance
    lda #'/'
    jsr cwd_put
    jmp cwd_finish
cwd_up:
    fat_copy cwd_child, fat_cluster
    jsr df_parent
    jcs df_error
    fat_copy fat_cwd, cwd_saved
    fat_copy fat_cluster, fat_cwd
    jsr cwd_first
    php
    fat_copy fat_cwd, cwd_parent
    fat_copy cwd_saved, fat_cwd
    plp
    jcs df_error
    stz dir_lfn_valid
cwd_scan:
    lda (dir_entry)
    jeq df_error
    cmp #$e5
    beq cwd_skip
    cmp #'.'
    beq cwd_skip
    ldy #11
    lda (dir_entry),y
    cmp #$0f
    bne cwd_short
    jsr cwd_slot
    bra cwd_advance
cwd_short:
    and #$18
    cmp #$10
    bne cwd_skip
    ldx #3
cwd_cluster:
    ldy cwd_offset,x
    lda (dir_entry),y
    cmp cwd_child,x
    bne cwd_skip
    dex
    bpl cwd_cluster
    ; Parent cluster is saved separately from a multi-cluster scan.
    fat_copy cwd_parent, cwd_child
    jsr cwd_long
    bcc cwd_finish
    ldy #0
cwd_alias:
    lda (dir_entry),y
    cmp #' '
    beq cwd_ext
    jsr cwd_put
    iny
    cpy #8
    bne cwd_alias
cwd_ext:
    ldy #8
    lda (dir_entry),y
    cmp #' '
    beq cwd_finish
    lda #'.'
    jsr cwd_put
cwd_more:
    lda (dir_entry),y
    cmp #' '
    beq cwd_finish
    jsr cwd_put
    iny
    cpy #11
    bne cwd_more
    bra cwd_finish
cwd_skip:
    stz dir_lfn_valid
cwd_advance:
    jsr df_step
    jcc cwd_scan
    jmp df_error
cwd_finish:
    lda #34
    jsr cwd_put
    lda #' '
cwd_pad:
    jsr cwd_put
    ldx dir_end
    cpx #26
    bcc cwd_pad
    ldx #0
cwd_type:
    lda cwd_dir,x
    jsr cwd_put
    inx
    cpx #4
    bne cwd_type
    jmp cwd_end
cwd_offset: .byte 26,27,20,21
cwd_dir: .byte "DIR "
cwd_parent = cwd_saved+4
.segment "DOS_CORE"

; Borrow the long-writer's retained name area for the original short
; entry and its position. Existing data stays in place. New clusters
; are detached until CLOSE, so seq_abort only frees the new allocation.
rom_gate append_open, ap_open, 8
rom_gate append_close, ap_close, 8
ap_record = sl_base
ap_sector = ap_record+32
ap_ptr = ap_sector+4
ap_tail = ap_ptr+2
.assert ap_tail+4 < dir_buffer, error, "Append record overlap"
.segment "DOS_FILES"
rom_gate ap_name, load_name_byte_rom, 12
rom_gate ap_follow, fat_follow_rom, 3
rom_gate ap_read, fat_read_lba_rom, 3
rom_gate ap_write, sd_write_wide_rom, 3
rom_gate ap_link, seq_write_entry, 2
ap_open:
    stz command_reply
    stz position_reply
    stz seq_publish_attempted
    lda load_name_bank
    pha
    lda load_name_pointer
    pha
    lda load_name_pointer+1
    pha
    lda load_name_length
    pha
    ldy #0
ap_copy:
    jsr ap_name
    sta dn_cmd,y
    iny
    cpy load_name_length
    bne ap_copy
    stz load_name_bank
    stz load_name_pointer
    lda #>dn_cmd
    sta load_name_pointer+1
    fat_copy fat_cwd, dm_origin
    jsr ap_find
    fat_copy dm_origin, fat_cwd
    pla
    sta load_name_length
    pla
    sta load_name_pointer+1
    pla
    sta load_name_pointer
    pla
    sta load_name_bank
    lda command_reply
    beq ap_start
    cmp #3
    jne df_error
    ; Keep a missing-file channel closable without creating a file.
    inc seq_replace
    clc
    rts
ap_find:
    lda load_name_length
    cmp #3
    bcc ap_leaf
    lda dn_cmd
    cmp #'0'
    bne ap_leaf
    lda dn_cmd+1
    cmp #':'
    bne ap_leaf
    lda #2
    sta load_name_pointer
    dec load_name_length
    dec load_name_length
ap_leaf:
    jsr df_leaf
    bcc ap_lookup
    lda #3
    sta command_reply
    rts
ap_lookup:
    lda #'C'
    sta dn_op
    stz dm_wild
    jmp df_lookup

ap_start:
    fat_copy fat_sector, ap_sector
    lda dir_entry
    sta ap_ptr
    lda dir_entry+1
    sta ap_ptr+1
    ldy #31
ap_save:
    lda (dir_entry),y
    sta ap_record,y
    dey
    bpl ap_save
    fat_copy ap_record+28, seq_length
    fat_copy seq_length, df_left
    fat_copy fat_cluster, ap_tail
    lda fat_cluster
    ora fat_cluster+1
    ora fat_cluster+2
    ora fat_cluster+3
    bne ap_seek
    lda seq_length
    ora seq_length+1
    ora seq_length+2
    ora seq_length+3
    jne df_error
    jmp df_zero
ap_seek:
    jsr df_start
    jcs df_error
    ; Count whole sectors before the last byte. Check for early EOC.
ap_loop:
    lda df_left+3
    ora df_left+2
    bne ap_step
    lda df_left+1
    cmp #2
    bcc ap_here
    bne ap_step
    lda df_left
    beq ap_here
ap_step:
    sec
    lda df_left+1
    sbc #2
    sta df_left+1
    bcs :+
    lda df_left+2
    bne ap_dec
    dec df_left+3
ap_dec:
    dec df_left+2
:
    jsr df_next
    jcs df_error
    bra ap_loop
ap_here:
    fat_copy fat_cluster, ap_tail
    fat_copy fat_sector, seq_lba
    sec
    lda fat_spc
    sbc fat_offset
    sta seq_sectors_left
    lda df_left+1
    cmp #2
    bne ap_partial
    dec seq_sectors_left
    inc seq_lba
    bne ap_check
    inc seq_lba+1
    bne ap_check
    inc seq_lba+2
    bne ap_check
    inc seq_lba+3
    bra ap_check
ap_partial:
    ldx #0
ap_copy_sector:
    lda SD_BUFFER,x
    sta seq_buffer,x
    lda SD_BUFFER+256,x
    sta seq_buffer+256,x
    inx
    bne ap_copy_sector
ap_check:
    jsr ap_follow
    lda fat_eoc
    jeq df_error
    clc
    rts

ap_verify:
    fat_copy ap_sector, fat_work
    jsr ap_read
    jcs df_error
    lda ap_ptr
    sta dir_entry
    lda ap_ptr+1
    sta dir_entry+1
    ldy #31
ap_compare:
    lda (dir_entry),y
    cmp ap_record,y
    jne df_error
    dey
    bpl ap_compare
    clc
    rts
ap_close:
    jsr ap_verify
    jcs df_abort
    lda seq_first
    ora seq_first+1
    ora seq_first+2
    ora seq_first+3
    beq ap_size
    lda ap_tail
    ora ap_tail+1
    ora ap_tail+2
    ora ap_tail+3
    beq ap_first
    fat_copy ap_tail, seq_entry_cluster
    fat_copy seq_first, seq_entry_value
    inc seq_publish_attempted
    jsr ap_link
    jcs df_error
    jsr ap_verify
    jcs df_error
    bra ap_size
ap_first:
    ldx #3
ap_cluster:
    ldy ap_offsets,x
    lda seq_first,x
    sta (dir_entry),y
    dex
    bpl ap_cluster
ap_size:
    ldy #28
    ldx #0
ap_bytes:
    lda seq_length,x
    sta (dir_entry),y
    stz seq_entry_cluster,x
    iny
    inx
    cpx #4
    bne ap_bytes
    inc seq_publish_attempted
    jsr ap_write
    jcs df_error
    jmp df_finish
ap_offsets: .byte 26,27,20,21
.segment "DOS_CORE"

rom_gate dos_candidate, basic_get_candidate, 0
dos_next_record:
    jsr file_call_basic_follow_record
    jsr file_call_basic_record_present
    bne :+
    clc
    rts
:
    jmp dos_candidate

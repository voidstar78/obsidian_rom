; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

; Records are compact in ascending line order: absolute next pointer,
; line number, NUL-terminated X16 token stream.
; Interpreter overlays above this boundary remain reserved.
basic_program_start = $0801
basic_program_top = disk_ram_limit
basic_program_origin = $bfe9
basic_program_end = $bfe0      ; address of the zero link
basic_record = $b7
basic_move_source = $b9
basic_move_target = $bb
basic_record_text = $bd
basic_record_size = $bfe2
basic_tail = $bfe3
basic_new_end = $bfe5
basic_record_index = $b4af

; OLD preserves only the erased link and endpoint of a NEW command.
old_link = $bfeb
old_end = old_link+2
.assert old_end+2 <= line_cache_record_hi, error, "OLD overlaps cache"
.segment "DIRECT_EXTRA"
remember_new:
    lda basic_program_origin
    dec
    bne @skip
    lda basic_program_origin+1
    cmp #>basic_program_start
    bne @skip
    jmp remember_link
@skip:
    jmp basic_clear_program
.segment "DIRECT_EXTRA"
remember_link:
    jsr invalidate_line_index
    ldy #1
@save:
    lda basic_program_start,y
    sta old_link,y
    lda basic_program_end,y
    sta old_end,y
    dey
    bpl @save
    jmp clear_program_body
rom_gate old_direct, old_restore_rom, 2
.segment "DOS_CORE"
rom_gate old_invalidate, invalidate_line_index, 0
rom_gate old_clear_vars, num_clear_variables, 0
old_restore_rom:
    phx
    lda basic_line+1,x
    cmp #'L'
    bne @miss
    lda basic_line+2,x
    cmp #'D'
    bne @miss
    inx
    inx
    inx
    jsr file_call_basic_spaces
    lda basic_line,x
    bne @miss
    plx
    lda old_end+1
    beq @done
    lda basic_program_start
    ora basic_program_start+1
    bne @done
    jsr old_invalidate
    ldy #1
@restore:
    lda old_link,y
    sta basic_program_start,y
    lda old_end,y
    sta basic_program_end,y
    dey
    bpl @restore
    stz old_end+1
    jsr file_call_data_reset
    jsr old_clear_vars
@done:
    clc
    rts
@miss:
    plx
    sec
    rts

.segment "DIRECT_EXTRA"
basic_clear_program:
    stz old_end+1
    jsr invalidate_line_index
clear_program_body:
    stz continue_valid
    stz basic_program_start
    stz basic_program_start+1
    lda #<basic_program_start
    sta basic_program_end
    sta basic_program_origin
    lda #>basic_program_start
    sta basic_program_end+1
    sta basic_program_origin+1
    jsr data_reset
    jmp num_clear_variables

.segment "CODE"
basic_first_record:
    lda basic_program_origin
    sta basic_record
    lda basic_program_origin+1
    sta basic_record+1
    rts

; Find the first line >= basic_number. On a miss the record points to
; the sentinel. Preserve X. Y is the low byte of the ordinal for REN.
basic_seek:
    jsr basic_first_record
basic_seek_from_record:
    stz basic_record_index
@line:
    jsr basic_record_present
    beq @missing
    ldy #3
    lda (basic_record),y
    cmp basic_number+1
    bcc @next
    bne @found
    dey
    lda (basic_record),y
    cmp basic_number
    bcs @found
@next:
    inc basic_record_index
    jsr basic_follow_record
    bra @line
@found:
    jsr basic_get_candidate
    ldy basic_record_index
    sec
    rts
@missing:
    ldy basic_record_index
    clc
    rts

basic_get_candidate:
    ldy #2
    lda (basic_record),y
    sta basic_candidate
    iny
    lda (basic_record),y
    sta basic_candidate+1
    sec
    rts

basic_record_present:
    ldy #1
    lda (basic_record),y
    ora (basic_record)
    rts

basic_follow_record:
    ldy #1
    lda (basic_record),y
    pha
    lda (basic_record)
    sta basic_record
    pla
    sta basic_record+1
    rts

.macro record_body_address
    clc
    lda basic_record
    adc #4
    sta basic_pointer
    lda basic_record+1
    adc #0
    sta basic_pointer+1
.endmacro

basic_record_body:
    record_body_address
    rts

basic_numbered_line:
    stz old_end+1
    stz fn_head
    stz fn_head+1
    stz continue_valid
    jsr basic_read_number
    bcs @done
    lda basic_number+1
    cmp #250
    bcs @done
    jsr basic_spaces
    txa
    clc
    adc #<basic_line
    sta basic_record_text
    lda #>basic_line
    adc #0
    sta basic_record_text+1
    jsr basic_seek
    bcc @insert
    lda basic_candidate
    cmp basic_number
    bne @insert
    lda basic_candidate+1
    cmp basic_number+1
    bne @insert
    jsr basic_existing_tail
    bra @size
@insert:
    jsr basic_insertion_tail
    lda (basic_record_text)
    beq @noop
@size:
    ldx #0
    lda (basic_record_text)
    beq @store
    jsr crunch_edit_body
@store:
    jmp basic_splice
@noop:
    clc
@done:
    rts

basic_insertion_tail:
    lda basic_record
    sta basic_tail
    lda basic_record+1
    sta basic_tail+1
    rts

basic_existing_tail:
    ldy #1
    lda (basic_record),y
    sta basic_tail+1
    lda (basic_record)
    sta basic_tail
    rts

; X = new record bytes (including metadata and NUL), or zero to delete.
; The caller chooses the suffix via basic_tail and supplies the new body.
; Check the exclusive byte ceiling before modifying the existing program.
.segment "BASIC_CORE"
basic_splice_rom:
    lda #$ff
    sta line_index_count
    stx basic_record_size
    txa
    clc
    adc basic_record
    sta basic_move_target
    lda basic_record+1
    adc #0
    sta basic_move_target+1
    sec
    lda basic_move_target
    sbc basic_tail
    sta basic_new_end
    lda basic_move_target+1
    sbc basic_tail+1
    sta basic_new_end+1
    clc
    lda basic_new_end
    adc basic_program_end
    sta basic_new_end
    lda basic_new_end+1
    adc basic_program_end+1
    sta basic_new_end+1
    cmp basic_end_cap+1
    bcc :+
    bne @full
    lda basic_new_end
    cmp basic_end_cap
    bcs @full
:
@move:
    lda basic_move_target+1
    cmp basic_tail+1
    bcc @shrink
    bne @grow
    lda basic_move_target
    cmp basic_tail
    bcc @shrink
    beq @write
@grow:
    ; Start at the old sentinel, excluding its two zero bytes.
    lda basic_program_end
    sta basic_move_source
    lda basic_program_end+1
    sta basic_move_source+1
    lda basic_new_end
    sta basic_move_target
    lda basic_new_end+1
    sta basic_move_target+1
@backward:
    lda basic_move_source
    cmp basic_tail
    bne :+
    lda basic_move_source+1
    cmp basic_tail+1
    beq @write
:
    lda basic_move_source
    bne :+
    dec basic_move_source+1
:
    dec basic_move_source
    lda basic_move_target
    bne :+
    dec basic_move_target+1
:
    dec basic_move_target
    lda (basic_move_source)
    sta (basic_move_target)
    bra @backward
@shrink:
    lda basic_tail
    sta basic_move_source
    lda basic_tail+1
    sta basic_move_source+1
@forward:
    lda basic_move_source
    cmp basic_program_end
    bne :+
    lda basic_move_source+1
    cmp basic_program_end+1
    beq @write
:
    lda (basic_move_source)
    sta (basic_move_target)
    inc basic_move_source
    bne :+
    inc basic_move_source+1
:
    inc basic_move_target
    bne @forward
    inc basic_move_target+1
    bra @forward
@full:
    sec
    rts
@write:
    lda basic_new_end
    sta basic_program_end
    sta basic_move_target
    lda basic_new_end+1
    sta basic_program_end+1
    sta basic_move_target+1
    lda #0
    sta (basic_move_target)
    ldy #1
    sta (basic_move_target),y
    lda basic_record_size
    beq basic_relink
    ldy #2
    lda basic_number
    sta (basic_record),y
    iny
    lda basic_number+1
    sta (basic_record),y
    record_body_address
    ldy #0
@body:
    lda (basic_record_text),y
    sta (basic_pointer),y
    beq basic_relink
    iny
    bra @body

; Recompute links only in the changed suffix by scanning each text body.
basic_relink:
    lda basic_record
    cmp basic_program_end
    bne @line
    lda basic_record+1
    cmp basic_program_end+1
    beq @done
@line:
    record_body_address
    ldy #0
@next:
    lda (basic_pointer),y
    beq @link
    iny
    bne @next
    sec
    rts
@link:
    tya
    sec
    adc basic_pointer
    tax
    lda basic_pointer+1
    adc #0
    ldy #1
    sta (basic_record),y
    pha
    txa
    sta (basic_record)
    sta basic_record
    pla
    sta basic_record+1
    bra basic_relink
@done:
    clc
    rts

.segment "CODE"

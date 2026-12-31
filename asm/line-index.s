; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
; These bytes are in system RAM bank 0, past the packed FOR/CONT frames.
line_index_count = $bcf5
run_next_record = $bcf6
run_sequential = $bcf8

; The directory is transient. SAVE can use the same system page after
; invalidation. READ's legacy statement copy uses a different page.
line_index = $bb00
line_index_capacity = 48

; Exact branch targets in bank 0, between wide and transcendental scratch.
line_cache_number = $bf50
line_cache_number_hi = $bf60
line_cache_record = $bf70
line_cache_record_hi = $bff0
line_search_low = $bfe7
line_search_high = $bfe8

.macro line_cache_slot
    lda basic_number
    lsr a
    lsr a
    lsr a
    eor basic_number
    eor basic_number+1
    and #15
    tax
.endmacro

invalidate_line_index:
    lda #$ff
    sta line_index_count
    rts

runtime_seek:
    lda run_sequential
    beq indexed_seek
    stz run_sequential
    bit line_index_count
    bmi indexed_seek
    lda run_next_record
    sta basic_record
    lda run_next_record+1
    sta basic_record+1
    jsr basic_record_present
    beq @missing
    jmp basic_get_candidate
@missing:
    clc
    rts
indexed_seek:
    bit line_index_count
    bmi @slow
    line_cache_slot
    lda line_cache_number,x
    cmp basic_number
    bne @slow
    lda line_cache_number_hi,x
    cmp basic_number+1
    bne @slow
    lda line_cache_record_hi,x
    beq @slow
    sta basic_record+1
    lda line_cache_record,x
    sta basic_record
    jmp basic_get_candidate
@slow:
    jmp runtime_slow_seek

.segment "BANNEX"
runtime_slow_seek_rom:
    bit line_index_count
    bpl @search
    jsr line_index_build
@search:
    stz line_search_low
    lda line_index_count
    sta line_search_high
@sample:
    lda line_search_low
    cmp line_search_high
    bcs @nearest
    clc
    adc line_search_high
    lsr a
    tax
    lda line_index+line_index_capacity*1,x
    cmp basic_number+1
    bcc @advance
    bne @reduce
    lda line_index,x
    cmp basic_number
    bcc @advance
    beq @found
@reduce:
    stx line_search_high
    bra @sample
@advance:
    inx
    stx line_search_low
    bra @sample
@nearest:
    ldx line_search_low
    dex
    bmi @first
@found:
    lda line_index+line_index_capacity*2,x
    sta basic_record
    lda line_index+line_index_capacity*3,x
    sta basic_record+1
    jsr line_seek_sample_gate
    bra @cache
@first:
    jsr line_seek_first_gate
@cache:
    bcc @done
    lda basic_candidate
    cmp basic_number
    bne @found_record
    lda basic_candidate+1
    cmp basic_number+1
    bne @found_record
    line_cache_slot
    lda basic_candidate
    sta line_cache_number,x
    lda basic_candidate+1
    sta line_cache_number_hi,x
    lda basic_record
    sta line_cache_record,x
    lda basic_record+1
    sta line_cache_record_hi,x
@found_record:
    sec
@done:
    rts

line_index_build:
    ldx #15
@clear:
    stz line_cache_record_hi,x
    dex
    bpl @clear
    lda basic_program_origin
    sta basic_record
    lda basic_program_origin+1
    sta basic_record+1
    lda #1
    sta line_search_low
    ldx #0
@entry:
    jsr index_record_present
    beq @done
    cpx #line_index_capacity
    bne @store
    ; The next record is at an even sample ordinal. Retain the even
    ; entries, then continue at this record using twice the stride.
    jsr line_index_compact
@store:
    ldy #2
    lda (basic_record),y
    sta line_index,x
    iny
    lda (basic_record),y
    sta line_index+line_index_capacity*1,x
    lda basic_record
    sta line_index+line_index_capacity*2,x
    lda basic_record+1
    sta line_index+line_index_capacity*3,x
    inx
    ; A byte stride of zero represents 256. The minimum record is
    ; five bytes, so LoRAM cannot hold 48*256 records.
    ldy line_search_low
@skip:
    phy
    ldy #1
    lda (basic_record),y
    pha
    lda (basic_record)
    sta basic_record
    pla
    sta basic_record+1
    jsr index_record_present
    beq @end_skip
    ply
    dey
    bne @skip
    bra @entry
@end_skip:
    ply
@done:
    stx line_index_count
    rts

line_index_compact:
    asl line_search_low
    ldx #0
    ldy #0
@copy:
    .repeat 4, field
        lda line_index+line_index_capacity*field,y
        sta line_index+line_index_capacity*field,x
    .endrepeat
    inx
    iny
    iny
    cpy #line_index_capacity
    bne @copy
    rts

index_record_present:
    ldy #1
    lda (basic_record),y
    ora (basic_record)
    rts

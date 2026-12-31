; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; R49 BASIC vector addresses with a versioned Sanctum callback contract.
; The interpreter exposes a snapshot of the resident token stream.
basic_hook_encode  = $0304
basic_hook_list    = $0306
basic_hook_execute = $0308

; $CF remains the ABI-v1 LST token. $60–$7F are unassigned in R49.
.macro reject_foreign_keyword target
    cmp #$cf
    beq :+
    cmp #$60
    bcc target
    cmp #$80
    bcs target
:
.endmacro

.segment "CODE"
keyword_execute:
    jmp (basic_hook_execute)

.segment "DOS_CORE"
keyword_list:
    jmp (basic_hook_list)
rom_gate keyword_save, keyword_save_rom, 8

.segment "DOS_FILES"
rom_gate keyword_append, save_buf, 2
rom_gate keyword_copy_record, save_copy_tokens, 2
rom_gate keyword_name, keyword_name_rom, 2
rom_gate keyword_print_unsigned, num_print_unsigned, 0

; SAVE calls the encoder only in normal lexical state at a statement start.
keyword_save_rom:
    txa
    tay
@left:
    cpy #0
    beq @candidate
    dey
    lda (basic_pointer),y
    cmp #' '
    beq @left
    cmp #':'
    bne @miss
@candidate:
    phx
    txa
    clc
    adc basic_pointer
    pha
    lda basic_pointer+1
    adc #0
    tay
    pla
    jsr @encode
    bcc @declined
    cpx #0
    beq @declined
    reject_foreign_keyword @declined
    sta save_token_byte
    txa
    plx
    pha
    lda #$ce
    jsr keyword_append
    lda save_token_byte
    jsr keyword_append
    pla
    stx save_token_len
    clc
    adc save_token_len
    tax
    clc
    rts
@declined:
    plx
@miss:
    sec
    rts
@encode:
    jmp (basic_hook_encode)

; Copy a single selected record without advancing the interpreter's cursor.
keyword_snapshot_rom:
    lda basic_pointer
    pha
    lda basic_pointer+1
    pha
    stx basic_pointer
    sty basic_pointer+1
    ldy #3
:   lda (basic_pointer),y
    sta keyword_line_snapshot,y
    dey
    bpl :-
    lda keyword_line_snapshot+1
    beq @restore
    clc
    lda basic_pointer
    adc #4
    sta basic_pointer
    bcc :+
    inc basic_pointer+1
:   jsr keyword_copy_record
@restore:
    pla
    sta basic_pointer+1
    pla
    sta basic_pointer
    ldx #<keyword_line_snapshot
    ldy #>keyword_line_snapshot
    clc
    rts

.segment "DOS_CORE"
keyword_name_rom:
    stx load_prefix
    sty load_second_token
    cpx #$ce
    bne @standard
    tya
    reject_foreign_keyword @standard
    ldx basic_hook_list+1
    beq @unknown
    jsr keyword_list
    bcc @unknown
    sta a:save_src
    sty a:save_src+1
    ldy #0
@extension:
    lda (save_src),y
    sta ($02),y
    beq @success
    iny
    cpy #16
    bcc @extension
@unknown:
    sec
    rts
@standard:
    jsr keyword_find
    bcs @error
    clc
    lda a:save_src
    adc #3
    sta a:save_src
    bcc :+
    inc a:save_src+1
:   ldy #0
@copy:
    lda (save_src),y
    sta ($02),y
    iny
    dec save_token_len
    bne @copy
    lda #0
    sta ($02),y
@success:
    clc
@error:
    rts


.segment "DOS_FILES"
keyword_line_snapshot = save_line_buffer-4
.assert fat_kib_cached+4 <= keyword_line_snapshot, error, "Snapshot overlaps FAT workspace"
keyword_services:
    cmp #$80
    beq @version
    cmp #$81
    beq @origin
    cmp #$82
    jeq keyword_snapshot_rom
    cmp #$83
    jeq keyword_name
    cmp #$84
    beq @screen
    cmp #$85
    beq @number
    cmp #$86
    beq @features
    sec
    rts
@version:
    lda #$53
    ldx #$4c
    ldy #1
    clc
    rts
@origin:
    ldx basic_program_origin
    ldy basic_program_origin+1
    clc
    rts
@screen:
    lda console_attribute
    ldx screen_width
    ldy screen_height
    clc
    rts
@number:
    stx num_value
    sty num_value+1
    jsr keyword_print_unsigned
    clc
    rts
@features:
    lda #2
    clc
    rts

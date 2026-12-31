; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

sprite_index = $b640
sprite_offset = $b641
sprite_xy = $b642
sprite_bank = $b646
sprite_depth = $b647
sprite_count = $b648
sprite_fields = $b649

basic_movspr:
    jsr sprite_parse_index
    jcs video_bad
    jsr sprite_expression
    jcs video_bad
    lda num_value
    sta sprite_xy
    lda num_value+1
    and #3
    sta sprite_xy+1
    jsr sprite_expression
    jcs video_bad
    lda num_value
    sta sprite_xy+2
    lda num_value+1
    and #3
    sta sprite_xy+3
    jsr video_end
    jcs video_bad
sprite_write_position:
    lda #2
    jsr sprite_seek
    ldx #0
@position:
    lda sprite_xy,x
    sta $9f23
    inc $9f20
    inx
    cpx #4
    bne @position
    clc
    rts

basic_sprmem:
    jsr sprite_parse_index
    jcs video_bad
    jsr sprite_byte
    jcs video_bad
    cmp #2
    jcs video_bad
    asl a
    asl a
    asl a
    sta sprite_bank
    jsr sprite_expression
    jcs video_bad
    lda num_value
    sta sprite_xy
    lda num_value+1
    sta sprite_xy+1
    ldy #5
@shift:
    lsr sprite_xy+1
    ror sprite_xy
    dey
    bne @shift
    lda sprite_xy+1
    ora sprite_bank
    sta sprite_xy+1
    lda #$ff
    sta sprite_depth
    jsr basic_spaces
    cmp #0
    beq @write
    jsr sprite_byte
    jcs video_bad
    cmp #2
    jcs video_bad
    lsr a
    lda #0
    ror a
    sta sprite_depth
    jsr video_end
    jcs video_bad
@write:
    lda #0
    jsr sprite_seek
    lda sprite_xy
    sta $9f23
    inc $9f20
    lda sprite_depth
    cmp #$ff
    bne @new_depth
    lda $9f23
    and #$80
@new_depth:
    ora sprite_xy+1
    sta $9f23
    clc
    rts

basic_sprite:
    jsr sprite_parse_index
    jcs video_bad
    stz sprite_count
@parse:
    jsr sprite_byte
    jcs video_bad
    ldy sprite_count
    cmp sprite_limits,y
    jcs video_bad
    pha
    lda sprite_shifts,y
    tay
    pla
@shift:
    cpy #0
    beq @save
    asl a
    dey
    bra @shift
@save:
    ldy sprite_count
    sta sprite_fields,y
    inc sprite_count
    jsr basic_spaces
    cmp #0
    beq @write
    lda sprite_count
    cmp #6
    jcs video_bad
    bra @parse
@write:
    ldx #0
@apply:
    lda sprite_offsets,x
    jsr sprite_seek
    lda $9f23
    and sprite_masks,x
    ora sprite_fields,x
    sta $9f23
    inx
    cpx sprite_count
    bcc @apply
    lda #$40
    tsb $9f29
    clc
    rts

; Per-field exclusive upper bound, left shift, byte offset, preserve mask.
sprite_limits:  .byte 4,16,4,4,4,2
sprite_shifts:  .byte 2,0,0,4,6,7
sprite_offsets: .byte 6,7,6,7,7,1
sprite_masks:   .byte $f3,$f0,$fc,$cf,$3f,$7f

sprite_parse_index:
    jsr video_byte
    bcs @done
    cmp #128
    bcs @done
    sta sprite_index
@done:
    rts

sprite_byte:
    jsr video_comma
    bcs @done
    jmp video_byte
@done:
    rts

sprite_expression:
    jsr video_comma
    bcs @done
    jmp video_expression
@done:
    rts

; A is the byte offset in the record. Address port zero, no increment.
sprite_seek:
    sta sprite_offset
    stz $9f25
    lda sprite_index
    asl a
    asl a
    asl a
    ora sprite_offset
    sta $9f20
    lda sprite_index
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    ora #$fc
    sta $9f21
    lda #1
    sta $9f22
    rts

.segment "SPRITE_POSITION_JUMP"
    jmp native_sprite_position

.segment "CODE"
dos_bank0_gate native_sprite_position, native_sprite_guard, native_sprite_call, sprite_position_rom, 8, 0

.segment "DOS_FILES"
rom_gate position_sprite_seek, sprite_seek, 0
sprite_position_rom:
    cmp #32
    bcs @done
    sta sprite_index
    lda $03
    bmi @hide
    lda #2
    jsr position_sprite_seek
    ldx #0
@coordinate:
    lda $02,x
    sta $9f23
    inc $9f20
    inx
    lda $02,x
    and #3
    sta $9f23
    inc $9f20
    inx
    cpx #4
    bne @coordinate
    lda $9f23
    and #$0c
    bne @enable
    lda #$0c
    tsb $9f23
@enable:
    lda #$40
    tsb $9f29
@done:
    rts
@hide:
    lda #6
    jsr position_sprite_seek
    lda #$0c
    trb $9f23
    rts

.segment "CODE"

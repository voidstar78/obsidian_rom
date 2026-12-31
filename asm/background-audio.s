; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "LIST_UI"
; System RAM bank 0. The selected bank owns $A000-$A7FF.
bg_bank = $b4f3
.assert basload_save_requested+1 = bg_bank, error, "Audio bank state overlaps BASLOAD"
.assert bg_bank+1 = fat_table_count, error, "Audio bank state overlaps FAT"

bg_count = $a000
bg_next_count = $a006
bg_voice = $a00c
bg_repeat = $a012
bg_next_repeat = $a018
bg_block = $a01e
bg_next_block = $a024
bg_cursor = $a02a
bg_ticks = $a030
bg_ticks_hi = $a036
bg_spare = $a03c
bg_owned_irq = $a03d
bg_tick = $a03e
bg_infinite = $a03f
bg_publish_count = $a045
bg_publish_mode = $a046
bg_publish_rounds = $a047
bg_publish_voice = $a048
bg_text = $a700
bg_lanes = 6

; Foreground-only temporaries, used while parsing one PLAY statement.
bg_mode = save_scratch+28
bg_rounds = save_scratch+29
bg_used = save_scratch+30
bg_length = save_scratch+31
bg_channel = save_scratch+32
bg_pitch_arg = save_scratch+33

rom_gate bg_byte, video_byte, 0
rom_gate bg_spaces, basic_spaces, 0
rom_gate bg_end, video_end, 0
rom_gate bg_note, bg_note_rom, 10

audiobank_rom:
    jsr bg_spaces
    cmp #0
    bne @number
    lda basic_mem_banks
    dec a
    bra @select
@number:
    jsr bg_byte
    bcs @error
    pha
    jsr bg_end
    pla
    bcs @error
@select:
    beq @release
    ldy basic_mem_banks
    beq @valid
    cmp basic_mem_banks
    bcs @error
@valid:
    pha
    jsr wide_check_audio
    pla
    bcs @overlap
    cmp bg_bank
    beq @ok
    jsr bg_check_irq
    bcs @error
    pha
    jsr bg_release_rom
    pla
    php
    sei
    sta bg_bank
    sta $00
    ldy #$7f
@clear:
    lda #0
    sta $a000,y
    dey
    bpl @clear
    ldy #0
    ldx #0
@blocks:
    tya
    sta bg_block,x
    iny
    tya
    sta bg_next_block,x
    iny
    inx
    cpx #bg_lanes
    bne @blocks
    sty bg_spare
    stz $00
    plp
@ok:
    clc
    rts
@release:
    jmp bg_release_rom
@overlap:
    lda #error_illegal_quantity
    sta num_error
@error:
    sec
    rts

bg_check_irq:
    ldy irq_vector
    cpy #<obsidian_irq_default
    bne @busy
    ldy irq_vector+1
    cpy #>obsidian_irq_default
    bne @busy
    clc
    rts
@busy:
    lda #14
    sta num_error
    sec
    rts

bg_release_rom:
    php
    sei
    lda bg_bank
    beq @done
    sta $00
    ldx #bg_lanes-1
@lane:
    lda bg_count,x
    beq :+
    lda #0
    jsr bg_emit
    stz bg_count,x
:
    dex
    bpl @lane
    lda bg_owned_irq
    beq :+
    lda irq_vector
    cmp #<obsidian_irq_default
    bne :+
    lda irq_vector+1
    cmp #>obsidian_irq_default
    bne :+
    lda #1
    trb $9f26
:
    stz $00
    stz bg_bank
@done:
    plp
    clc
    rts

; Preserve the evaluated string before parsing the optional numeric args.
bg_copy_rom:
    lda bg_bank
    beq @error
    jsr bg_check_irq
    bcs @error
    lda string_first_length
    sta bg_length
    stz bg_used
    stz bg_mode
    ldy #0
@copy:
    cpy bg_length
    beq @done
    lda string_source_bank
    sta $00
    lda (string_source),y
    pha
    stz $00
    lda bg_bank
    sta $00
    pla
    sta bg_text,y
    stz $00
    iny
    bra @copy
@done:
    clc
    rts
@error:
    sec
    rts

; A zero duration is rounded to one tick by the foreground compiler.
; A, X, Y are scratch. Keep the ordinary ROM parser's ZP pointer intact.
bg_event_rom:
    sta bg_pitch_arg
    lda bg_used
    cmp #128
    bcs @full
    lda save_src
    pha
    lda save_src+1
    pha
    lda bg_bank
    sta $00
    lda bg_spare
    jsr bg_pointer
    stz $00
    lda play_frames
    ldx play_frames+1
    pha
    lda bg_pitch_arg
    pha
    ldy bg_used
    lda bg_bank
    sta $00
    pla
    sta (save_src),y
    iny
    pla
    sta (save_src),y
    iny
    txa
    sta (save_src),y
    dey
    ora (save_src),y
    bne :+
    lda #1
    sta (save_src),y
:
    iny
    iny
    iny
    stz $00
    sty bg_used
    pla
    sta save_src+1
    pla
    sta save_src
    clc
    rts
@full:
    lda #10
    sta num_error
    sec
    rts

bg_pointer:
    lsr
    ora #$a0
    sta save_src+1
    lda #0
    ror
    eor #$80
    sta save_src
    bne :+
    inc save_src+1
:
    rts

bg_publish_rom:
    jsr bg_check_irq
    jcs @return
    php
    sei
    lda bg_used
    pha
    lda bg_mode
    pha
    lda bg_rounds
    pha
    lda bg_channel
    pha
    lda bg_bank
    sta $00
    pla
    sta bg_publish_voice
    pla
    sta bg_publish_rounds
    pla
    sta bg_publish_mode
    pla
    sta bg_publish_count
    ldy #$ff
    ldx #bg_lanes-1
@find:
    lda bg_count,x
    bne @active
    txa
    tay
    bra @next
@active:
    lda bg_voice,x
    cmp bg_publish_voice
    beq @found
@next:
    dex
    bpl @find
    tya
    tax
@found:
    lda bg_publish_count
    beq @stop
    cpx #$ff
    jeq @full
    lda bg_publish_mode
    cmp #2
    bne @replace
    lda bg_count,x
    beq @replace
    lda bg_next_count,x
    bne @full
    lda bg_next_block,x
    pha
    lda bg_spare
    sta bg_next_block,x
    pla
    sta bg_spare
    lda bg_publish_rounds
    sta bg_next_repeat,x
    lda bg_publish_count
    sta bg_next_count,x
    bra @activate
@replace:
    lda bg_block,x
    pha
    lda bg_spare
    sta bg_block,x
    pla
    sta bg_spare
    lda bg_publish_voice
    sta bg_voice,x
    jsr bg_set_repeat
    lda bg_publish_count
    sta bg_count,x
    stz bg_next_count,x
    stz bg_ticks,x
    stz bg_ticks_hi,x
    stz bg_cursor,x
@activate:
    lda $9f26
    and #1
    bne @ok
    lda #1
    sta bg_owned_irq
    tsb $9f26
    bra @ok
@stop:
    cpx #$ff
    beq @ok
    lda bg_count,x
    beq @ok
    lda #0
    jsr bg_emit
    stz bg_count,x
    stz bg_next_count,x
@ok:
    stz $00
    plp
    clc
@return:
    rts
@full:
    stz $00
    plp
    lda #10
    sta num_error
    sec
    rts

; frame_tick calls with bank 0 selected. Use the same frame clock across
; both polling and interrupt entry. Neither path parses BASIC strings.
bg_frame_rom:
    lda bg_bank
    sta $00
    lda basic_jiffy
    cmp bg_tick
    jeq @done
    sta bg_tick
    lda save_src
    pha
    lda save_src+1
    pha
    ldx #bg_lanes-1
@lane:
    lda bg_count,x
    jeq @next
    lda bg_ticks,x
    ora bg_ticks_hi,x
    beq @event
    lda bg_ticks,x
    bne :+
    dec bg_ticks_hi,x
:
    dec bg_ticks,x
    lda bg_ticks,x
    ora bg_ticks_hi,x
    bne @next
@event:
    lda bg_cursor,x
    cmp bg_count,x
    bcc @load
    lda bg_infinite,x
    bne @boundary
    dec bg_repeat,x
    bne @loop
@boundary:
    lda bg_next_count,x
    bne @switch
    lda bg_infinite,x
    bne @loop
    bra @finish
@switch:
    sta bg_count,x
    stz bg_next_count,x
    lda bg_next_repeat,x
    jsr bg_set_repeat_a
    lda bg_block,x
    ldy bg_next_block,x
    sta bg_next_block,x
    tya
    sta bg_block,x
@loop:
    stz bg_cursor,x
@load:
    lda bg_block,x
    jsr bg_pointer
    ldy bg_cursor,x
    lda (save_src),y
    pha
    iny
    lda (save_src),y
    sta bg_ticks,x
    iny
    lda (save_src),y
    sta bg_ticks_hi,x
    iny
    iny
    tya
    sta bg_cursor,x
    pla
    jsr bg_emit
    bra @next
@finish:
    stz bg_count,x
    lda #0
    jsr bg_emit
@next:
    dex
    jpl @lane
    pla
    sta save_src+1
    pla
    sta save_src
@done:
    stz $00
    rts

bg_set_repeat:
    lda bg_publish_rounds
bg_set_repeat_a:
    sta bg_repeat,x
    stz bg_infinite,x
    cmp #0
    bne :+
    inc bg_infinite,x
:
    rts

; A=pitch, X=lane. Switch to bank 0 for the KERNAL voice state and keep X.
bg_emit:
    phx
    ldy bg_voice,x
    ldx $00
    phx
    stz $00
    jsr bg_note
    plx
    stx $00
    plx
    rts

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Independently implemented from the published raw LZSA2 block format.
.segment "CODE"


lz_input = $c2
lz_match = $c4
lz_offset = $c6
lz_count = $c8
lz_token = $ca
lz_nibble_byte = $cb
lz_nibble_pending = $cc
lz_destination = $04

lz_vram_port = $cd
lz_history_port = $ce

kernal_decompress:
    jmp lz_decode_gate

lz_trampoline:
    jmp ($000a)
pf_source:
    lda ($02),y
    rts
.segment "DOS_FILES"
rom_gate lz_callback, lz_trampoline, 0
rom_gate pf_read, pf_source, 0
lz_from_fn:
    php
    lda #$80
    bra lz_common
lz_decode:
    php
    lda #0
lz_common:
    sta lz_nibble_pending
    cld
    stz lz_vram_port
    lda lz_destination+1
    cmp #$9f
    bne @input
    lda lz_destination
    sec
    sbc #$22
    beq @unsupported
    cmp #3
    bcc @vram
@unsupported:
    plp
    sec
    rts
@vram:
    ; DATA port index is 1 or 2, with zero reserved for RAM.
    ; Keep IRQ handlers away from the two live VERA address generators.
    sei
    sta lz_vram_port
    eor #3
    sta lz_history_port
    lda $9f25
    pha
    lda lz_vram_port
    dec a
    sta $9f25
    lda $9f22
    and #$f8
    cmp #$10
    beq @save_history
    pla
    sta $9f25
    bra @unsupported
@save_history:
    lda lz_history_port
    dec a
    sta $9f25
    lda $9f20
    pha
    lda $9f21
    pha
    lda $9f22
    pha
    lda lz_vram_port
    dec a
    sta $9f25
@input:
    lda $02
    sta lz_input
    lda $03
    sta lz_input+1
@command:
    jsr lz_read
    sta lz_token
    lsr
    lsr
    lsr
    and #3
    cmp #3
    bne @literal_short
    jsr lz_nibble
    cmp #15
    beq @literal_extra
    adc #3
    bra @literal_short
@literal_extra:
    jsr lz_read
    cmp #239
    beq @literal_word
    clc
    adc #18
@literal_short:
    sta lz_count
    stz lz_count+1
    bra @literal_start
@literal_word:
    jsr lz_word_length
@literal_start:
    lda lz_count
    ora lz_count+1
    beq @offset
@literal:
    jsr lz_read
    jsr lz_write
    jsr lz_decrement
    bne @literal

@offset:
    lda lz_token
    and #$e0
    cmp #$40
    bcc @short_offset
    cmp #$80
    bcc @medium_offset
    cmp #$c0
    bcc @long_offset
    cmp #$e0
    beq @length
    jsr lz_read
    sta lz_offset+1
    bra @offset_low
@short_offset:
    jsr lz_nibble
    asl
    ora #$e0
    tax
    jsr lz_inverted_bit
    txa
    adc #0
    sta lz_offset
    lda #$ff
    sta lz_offset+1
    bra @length
@medium_offset:
    jsr lz_inverted_bit
    lda #$fe
    adc #0
    sta lz_offset+1
    bra @offset_low
@long_offset:
    jsr lz_nibble
    asl
    ora #$e0
    tax
    jsr lz_inverted_bit
    txa
    adc #0
    sec
    sbc #2
    sta lz_offset+1
@offset_low:
    jsr lz_read
    sta lz_offset

@length:
    lda lz_token
    and #7
    cmp #7
    beq @match_nibble
    adc #2
    bra @match_short
@match_nibble:
    jsr lz_nibble
    cmp #15
    beq @match_extra
    adc #9
    bra @match_short
@match_extra:
    jsr lz_read
    cmp #232
    jeq @done
    cmp #233
    beq @match_word
    clc
    adc #24
@match_short:
    sta lz_count
    stz lz_count+1
    bra @match_start
@match_word:
    jsr lz_word_length
@match_start:
    lda lz_vram_port
    bne @vram_match
    clc
    lda lz_destination
    adc lz_offset
    sta lz_match
    lda lz_destination+1
    adc lz_offset+1
    sta lz_match+1
@copy_match:
    lda (lz_match)
    jsr lz_write
    inc lz_match
    bne :+
    inc lz_match+1
:
    jsr lz_decrement
    bne @copy_match
    jmp @command
@vram_match:
    ; Add the signed offset to the live 17-bit write address. Its bank
    ; bit borrows when the low-word addition produces no carry.
    clc
    lda $9f20
    adc lz_offset
    sta lz_match
    lda $9f21
    adc lz_offset+1
    sta lz_match+1
    lda $9f22
    sbc #0
    and #1
    ora #$10
    tay
    lda lz_history_port
    dec a
    sta $9f25
    lda lz_match
    sta $9f20
    lda lz_match+1
    sta $9f21
    sty $9f22
    lda lz_vram_port
    dec a
    sta $9f25
    ldx lz_history_port
    ldy lz_vram_port
    lda lz_offset
    and lz_offset+1
    cmp #$ff
    beq @repeat_byte
@copy_vram_match:
    lda $9f22,x
    sta $9f22,y
    jsr lz_decrement
    bne @copy_vram_match
    jmp @command
@repeat_byte:
    ; VERA prefetches the next history byte before the output write.
    ; For distance one the new byte is always a copy of the first byte.
    lda $9f22,x
    sta lz_match
@copy_repeat:
    lda lz_match
    sta $9f22,y
    jsr lz_decrement
    bne @copy_repeat
    jmp @command
@done:
    lda lz_vram_port
    beq @return
    lda lz_history_port
    dec a
    sta $9f25
    pla
    sta $9f22
    pla
    sta $9f21
    pla
    sta $9f20
    pla
    sta $9f25
@return:
    plp
    clc
    rts

lz_inverted_bit:
    lda lz_token
    eor #$20
    asl
    asl
    asl
    rts

lz_nibble:
    lda lz_nibble_pending
    and #1
    bne @cached
    inc lz_nibble_pending
    jsr lz_read
    sta lz_nibble_byte
    lsr
    lsr
    lsr
    lsr
    rts
@cached:
    dec lz_nibble_pending
    lda lz_nibble_byte
    and #15
    rts

lz_word_length:
    jsr lz_read
    sta lz_count
    jsr lz_read
    sta lz_count+1
    rts

lz_read:
    bit lz_nibble_pending
    bmi @fetch
    jsr lz_read_source
    inc lz_input
    bne :+
    inc lz_input+1
:
    rts

@fetch:
    ; A callback can invoke other KERNAL services. Protect the private
    ; decoder scratch on the stack, including the outstanding nibble.
    php
    phx
    ldx #lz_history_port-lz_input
:   lda lz_input,x
    pha
    dex
    bpl :-
    lda $0a
    pha
    lda $0b
    pha
    jsr lz_callback
    tay
    pla
    sta $0b
    pla
    sta $0a
    ldx #0
:   pla
    sta lz_input,x
    inx
    cpx #lz_history_port-lz_input+1
    bne :-
    tya
    plx
    plp
    rts

lz_write:
    ldx lz_vram_port
    bne @vram
    sta (lz_destination)
    inc lz_destination
    bne :+
    inc lz_destination+1
:
    rts
@vram:
    sta $9f22,x
    rts

lz_decrement:
    lda lz_count
    bne :+
    dec lz_count+1
:
    dec lz_count
    lda lz_count
    ora lz_count+1
    rts

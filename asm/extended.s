; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Published $FEAB selectors. Preserve caller bank and carry across dispatch.
; System RAM bank zero between numeric scratch and SAVE fields.
joy_mapping = $b780
joy_down = joy_mapping+14
mouse_offset = joy_down+2
ext_mirror = mouse_offset+4
.assert num_fraction+2 <= joy_mapping, error, "numeric overlap"
.assert ext_mirror < save_publish_size, error, "SAVE overlap"

.segment "DOS_FILES"
rom_gate ext_clear_screen, console_clear_text, 0
rom_gate ext_mouse_update, mouse_write_current, 0
rom_gate ext_getkey, kernal_getin_keyboard, 0
ext_guard:
    php
    cmp #7
    beq @macro
    cmp #15
    beq @decode
    plp
    bra @normal
@macro:
    plp
    jmp pf_program
@decode:
    plp
    jmp lz_from_fn
@normal:
    pha
    php
    phx
    tsx
    lda $00
    pha
    stz $00
    lda $0102,x
    pha
    lda $0101,x
    pha
    lda $0103,x
    plx
    plp
    jsr ext_dispatch
    php
    pha
    phx
    tsx
    lda $0104,x
    sta $00
    lda $0101,x
    sta $0105,x
    lda $0102,x
    sta $0106,x
    lda $0103,x
    sta $0107,x
    txa
    cld
    clc
    adc #4
    tax
    txs
    plx
    pla
    plp
    rts

ext_dispatch:
    php
    cmp #5
    jeq ext_iso
    cmp #6
    jeq ext_repeat
    cmp #10
    jeq ext_blink
    cmp #11
    jeq ext_activity
    cmp #14
    jeq ext_lights
    cmp #16
    jeq ext_palette
    cmp #20
    jeq ext_enable
    cmp #2
    beq @lfs
    cmp #3
    beq @offset
    cmp #4
    beq @map
    plp
    cmp #$80
    bcc @published
    jmp keyword_services
@published:
    cmp #1
    beq @clear
    cmp #12
    jeq ext_position
    cmp #13
    jeq ext_bounds
    cmp #17
    beq @property
    cmp #18
    beq @keyboard
    cmp #19
    bne @unsupported
    php
    sei
    stz key_pending
    stz key_count
    plp
    clc
    rts
@keyboard:
    jsr ext_getkey
    cmp #0
    clc
    rts
@clear:
    php
    sei
    stz dir_status
    stz edit_cached_status
    plp
    clc
    rts
@lfs:
    plp
    ldx load_device
    ldy load_secondary
    lda load_logical_file
    rts
@offset:
    plp
    jmp ext_offset
@map:
    plp
    jmp ext_map
@property:
    cpx #2
    bcs :+
    lda cpu816,x
    bne @unsupported
    bra @false
:
    cpx #4
    bne @false
    lda ext_mirror
    beq @false
@unsupported:
    sec
    rts
@false:
    clc
    rts

ext_bounds:
    cpx #20
    bcc @bad
    cpx #81
    bcs @bad
    cpy #4
    bcc @bad
    cpy #61
    bcs @bad
    stx screen_width
    sty screen_height
    jsr ext_clear_screen
    clc
    rts
@bad:
    sec
    rts

ext_offset:
    php
    sei
    ldx #3
    bcs @read
:   lda $02,x
    sta mouse_offset,x
    dex
    bpl :-
    bra ext_refresh
@read:
    lda mouse_offset,x
    sta $02,x
    dex
    bpl @read
    plp
    clc
    rts

rom_gate ext_scan_mouse, kernal_mouse_scan, 0
ext_position:
    php
    sei
    ; Earlier motion belongs before this absolute update. Bound work
    ; even with a continuously moving device. Retain button/wheel events.
    phx
    ldx #8
@drain:
    stz mouse_packet
    phx
    jsr ext_scan_mouse
    plx
    lda mouse_packet
    beq @ready
    dex
    bne @drain
@ready:
    plx
    stz mouse_frac
    stz mouse_frac+1
    ldy #0
@axis:
    lda $00,x
    sta mouse_pos,y
    inx
    lda $00,x
    inx
    cmp #$80
    bcs @zero
    cmp mouse_bounds+1,y
    bcc @high
    bne @max
    lda mouse_pos,y
    cmp mouse_bounds,y
    lda mouse_bounds+1,y
    bcc @high
@max:
    lda mouse_bounds,y
    sta mouse_pos,y
    lda mouse_bounds+1,y
    bra @high
@zero:
    lda #0
    sta mouse_pos,y
@high:
    sta mouse_pos+1,y
    iny
    iny
    cpy #4
    bne @axis
ext_refresh:
    lda mouse_enabled
    beq :+
    jsr ext_mouse_update
:   plp
    clc
    rts

; Apply signed offsets only when writing VERA, never to mouse_get.
ext_write_sprite:
    php
    cld
    ldx #0
:   clc
    lda mouse_pos,x
    adc mouse_offset,x
    sta $9f23
    lda mouse_pos+1,x
    adc mouse_offset+1,x
    and #3
    sta $9f23
    inx
    inx
    cpx #4
    bne :-
    plp
    rts

; Stock's last default is left Ctrl ($3a), distinct from left Alt.
ext_defaults: .byte 89,79,84,83,43,44,31,46,60,48,33,32,47,58
ext_joy_init:
    ldx #13
:   lda ext_defaults,x
    sta joy_mapping,x
    dex
    bpl :-
    bra ext_joy_reset
ext_map:
    ldx #13
    bcs @read
:   lda $02,x
    sta joy_mapping,x
    dex
    bpl :-
    bra ext_joy_reset
@read:
    lda joy_mapping,x
    sta $02,x
    dex
    bpl @read
    clc
    rts
ext_joy_reset:
    stz joy_keys
    stz joy_keys+1
    stz joy_down
    stz joy_down+1
    stz joy_modifier_keys
    clc
    rts

; Keep both A and B alternatives independent, including simultaneous keys.
ext_joy_event:
    pha
    and #$7f
    beq @out
    ldx #13
@match:
    cmp joy_mapping,x
    bne @next
    pla
    pha
    bmi @up
    lda ext_lo,x
    tsb joy_down
    lda ext_hi,x
    tsb joy_down+1
    bra @again
@up:
    lda ext_lo,x
    trb joy_down
    lda ext_hi,x
    trb joy_down+1
@again:
    pla
    pha
    and #$7f
@next:
    dex
    bpl @match
    lda joy_down
    sta joy_keys
    lda joy_down+1
    and #$0f
    sta joy_keys+1
    lda joy_down+1
    and #$10
    lsr
    sta joy_modifier_keys
    lda joy_down+1
    and #$80
    ora joy_modifier_keys
    sta joy_modifier_keys
@out:
    pla
    rts
ext_lo: .byte 1,2,4,8,$10,$20,$40,$80,0,0,0,0,0,0
ext_hi: .byte 0,0,0,0,0,0,0,0,$80,1,2,4,8,$10

; EDIT can return tokenized BASIC in LoRAM. Use the same two-pass
; importer as direct BASLOAD, only when a fresh endpoint was supplied.
.segment "CODE"
rom_gate edit_import, edit_import_rom, 2
.segment "DOS_CORE"
edit_import_rom:
    lda basload_vartab+1
    cmp #8
    bcc @done
    stz basload_result
    jsr basload_capture
    lda basload_result
    bne @done
    jmp load_replace
@done:
    rts

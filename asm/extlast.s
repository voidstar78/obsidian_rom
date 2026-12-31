; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Chapter 5, $FEAB. Bank zero, in the upper half of the former hint page.
pf_lengths = $a780
pf_bytes = pf_lengths+9
pf_count = pf_bytes+90
iso_glyph = pf_count+1
kbd_lamps = iso_glyph+1
lamp_state = kbd_lamps+1
lamp_timer = lamp_state+1
cursor_enabled = lamp_timer+1
cursor_glyph = cursor_enabled+1
cursor_x = cursor_glyph+1
cursor_y = cursor_x+1
.assert cursor_y < seq_buffer, error, "editor state overlaps sequential writes"
.segment "DOS_FILES"
ext_init:
    ldx #cursor_y-pf_lengths
:   stz pf_lengths,x
    dex
    bpl :-
    lda #$9f
    sta iso_glyph
    lda #2
    sta kbd_lamps
    stz editor_visible
    ; Reserve $ff for a built-in action. Zero explicitly disables it.
    lda #$ff
    ldx #8
:   sta pf_lengths,x
    dex
    bpl :-
    jmp joy_scan_all

; Four simultaneous inputs in PA7..4. Each group of eight shifts
; overwrites a complete plane, so the buffer needs no clearing.
joy_snapshot = cursor_y+1
.assert joy_snapshot+12 <= seq_buffer, error, "joystick overlaps sequential buffer"
joy_scan_all:
    php
    sei
    lda $00
    pha
    stz $00
    lda VIA_DDRA
    pha
    and #3
    ora #$0c
    sta VIA_DDRA
    ; PA0/1 are open drain. Keep their latch low throughout.
    stz VIA_ORA
    lda #4
    sta VIA_ORA
    ldy #20
@latch:
    dey
    bne @latch
    stz VIA_ORA
    ldx #0
@group:
    ldy #8
@bit:
    stz VIA_ORA
    nop
    nop
    lda VIA_ORA
    asl
    rol joy_snapshot,x
    asl
    rol joy_snapshot+1,x
    asl
    rol joy_snapshot+2,x
    asl
    rol joy_snapshot+3,x
    lda #8
    sta VIA_ORA
    lda #6
@high:
    dec
    bne @high
    dey
    bne @bit
    inx
    inx
    inx
    inx
    cpx #12
    bne @group
    pla
    sta VIA_DDRA
    pla
    sta $00
    plp
    rts

ext_iso:
    plp
    bcs :+
    stx iso_glyph
:   ldx iso_glyph
    rts
ext_palette:
    plp
    bcc @upload
    lda #8
    ldx #<ext_colors
    ldy #>ext_colors
    rts
@upload:
    php
    sei
    stz $9f25
    stz $9f20
    lda #$fa
    sta $9f21
    lda #$11
    sta $9f22
    ldx #0
:   lda ext_colors,x
    sta $9f23
    inx
    bne :-
:   lda ext_colors+256,x
    sta $9f23
    inx
    bne :-
    plp
    rts

; Read each byte with the caller's RAM bank selected.
; pf_read executes in ROM 0 for strings in the public ROM window.
pf_program:
    cpx #1
    bcc @bad
    cpx #10
    bcs @bad
    cpy #11
    bcs @bad
    php
    sei
    dex
    lda $00
    pha
    stz $00
    tya
    sta pf_lengths,x
    beq @done
    lda pf_base,x
    tax
    tya
    sta pf_count
    ldy #0
@next:
    pla
    sta $00
    pha
    jsr pf_read
    stz $00
    sta pf_bytes,x
    inx
    iny
    cpy pf_count
    bne @next
@done:
    pla
    sta $00
    plp
    clc
    rts
@bad:
    sec
    rts
pf_base: .byte 0,10,20,30,40,50,60,70,80
pf_codes: .byte $85,$89,$86,$8a,$87,$8b,$88,$8c,3
rom_gate pf_key, keyboard_get, 0
rom_gate pf_queue, keyboard_put_rom, 12
editor_fetch_line:
    jsr cursor_begin
@poll:
    lda $9f26
    and #1
    bne @get
    lda $9f27
    and #1
    beq @get
    sta $9f27
    jsr line_clock
    jsr frame_tick
@get:
    jsr editor_fetch_impl
    cmp #0
    beq @poll
    pha
    jsr cursor_end
    pla
    rts
rom_gate line_clock, basic_clock_increment, 0
editor_fetch_impl:
    jsr pf_key
    cmp #0
    bne @dispatch
    bit key_chord
    bpl @return
    lda #key_chord_pending
    trb key_chord
    lda console_face
    beq @lower_face
    lda #$8e
    rts
@lower_face:
    lda #$0e
    rts
@dispatch:
    cmp #$b9
    bne @stop
    ldx key_alt
    cpx #1
    bne @return
    lda #$0f           ; Retain the interactive Sanctum Alt+O shortcut.
    rts
@stop:
    cmp #3
    bne @function
    ldx key_shift
    beq @return
    ldx #8
    bra @macro
@function:
    cmp #$85
    bcc @return
    cmp #$8d
    bcs @return
    ldx #7
:   cmp pf_codes,x
    beq @macro
    dex
    bpl :-
@return:
    rts
@macro:
    ldy pf_lengths,x
    bmi @default
    beq @empty
    php
    sei
    lda pf_base,x
    tax
:   lda pf_bytes,x
    phx
    phy
    jsr pf_queue
    ply
    plx
    inx
    dey
    bne :-
    plp
    jmp pf_key
@empty:
    lda #0
    rts
@default:
    ; Retain the existing native F7 directory action.
    cpx #6
    beq @return
    cpx #3
    bne :+
    lda screen_mode
    cmp #3
    bne :+
    ldx #dk40-default_keys
    bra @default_loop
:
    lda default_offsets,x
    tax
@default_loop:
    lda default_keys,x
    beq @read
    phx
    jsr pf_queue
    plx
    inx
    bra @default_loop
@read:
    jmp pf_key
default_offsets:
    .byte dk1-default_keys,dk2-default_keys,dk3-default_keys,dk4-default_keys
    .byte dk5-default_keys,dk6-default_keys,0,dk8-default_keys,dk9-default_keys
default_keys:
dk1: .byte "LIST",13,0
dk2: .byte "SAVE",34,"@:",0
dk3: .byte "LOAD ",34,0
dk4: .byte "SCREEN 3",0
dk40: .byte "SCREEN 0",0
dk5: .byte "RUN:",13,0
dk6: .byte "MON",13,0
dk8: .byte "DOS",34,0
dk9: .byte "RUN",13,0

ext_enable:
    plp
    php
    sei
    cpx #0
    bne @off
    ; External enable starts with the original cell intact.
    jsr cursor_end
    inc cursor_enabled
    lda #1
    sta editor_timer
    bra @done
@off:
    jsr cursor_end
@done:
    plp
    rts
ext_blink:
    plp
    php
    sei
    jsr cursor_step
    plp
    rts
cursor_step:
    lda cursor_enabled
    beq @done
    dec editor_timer
    bne @done
    lda #30
    sta editor_timer
    lda editor_visible
    beq cursor_show
    jmp cursor_hide
@done:
    rts
cursor_begin:
    php
    sei
    lda #1
    sta cursor_enabled
    lda #30
    sta editor_timer
    jsr cursor_show
    plp
    rts
cursor_end:
    php
    sei
    stz cursor_enabled
    jsr cursor_hide
    plp
    rts
cursor_show:
    lda editor_visible
    bne @done
    lda screen_column
    sta cursor_x
    lda screen_row
    sta cursor_y
    inc editor_visible
    bra cursor_paint
@done:
    rts
cursor_hide:
    lda editor_visible
    beq @done
    stz editor_visible
    bra cursor_paint
@done:
    rts
cursor_paint:
    ; Preserve CTRL and port zero even if port one was selected.
    lda $9f25
    pha
    stz $9f25
    lda $9f20
    pha
    lda $9f21
    pha
    lda $9f22
    pha
    jsr cursor_position
    lda editor_visible
    beq @restore
    lda $9f23
    sta cursor_glyph
    lda $9f23
    sta editor_color
    jsr cursor_position
    bit console_iso_face
    bpl @reverse
    lda iso_glyph
    sta $9f23
    lda console_attribute
    bra @color
@reverse:
    lda cursor_glyph
    sta $9f23
    lda editor_color
    lsr
    lsr
    lsr
    lsr
    pha
    lda editor_color
    asl
    asl
    asl
    asl
    tsx
    ora $0101,x
    plx
    bra @color
@restore:
    lda cursor_glyph
    sta $9f23
    lda editor_color
@color:
    sta $9f23
    pla
    sta $9f22
    pla
    sta $9f21
    pla
    sta $9f20
    pla
    sta $9f25
    rts
cursor_position:
    lda cursor_x
    asl
    sta $9f20
    lda cursor_y
    clc
    adc #$b0
    sta $9f21
    lda #$11
    sta $9f22
    rts

; PS/2 command and argument must travel in the same SMC transaction.
ext_repeat:
    plp
    txa
    and #$7f
    ldy #$f3
    bra ps2_send
ext_lights:
    plp
    bcs @query
    txa
    and #7
    sta kbd_lamps
    ldy #$ed
    jsr ps2_send
@query:
    ldx kbd_lamps
    rts
rom_gate smc_start, i2c_start, 12
rom_gate smc_send, i2c_send, 12
rom_gate smc_stop, i2c_stop, 12
ps2_send:
    php
    sei
    pha
    phy
    jsr smc_start
    lda #$84
    jsr smc_send
    bcs @discard_pair
    lda #$1a
    jsr smc_send
    bcs @discard_pair
    pla
    jsr smc_send
    bcs @drop
    pla
    jsr smc_send
    bra @stop
@discard_pair:
    pla
@drop:
    pla
@stop:
    jsr smc_stop
    plp
    rts

rom_gate bg_frame, bg_frame_rom, 11
frame_tick:
    lda $00
    pha
    stz $00
    lda bg_bank
    beq :+
    jsr bg_frame
:
    jsr joy_scan_all
    jsr mouse_scan_rom
    jsr cursor_step
    jsr lamp_tick
    pla
    sta $00
    rts
ext_activity:
    plp
    php
    sei
    jsr lamp_tick
    plp
    rts
rom_gate lamp_write, system_i2c_write_rom, 12
lamp_tick:
    lda keyboard_i2c_busy
    bne @done
    lda SPI_CTRL
    and #SPI_CTRL_SELECT
    bne @on
    lda dir_status
    and #$bf
    bne @error
    lda command_reply
    beq @idle
    cmp #5                   ; FILES SCRATCHED (including zero) is success.
    beq @idle
    cmp #6
    beq @idle
@error:
    inc lamp_timer
    lda lamp_timer
    and #16
    bne @off
@on:
    lda #$ff
    bra @set
@idle:
    stz lamp_timer
@off:
    lda #0
@set:
    cmp lamp_state
    beq @done
    pha
    ldx #$42
    ldy #5
    jsr lamp_write
    pla
    bcs @done
    sta lamp_state
@done:
    rts

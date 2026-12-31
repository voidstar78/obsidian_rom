; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

VIA_DDRA = $9f03
VIA_ORA = $9f01
SDA = $01
SCL = $02
key_shift = console_low_state+$06
i2c_byte = console_low_state+$07
key_alt = console_state+$19
key_chord = console_state+$1a
key_chord_pending = $80
key_profile = console_state+$1b
key_profile_pending = $40
key_profile_held = $80
key_caps_on = $01
key_caps_held = $02
caps_lock_key = 30
scroll_lock_key = 125
key_ctrl = console_state+$22
key_pending = console_state+$23
keyboard_i2c_busy = $0371 ; immediately below charset mode

rom_gate keyboard_init, init_keyboard_rom, 12
rom_gate take_pending, take_pending_rom, 12
.segment "BANNEX"
; The other ten unused second-name slots hold the explicit queue
; behind key_pending, independent of GET's hardware polling.
key_tail = var_name2+16
key_count = key_tail+9
.assert key_count = var_name2+25, error, "Keyboard overlaps two-letter variables"
init_keyboard_rom:
    jsr keymap_reset
    stz key_count
    ; Open drain: the latch drives low; input direction releases the pins.
    lda #SDA|SCL
    trb VIA_DDRA
    trb VIA_ORA
    stz key_shift
    stz key_alt
    stz key_chord
    stz key_profile
    stz key_ctrl
    stz key_pending
    rts

.segment "CODE"
keyboard_get:
    lda key_pending
    beq keyboard_read
    jmp take_pending

; Poll STOP during execution while retaining an ordinary key for GET.
keyboard_break_check:
    phx
    jsr keyboard_read
    plx
    cmp #3
    beq @stop
    cmp #0
    beq @ready
    phx
    jsr scan_enqueue
    plx
@ready:
    clc
    rts
@stop:
    sec
    rts

keyboard_read:
    jsr keyboard_raw
keyboard_process:
    cmp #0
    bne :+
    rts
:
    ldy edit_charset
    bne :+
    jsr joy_keyboard_event
:
    sta key_activity
    jsr edit_key_hook
    ; Keep the hook in ROM 0. Translate its result beside the raw driver.
    jmp translate_key
rom_gate translate_key, translate_key_rom, 12
.segment "BANNEX"
rom_gate keyboard_caps_led, ps2_send, 8
translate_key_rom:
    cmp #0
    jeq @none
    cmp #126
    jeq @stop
    cmp #caps_lock_key
    jeq @caps_down
    cmp #caps_lock_key+$80
    jeq @caps_up
    cmp #scroll_lock_key
    jeq @display_down
    cmp #scroll_lock_key+$80
    jeq @display_up
    cmp #58
    jeq @ctrl_left
    cmp #64
    jeq @ctrl_right
    cmp #$ba
    jeq @ctrl_left_up
    cmp #$c0
    jeq @ctrl_right_up
    cmp #48                 ; IBM position for C.
    bne @normal
    ldx key_ctrl
    beq @normal
    ldx key_shift
    bne @normal
    ldx key_alt
    jeq @stop
@normal:
    cmp #44
    jeq @left_shift
    cmp #57
    jeq @right_shift
    cmp #$ac
    jeq @left_up
    cmp #$b9
    jeq @right_up
    cmp #60
    jeq @alt_left
    cmp #62
    jeq @alt_right
    cmp #$bc
    jeq @alt_left_up
    cmp #$be
    jeq @alt_right_up
    cmp #25
    bne @regular
    ldx key_shift
    bne @regular
    ldx key_alt
    bne @alt_o
    ldx key_ctrl
    bne @enter_iso
    bra @regular
@alt_o:
    ldx key_ctrl
    bne @regular
    ldx console_face
    cpx #2
    beq @iso_alt_o
    ldx map_current
    beq @regular       ; ABC/X16 GETIN returns the PETSCII Alt+O glyph.
    bra @enter_iso
@iso_alt_o:
    lda #$f8
    rts
@enter_iso:
    lda #$0f
    rts
@regular:
    cmp #62
    bcs @extended
    cmp #15
    beq @extended
    cmp #16
    beq @extended
    cmp #43
    beq @extended
    jmp map_key
@extended:
    jmp keyboard_special_gate
@stop:
    lda #3
    rts
@ctrl_left:
    lda #1
    tsb key_ctrl
    bra @none
@ctrl_right:
    lda #2
    tsb key_ctrl
    bra @none
@ctrl_left_up:
    lda #1
    trb key_ctrl
    bra @none
@ctrl_right_up:
    lda #2
    trb key_ctrl
    bra @none
@left_shift:
    lda #1
    tsb key_shift
    bra @chord
@right_shift:
    lda #2
    tsb key_shift
    bra @chord
@left_up:
    lda #1
    trb key_shift
    bra @chord
@right_up:
    lda #2
    trb key_shift
    bra @chord
@alt_left:
    lda #1
    tsb key_alt
    bra @chord
@alt_right:
    lda #2
    tsb key_alt
    bra @chord
@alt_left_up:
    lda #1
    trb key_alt
    bra @chord
@alt_right_up:
    lda #2
    trb key_alt
@chord:
    lda key_shift
    beq @released
    lda key_alt
    beq @released
    lda key_chord
    bne @none
    lda console_face
    cmp #2
    beq @none
    ; The BASIC screen editor consumes this chord as a display action.
    ; Do not inject a character into GETIN or a native application's queue.
    lda #key_chord_pending|1
    sta key_chord
    bra @none
@released:
    stz key_chord
@none:
    lda #0
    rts

@caps_down:
    lda #key_caps_held
    tsb key_profile
    bne @none
    lda key_profile
    eor #key_caps_on
    sta key_profile
    lda #4
    trb kbd_lamps
    lda key_profile
    and #key_caps_on
    asl a
    asl a
    ora kbd_lamps
    sta kbd_lamps
    ldy #$ed
    jsr keyboard_caps_led
    bra @none
@caps_up:
    lda #key_caps_held
    trb key_profile
    bra @none

@display_down:
    bit key_profile
    bmi @none
    lda #key_profile_held
    tsb key_profile
    lda key_shift
    ora key_alt
    ora key_ctrl
    bne @none
    lda #key_profile_pending
    tsb key_profile
    bra @none
@display_up:
    lda #key_profile_held
    trb key_profile
    bra @none
rom_gate keyboard_special_gate, keyboard_special_rom, 11
.segment "LIST_UI"
keyboard_special_rom:
    cmp #62
    jcc @text_control
    ; Scan releases never index either of the compact make-code tables.
    cmp #$7c
    jcs @unmapped
    ldx key_shift
    beq @lookup
    ldx key_alt
    beq @shift_without_alt
    ; In ISO, the shifted Alt/AltGr table still has navigation keys.
    ldx console_face
    cpx #2
    beq @lookup
    jmp @unmapped
@shift_without_alt:
    ldx key_ctrl
    jne @unmapped
@lookup:
    cmp #$70
    bcs @function
    cmp #$5b
    bcc @navigation
    cmp #$6d
    bcs @navigation
    tax
    lda keyboard_keypad-$5b,x
    rts
@function:
    ldx key_shift
    bne @function_code
    ldx console_face
    cpx #2
    bne @function_code
    ldx key_ctrl
    beq @function_code
    ldx key_alt
    bne @unmapped
@function_code:
    tax
    lda keyboard_functions-$70,x
    rts
@navigation:
    cmp #$50
    bcc @common
    cmp #$52
    bcs @common
    ldx key_ctrl
    bne @unmapped
    ldx key_alt
    bne @unmapped
    ldx key_shift
    beq @common
    tax
    lda keyboard_shift_home_end-$50,x
    rts
@common:
    ldx #keyboard_codes_end-keyboard_extended_codes-1
@special:
    cmp keyboard_extended_codes,x
    beq @special_found
    dex
    bpl @special
    bra @unmapped
@special_found:
    lda keyboard_extended_actions,x
    rts
@text_control:
    ldx key_ctrl
    bne @unmapped
    ldx key_alt
    bne @unmapped
    ldx key_shift
    beq @plain_text
    ldx #2
@plain_text:
    cmp #15
    beq @text_code
    inx
    cmp #16
    beq @text_code
    lda #$0d
    cpx #2
    bcc @text_return
    lda #$8d
@text_return:
    rts
@text_code:
    lda keyboard_text_codes,x
    rts
@unmapped:
    lda #0
    rts
; Key positions observed at the SMC, paired with public PETSCII actions.
keyboard_extended_codes: .byte $41,$4b,$4c,$4f,$50,$51,$53,$54,$55,$56,$59,$6e
keyboard_codes_end:
keyboard_extended_actions: .byte $06,$94,$19,$9d,$13,$04,$91,$11,$82,$02,$1d,$1b
.assert *-keyboard_extended_actions = keyboard_codes_end-keyboard_extended_codes, error, "Key table size mismatch"
keyboard_shift_home_end: .byte $93,$84
keyboard_text_codes: .byte $14,$09,$94,$18
keyboard_keypad: .byte "741",0,"/8520*963.-+",0,$0d
.assert *-keyboard_keypad = $6d-$5b, error, "Keypad table size mismatch"
keyboard_functions: .byte $85,$89,$86,$8a,$87,$8b,$88,$8c,$10,$15,$16,$17
.assert *-keyboard_functions = $7c-$70, error, "Function key table size mismatch"

; Default ABC/X16 PETSCII character chords, measured through GETIN.
; ISO and the other installed layouts continue through layout_translate.
abc_modifier_rom:
    tax
    lda key_shift
    bne @silent
    lda key_alt
    beq @control
    cmp #1
    bne @altgr
    lda key_ctrl
    bne @altgr
    lda abc_alt-1,x
    rts
@control:
    lda abc_control-1,x
    rts
@altgr:
    cpx #4             ; 3
    beq @backslash
    cpx #47            ; X
    beq @period
    cpx #26            ; P, Right Alt chord only
    bne @silent
    lda key_ctrl
    bne @silent
    lda #','
    rts
@backslash:
    lda #$5c
    rts
@period:
    lda #'.'
    rts
@silent:
    lda #0
    rts

abc_control:
    .byte $00            ; Grave
    .byte $90,$05,$1c,$9f,$9c,$1e,$1f,$9e,$12,$92,$00,$00
    .byte $00,$00,$00,$11,$17,$05,$00,$14,$19,$15,$09,$0f
    .byte $00,$1b,$1d,$1c,$00,$00,$00,$00,$00,$07,$08,$0a
    .byte $0b,$0c,$00,$00,$00,$00,$00,$00,$1a,$18,$03,$00
    .byte $02,$0e,$00,$00,$00,$00,$00,$00,$00,$00,$00,$20
.assert *-abc_control = 61, error, "ABC modifier table size mismatch"
abc_alt:
    .byte $db            ; Grave
    .byte $81,$95,$96,$97,$98,$99,$9a,$9b,$00,$00,$dc,$a6
    .byte $00,$00,$00,$ab,$b3,$b1,$b2,$a3,$b7,$b8,$a2,$b9
    .byte $af,$a4,$df,$a8,$00,$b0,$ae,$ac,$bb,$a5,$b4,$b5
    .byte $a1,$b6,$00,$00,$00,$00,$00,$00,$ad,$bd,$bc,$be
    .byte $bf,$aa,$a7,$00,$00,$00,$00,$00,$00,$00,$00,$00
.assert *-abc_alt = 61, error, "ABC modifier table size mismatch"
.segment "BANNEX"
keyboard_raw_rom:
    lda #$84
    ldy #7
    jsr system_i2c_read_rom
    bcc @done
    lda #0
@done:
    rts

; A holds the write-format device address, Y the register to select.
; Select the register, then perform a read without changing its value.
; Defer the frame IRQ until STOP so a stream of foreground reads cannot
; repeatedly reach the IRQ's mouse poll with the bus already occupied.
system_i2c_read_rom:
    php
    sei
    jsr system_i2c_begin_read
    bcs @failed
    jsr i2c_receive
    pha
    jsr i2c_stop
    pla
    plp
    clc
    rts
@failed:
    plp
    sec
    rts
system_i2c_begin_read:
    sta system_i2c_address
    sty system_i2c_register
    jsr i2c_start
    lda system_i2c_address
    jsr i2c_send
    bcs @absent
    lda system_i2c_register
    jsr i2c_send
    bcs @absent
    jsr i2c_stop
    jsr i2c_start
    lda system_i2c_address
    ora #1
    jsr i2c_send
    bcs @absent
    clc
    rts
@absent:
    jsr i2c_stop
    sec
    rts

system_i2c_address = $025c
system_i2c_register = $025d

i2c_start:
    lda #SDA
    trb VIA_DDRA
    jsr i2c_high
    lda #SDA
    tsb VIA_DDRA
    jmp i2c_low

i2c_stop:
    lda #SDA
    tsb VIA_DDRA
    jsr i2c_high
    lda #SDA
    trb VIA_DDRA
    rts

i2c_send:
    sta i2c_byte
    ldx #8
@bit:
    asl i2c_byte
    lda #SDA
    bcc @zero
    trb VIA_DDRA
    bra @clock
@zero:
    tsb VIA_DDRA
@clock:
    jsr i2c_high
    jsr i2c_low
    dex
    bne @bit
    lda #SDA
    trb VIA_DDRA
    jsr i2c_high
    lda VIA_ORA
    lsr a
    jsr i2c_low
    rts

i2c_receive:
    sec
i2c_receive_byte:
    php
    stz i2c_byte
    lda #SDA
    trb VIA_DDRA
    ldx #8
@bit:
    jsr i2c_high
    lda VIA_ORA
    lsr a
    rol i2c_byte
    jsr i2c_low
    dex
    bne @bit
    plp
    bcs :+
    lda #SDA
    tsb VIA_DDRA
:
    ; Released SDA sends the final NACK.
    jsr i2c_high
    jsr i2c_low
    lda #SDA
    trb VIA_DDRA
    lda i2c_byte
    rts

i2c_high:
    lda #SCL
    trb VIA_DDRA
    ldy #0
@stretch:
    bit VIA_ORA
    bne @settle
    dey
    bne @stretch
@settle:
    nop
    nop
    rts

i2c_low:
    lda #SCL
    tsb VIA_DDRA
    nop
    nop
    rts

.segment "BANNEX"
; RESET writes the SMC reset register. REBOOT enters the ROM reset vector.
basic_restart_rom:
    lda basic_line-2,x
    pha
@spaces:
    lda basic_line,x
    cmp #' '
    bne @end
    inx
    bra @spaces
@end:
    cmp #0
    bne @invalid
    pla
    cmp #'E'
    jne reboot_vector_gate
    inc keyboard_i2c_busy
    jsr i2c_start
    lda #$84               ; SMC address $42, write direction.
    jsr i2c_send
    bcs @stop
    lda #$02
    jsr i2c_send
    bcs @stop
    lda #0
    jsr i2c_send
@stop:
    jsr i2c_stop
    stz keyboard_i2c_busy
    sec                    ; A successful hardware reset does not return.
    rts
@invalid:
    pla
    sec
    rts

.segment "CODE"
reboot_vector_rom:
    jmp ($fffc)

.segment "KEYBOARD_JUMPS"
    jmp native_keyboard_peek
    jmp native_keyboard_modifiers
    jmp native_keyboard_put

.segment "BANNEX"
; PEEK polls only on an empty queue and never removes a character.
; Preserve A/Y on PUT. Ignore NUL and discard an overflow character.
keyboard_put_rom:
    php
    sei
    cmp #0
    beq @done
    ldx key_pending
    bne @append
    sta key_pending
    bra @done
@append:
    ldx key_count
    cpx #9
    bcs @done
    sta key_tail,x
    inc key_count
@done:
    plp
    rts

take_pending_rom:
    php
    sei
    phx
    lda key_pending
    pha
    ldx key_count
    beq @empty
    lda key_tail
    sta key_pending
    dec key_count
    ldx #0
@shift:
    cpx key_count
    beq @done
    lda key_tail+1,x
    sta key_tail,x
    inx
    bra @shift
@empty:
    stz key_pending
@done:
    pla
    plx
    plp
    cmp #0
    rts

kernal_kbdbuf_peek_rom:
    phy
    lda key_pending
    bne @ready
    jsr keyboard_peek_read
    sta key_pending
@ready:
    ply
    ldx #0
    cmp #0
    beq @done
    ldx key_count
    inx
@done:
    rts

.segment "BANNEX"
keyboard_modifiers_rom:
    phx
    lda #0
    ldx key_ctrl
    beq :+
    inc a
:
    asl a
    ldx key_alt
    beq :+
    inc a
:
    asl a
    ldx key_shift
    beq :+
    inc a
:
    plx
    rts

; Explicit SCNKEY consumes the last EXTAPI fetch, not a second SMC read.
; Keep ps2_key available to ps2data_raw until the next fetch.
.segment "SCAN_JUMP"
    jmp kernal_scan
.segment "CODE"
kernal_scan:
    php
    sei
    lda $00
    pha
    stz $00
    lda ps2_key
    beq @done
    jsr keyboard_process
    jsr scan_enqueue
@done:
    pla
    sta $00
    plp
    rts
rom_gate scan_enqueue, keyboard_put_rom, 12

.segment "BASIC_SCAN"
    jmp basic_scan
    ; SETTMO ($FFA2) has no effect on X16. Preserve registers and flags.
    jmp basic_no_timeout
.segment "SCAN_JUMP"
    jmp kernal_no_timeout
.segment "CODE"
kernal_no_timeout:
    rts
.segment "BASIC_CORE"
basic_no_timeout:
    rts
.segment "BASIC_EXTAPI"
    jmp basic_extapi
.segment "BASIC_CORE"
rom_gate basic_scan, kernal_scan, 0
rom_gate basic_extapi, kernal_extapi, 0

; Public entry in KERNAL and BASIC ROM. Use fixed RAM or the
; system RAM window for names. Retain the caller's RAM bank on return.
.segment "KEYMAP_JUMP"
    jmp keymap_gate
.segment "DIRECT_EXTRA"
rom_gate keymap_gate, keymap_rom, 8
.segment "BASIC_KEYMAP_JUMP"
    jmp basic_keymap_gate
.segment "BASIC_CORE"
rom_gate basic_keymap_gate, keymap_rom, 8

.segment "BANNEX"
rom_gate keymap_swap, map_toggle, 8
rom_gate keymap_reset, map_init, 8
rom_gate map_layout_key, layout_translate, 11
rom_gate map_abc_modifier, abc_modifier_rom, 11
map_key:
    ldx map_current
    bne @layout
    ldx console_face
    cpx #2
    beq @layout
    ldx key_alt
    bne @modified
    ldx key_ctrl
    beq @layout
@modified:
    jmp map_abc_modifier
@layout:
    jmp map_layout_key

.segment "DOS_FILES"
map_current = basic_low_workspace+29
map_previous = map_current+1
map_name = fn_busy+1
map_size = 10
.assert map_name+map_size <= native_workspace, error, "layout name overlaps native state"
.assert map_previous < time_string_buffer, error, "layout selection overlaps time"
map_names:
abc_layout: .asciiz "ABC/X16"
    .res map_size-(*-abc_layout),0
us_layout: .asciiz "EN-US/INT"
    .res map_size-(*-us_layout),0
gb_layout: .asciiz "EN-GB"
    .res map_size-(*-gb_layout),0
de_layout: .asciiz "DE-DE"
    .res map_size-(*-de_layout),0
map_end:

map_init:
    stz map_current
    stz map_previous
    bra map_publish
map_toggle:
    lda map_previous
map_select:
    cmp map_current
    beq map_publish
    ldx map_current
    stx map_previous
    sta map_current
map_publish:
    ldx map_current
    ldy #0
@copy:
    lda map_names,x
    sta map_name,y
    beq @done
    inx
    iny
    bra @copy
@done:
    clc
    rts

keymap_rom:
    bcc @set
    ldx #<map_name
    ldy #>map_name
    ; Stock leaves carry set on query.
    rts
@set:
    php
    sei
    lda $00
    pha
    stz $00
    stx z:rom_far_ptr
    sty z:rom_far_ptr+1
    ldx #0
@try:
    phx
    ldy #0
@letter:
    lda (rom_far_ptr),y
    cmp map_names,x
    bne @next
    cmp #0
    beq @hit
    iny
    inx
    bra @letter
@next:
    pla
    clc
    adc #map_size
    tax
    cpx #map_end-map_names
    bcc @try
    pla
    sta $00
    plp
    sec
    rts
@hit:
    pla
    jsr map_select
    pla
    sta $00
    plp
    clc
    rts

.segment "LIST_UI"
rom_gate layout_swap, map_toggle, 8

; The raw driver has already handled special keys and retained modifiers.
; Keep the existing editor's case handling. Select punctuation by position.
layout_translate:
    ; Right Alt or Ctrl+Alt selects AltGr. In PETSCII the German
    ; Q position produces @. Unassigned combinations are silent.
    ldx console_face
    cpx #2
    beq @normal
    ldx key_alt
    beq @normal
    cpx #2
    bcs @altgr
    ldx key_ctrl
    beq @normal
@altgr:
    cmp #17
    bne @silent
    lda map_current
    cmp #de_layout-map_names
    bne @silent
    lda #64
    rts
@silent:
    lda #0
    rts
@normal:
    cmp #1                  ; Grave on the PC keyboard.
    jeq @grave
    cmp #38                 ; K
    bne :+
    ldx key_ctrl
    beq :+
    jsr layout_swap
    lda #0
    rts
:
    tax
    lda map_current
    cmp #de_layout-map_names
    bne @english
    cpx #22                 ; Y
    bne :+
    ldx #46
    bra @english
:
    cpx #46                 ; Z
    bne :+
    ldx #22
    bra @english
:
    ldy #de_keys_end-de_keys-1
@find:
    txa
    cmp de_keys,y
    beq @de
    dey
    bpl @find
    bra @english
@de:
    lda key_shift
    bne :+
    lda de_plain,y
    rts
:
    lda de_shift,y
    rts
@english:
    lda map_current
    cmp #gb_layout-map_names
    bne @common
    cpx #29
    bne :+
    lda key_shift
    beq @hash
    lda #169
    rts
@hash:
    lda #'#'
    rts
:
    lda key_shift
    beq @common
    cpx #3
    bne :+
    lda #34
    rts
:
    cpx #4
    bne :+
    lda #92
    rts
:
    cpx #41
    bne @common
    lda #'@'
    rts
@common:
    lda keyboard_table,x
    cmp #'A'
    bcc @punctuation
    cmp #'Z'+1
    bcs @punctuation
    tax
    ; Caps Lock reverses Shift for letters only.
    lda key_shift
    beq @lock
    lda #key_caps_on
@lock:
    eor key_profile
    and #key_caps_on
    beq @plain_letter
    txa
    ldy console_face
    cpy #2
    beq @character
    ora #$80
    rts
@plain_letter:
    txa
    ldy console_face
    cpy #2
    bne @character
    ora #$20
    rts
@punctuation:
    ldy key_shift
    beq @character
    ldy #shift_end-shift_keys-1
@symbol:
    cmp shift_keys,y
    beq @shifted
    dey
    bpl @symbol
@character:
    rts
@shifted:
    lda shift_codes,y
    rts
@grave:
    ldy key_shift
    ldx console_face
    cpx #2
    beq @iso_grave
    lda #$5f                 ; PETSCII left arrow, or pi when shifted.
    cpy #0
    beq @character
    lda #$7e
    rts
@iso_grave:
    lda #$60
    cpy #0
    beq @character
    lda #$7e
    rts

shift_keys: .byte "1234567890-=;",39,91,93,92,",./",32,9
shift_end:
shift_codes: .byte "!@#$%^&*()",221,"+:",34,186,192,169,"<>?",$a0,$18
.assert *-shift_codes = shift_end-shift_keys, error, "Shift table size"
de_keys: .byte 3,4,7,8,9,10,11,12,13,40,41,27,28,29,53,54,55
de_keys_end:
de_plain: .byte "2367890",0,94,0,0,0,43,35,44,46,45
.assert *-de_plain = de_keys_end-de_keys, error, "German key table size"
de_shift: .byte 34,92,38,47,40,41,61,63,169,0,0,186,42,39,59,58,0
.assert *-de_shift = de_keys_end-de_keys, error, "German shift table size"
keyboard_table:
    .byte 0,0,"1234567890-=",0,$14,9
    .byte "QWERTYUIOP",91,93,92,0,"ASDFGHJKL;"
    .byte 39,0,13,0,0,"ZXCVBNM,./",0,0,0,0,0,32
.assert *-keyboard_table = 62, error, "IBM key number table length"


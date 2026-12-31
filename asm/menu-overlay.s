; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"
rom_gate menu_panel, menu_panel_rom, 6
menu_overlay:
    jsr file_call_video_end
    bcs @done
    jmp menu_panel
@done:
    rts

.segment "BANNEX"
panel_dimensions_rom:
    lda console_width,x
    ldy console_height,x
    rts

.segment "FONTS"
rom_gate panel_dimensions, panel_dimensions_rom, 12
rom_gate panel_screen, kernal_screen_mode, 0
rom_gate panel_clear, console_clear_text, 0
rom_gate panel_console_putc, console_putc, 0
rom_gate panel_write_cell, console_write_cell, 0
rom_gate panel_key, keyboard_get, 0
rom_gate panel_poll_clock, basic_clock_poll, 0
rom_gate panel_clock_get, clock_get_rom, 12
rom_gate panel_clock_set, clock_set_rom, 8
rom_gate panel_i2c_read, single_read_rom, 12

.macro panel_text message
    ldx #<message
    ldy #>message
    jsr panel_print
.endmacro

; MENU owns the foreground until X, Escape or STOP. The caller keeps its
; font and keyboard layout. Enter the startup text mode from bitmap mode.
menu_panel_rom:
    lda screen_mode
    bpl @show
    lda startup_screen_mode
    clc
    jsr panel_screen
@show:
    jsr panel_home
@choice:
    jsr panel_picker_key
    cmp #13
    bne :+
    lda panel_home_keys,x
:
    cmp #'T'
    beq @text
    cmp #'G'
    beq @geometry
    cmp #'P'
    beq @profiles
    cmp #panel_display_key
    beq @toggle_profile
    cmp #$8a              ; F4
    beq @crt_safe
    cmp #'R'
    beq @rtc
    cmp #'V'
    beq @video
    cmp #'I'
    beq @info
    cmp #'S'
    beq @settings
    cmp #'X'
    beq @exit
    cmp #27
    beq @exit
    cmp #3
    bne @choice
@exit:
    jsr panel_clear
    clc
    rts
@text:
    jsr panel_text_settings
    bra @show
@geometry:
    jsr panel_geometry
    jmp @show
@profiles:
    jsr panel_profiles
    jmp @show
@toggle_profile:
    lda #$ff
    jsr panel_activate_rom
    jmp @show
@crt_safe:
    jsr geometry_quick_preset
    bra @show
@rtc:
    jsr panel_clock
    bra @show
@video:
    jsr panel_video
    bra @show
@info:
    jsr panel_info
    bra @show

@settings:
    jsr panel_settings
    jmp @show

panel_home:
    jsr panel_clear_form
    lda #2
    ldx #panel_home_keys_end-panel_home_keys
    jsr panel_picker_start
    jsr panel_title
    panel_text panel_home_options
    ldx startup_screen_mode
    jsr panel_size
    jsr panel_cr
    panel_text panel_current
    ldx screen_mode
    jsr panel_size
    jmp panel_cr

panel_profiles:
    jsr panel_prepare_nvram
    bcs @unavailable
    jsr panel_clear_form
    lda #3
    ldx #2
    jsr panel_picker_start
    lda panel_nv_new
    sta panel_pick_selected
    jsr panel_title
    panel_text panel_profile_heading
    panel_text panel_profile_zero
    ldx panel_nv_new+1
    jsr panel_print_profile_size
    panel_text panel_profile_one
    ldx a:panel_nv_new+1+panel_profile_size
    jsr panel_print_profile_size
    panel_text panel_profile_hint
    lda panel_nv_new
    jsr panel_digit
    jsr panel_cr
@choice:
    jsr panel_picker_key
    cmp #13
    beq @apply
    cmp #panel_display_key
    beq @toggle
    cmp #27
    beq @done
    cmp #3
    beq @done
    cmp #'X'
    beq @done
    cmp #'0'
    beq @number
    cmp #'1'
    bne @choice
@number:
    and #1
    bra @activate
@apply:
    txa
    bra @activate
@toggle:
    lda #$ff
@activate:
    jsr panel_activate_rom
    bcc @done
@unavailable:
    jsr panel_clear_form
    jsr panel_title
    panel_text panel_profile_error
    jmp panel_ack
@done:
    rts

panel_print_profile_size:
    cpx #12
    bcs @unknown
    jsr panel_size
    jmp panel_cr
@unknown:
    lda #'?'
    jsr panel_putc
    jmp panel_cr

; The two forms own this scratch only while accepting menu keys.
panel_pick_row = save_scratch+40
panel_pick_count = save_scratch+41
panel_pick_selected = save_scratch+42

; Initialize selection with A = row offset from the form and X = count.
panel_picker_start:
    clc
    adc screen_row
    sta panel_pick_row
    stx panel_pick_count
    stz panel_pick_selected
    rts

panel_picker_key:
    lda #'>'
    jsr panel_picker_mark
    jsr panel_wait_key
    cmp #$91
    beq @previous
    cmp #$9d
    beq @previous
    cmp #$11
    beq @next
    cmp #$1d
    beq @next
    ldx panel_pick_selected
    rts
@previous:
    lda #' '
    jsr panel_picker_mark
    ldx panel_pick_selected
    dex
    bpl @select
    ldx panel_pick_count
    dex
    bra @select
@next:
    lda #' '
    jsr panel_picker_mark
    ldx panel_pick_selected
    inx
    cpx panel_pick_count
    bcc @select
    ldx #0
@select:
    stx panel_pick_selected
    bra panel_picker_key

; Move the marker for a direct shortcut. The next read draws it.
panel_picker_select:
    phx
    lda #' '
    jsr panel_picker_mark
    plx
    stx panel_pick_selected
    rts
panel_picker_mark:
    pha
    jsr panel_left
    lda panel_pick_row
    clc
    adc panel_pick_selected
    sta screen_row
    pla
    jmp panel_write_cell

panel_title:
    lda console_attribute
    pha
    lda #$61
    sta console_attribute
    panel_text panel_title_text
    pla
    sta console_attribute
    jmp panel_cr

; Edit both flags locally. Leaving without Save discards both changes.
panel_pending_options = save_scratch+43
panel_settings:
    lda startup_options
    and #option_known
    sta panel_pending_options
@redraw:
    jsr panel_clear_form
    jsr panel_title
    panel_text panel_list_label
    lda panel_pending_options
    and #option_list_alias
    beq @plain
    panel_text panel_list_color
    bra @boot
@plain:
    panel_text panel_list_plain
@boot:
    panel_text panel_boot_label
    lda panel_pending_options
    and #option_blue_background
    beq @black
    panel_text panel_boot_blue
    bra @controls
@black:
    panel_text panel_boot_black
@controls:
    panel_text panel_option_controls
@key:
    jsr panel_wait_key
    cmp #'L'
    beq @list
    cmp #'B'
    beq @blue
    cmp #'S'
    beq @save
    cmp #'X'
    beq @back
    cmp #27
    beq @back
    cmp #3
    bne @key
@back:
    rts
@list:
    lda #option_list_alias
    bra @toggle
@blue:
    lda #option_blue_background
@toggle:
    eor panel_pending_options
    sta panel_pending_options
    bra @redraw
@save:
    jsr panel_save_options
    jmp panel_save_result

panel_list_label: .byte 13,"L  LIST: ",0
panel_list_color: .byte "COLOR (LST)",13,0
panel_list_plain: .byte "PLAIN",13,0
panel_boot_label: .byte "B  BOOT: ",0
panel_boot_blue: .byte "BLUE",13,0
panel_boot_black: .byte "BLACK",13,0
panel_option_controls:
    .byte 13,"S  SAVE    X  BACK",13,13,"BOOT COLOR APPLIES",13,"AFTER RESTART",13,0

panel_text_settings:
    ldx screen_mode
@redraw:
    phx
    jsr panel_clear_form
    jsr panel_title
    panel_text panel_screen_options
    plx
    phx
    jsr panel_size
    jsr panel_cr
    plx
@key:
    phx
    jsr panel_wait_key
    plx
    cmp #'N'
    beq @next
    cmp #'P'
    beq @previous
    cmp #'A'
    beq @apply
    cmp #'S'
    beq @save
    cmp #'X'
    beq @back
    cmp #27
    beq @back
    cmp #3
    bne @key
@back:
    rts
@next:
    inx
    cpx #12
    bcc @redraw
    ldx #0
    bra @redraw
@previous:
    dex
    bpl @redraw
    ldx #11
    bra @redraw
@apply:
    txa
    clc
    jmp panel_screen
@save:
    txa
    jmp panel_save_ui

panel_save_ui:
    jsr panel_save
panel_save_result:
    php
    jsr panel_clear_form
    jsr panel_title
    plp
    bcs @failed
    panel_text panel_saved
    jmp panel_ack
@failed:
    panel_text panel_save_error
    jmp panel_ack

panel_size:
    jsr panel_dimensions
    phy
    jsr panel_decimal
    lda #'X'
    jsr panel_putc
    pla
    jmp panel_decimal

; A in 0..99. Padded for clock fields, unpadded for text dimensions.
panel_decimal:
    cmp #10
    bcc panel_digit
panel_two_digits:
    ldx #0
@ten:
    cmp #10
    bcc @ones
    sbc #10
    inx
    bra @ten
@ones:
    pha
    txa
    jsr panel_digit
    pla
panel_digit:
    ora #'0'
    jmp panel_putc

panel_clock:
    jsr panel_clear_form
    jsr panel_title
    panel_text panel_clock_options
    jsr panel_clock_get
    bcs @missing
    panel_text panel_century
    lda $02
    sec
    sbc #100
    jsr panel_two_digits
    lda #'-'
    jsr panel_putc
    lda $03
    jsr panel_two_digits
    lda #'-'
    jsr panel_putc
    lda $04
    jsr panel_two_digits
    jsr panel_cr
    lda $05
    jsr panel_two_digits
    lda #':'
    jsr panel_putc
    lda $06
    jsr panel_two_digits
    lda #':'
    jsr panel_putc
    lda $07
    jsr panel_two_digits
    panel_text panel_day
    lda $09
    jsr panel_digit
    jsr panel_cr
    panel_text panel_clock_set_text
    jsr panel_wait_key
    cmp #'E'
    bne @back
    jsr panel_time_input
    bcs @back
    jsr panel_clock_set
    bcs @missing
    bra panel_clock
@missing:
    panel_text panel_clock_missing
    jmp panel_ack
@back:
    rts

; Temporarily holds typed digits. SET only runs after Return and after
; validating the calendar, including February in 2000 through 2099.
menu_digits = save_scratch
panel_time_input:
    panel_text panel_clock_format
    ldx #0
@key:
    phx
    jsr panel_wait_key
    plx
    cmp #27
    jeq @cancel
    cmp #3
    jeq @cancel
    cmp #13
    beq @submit
    cmp #$14
    beq @erase
    cmp #'0'
    bcc @key
    cmp #'9'+1
    bcs @key
    cpx #13
    beq @key
    pha
    jsr panel_putc
    pla
    and #15
    sta menu_digits,x
    inx
    bra @key
@erase:
    cpx #0
    beq @key
    dex
    dec screen_column
    lda #' '
    jsr panel_putc
    dec screen_column
    bra @key
@submit:
    cpx #13
    bne @bad
    ldy #0
    ldx #0
@pack:
    lda menu_digits,x
    asl
    sta $02,y
    asl
    asl
    adc $02,y
    adc menu_digits+1,x
    sta $02,y
    inx
    inx
    iny
    cpy #6
    bne @pack
    lda $02
    clc
    adc #100
    sta $02
    ldx $03
    beq @bad
    cpx #13
    bcs @bad
    lda $04
    beq @bad
    ldy panel_month_limit-1,x
    cpx #2
    bne @day
    lda $02
    and #3
    bne @day
    iny
@day:
    tya
    cmp $04
    bcc @bad
    lda $05
    cmp #24
    bcs @bad
    lda $06
    cmp #60
    bcs @bad
    lda $07
    cmp #60
    bcs @bad
    lda menu_digits+12
    beq @bad
    cmp #8
    bcs @bad
    sta $09
    stz $08
    clc
    rts
@bad:
    jsr panel_cr
    panel_text panel_bad_date
    jsr panel_ack
@cancel:
    sec
    rts

panel_month_limit: .byte 31,28,31,30,31,30,31,31,30,31,30,31

panel_video:
    jsr panel_clear_form
    jsr panel_title
    panel_text panel_video_options
    ldx #7
@active:
    lda panel_signals,x
    cmp console_signal
    beq @active_found
    dex
    bpl @active
@active_found:
    inx
    txa
    jsr panel_digit
    jsr panel_cr
@choice:
    jsr panel_wait_key
    cmp #'X'
    beq @cancel
    cmp #27
    beq @cancel
    cmp #3
    beq @cancel
    cmp #'1'
    bcc @choice
    cmp #'8'+1
    bcs @choice
    sec
    sbc #'1'
    tax
    lda panel_signals,x
    pha
    panel_text panel_keep
    pla
    ldx console_signal
    phx
    jsr panel_apply_signal
    lda basic_jiffy
    pha
@preview:
    jsr panel_poll_clock
    jsr panel_key
    cmp #'Y'
    beq @accept
    cmp #'N'
    beq @revert
    cmp #27
    beq @revert
    cmp #3
    beq @revert
    ; Shorter than the 8-bit tick wrap. The subtraction also handles
    ; a timer wrap between the start of the preview and its deadline.
    tsx
    lda basic_jiffy
    sec
    sbc $0101,x
    cmp #180
    bcc @preview
@revert:
    pla
    pla
    jmp panel_apply_signal
@accept:
    pla
    pla
@cancel:
    rts

panel_apply_signal:
    sta console_signal
    php
    sei
    stz $9f25
    lda $9f29
    and #$70
    ora console_signal
    sta $9f29
    plp
    rts

; VGA, NTSC, NTSC 240p, mono NTSC, and RGB15 sync/scan options.
panel_signals: .byte $01,$02,$0a,$06,$03,$07,$0b,$0f

panel_info:
    jsr panel_clear_form
    jsr panel_title
    panel_text panel_info_text
    ldy #$30
@read:
    ldx #$42
    jsr panel_i2c_read
    bcs @unknown
    phy
    jsr panel_hex
    ply
    iny
    cpy #$33
    beq @done
    lda #'.'
    jsr panel_putc
    bra @read
@unknown:
    lda #'?'
    jsr panel_putc
@done:
    jsr panel_cr
    jmp panel_ack

panel_hex:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr @digit
    pla
    and #15
@digit:
    cmp #10
    jcc panel_digit
    adc #'A'-11
    jmp panel_putc

; Center a fixed-width form within any supported text viewport.
panel_clear_form:
    jsr panel_clear
    lda screen_height
    sec
    sbc #15
    lsr
    sta screen_row
    bra panel_left
panel_putc:
    cmp #13
    bne panel_character
    jsr panel_console_putc
panel_left:
    lda screen_width
    sec
    sbc #20
    lsr
    sta screen_column
    rts
panel_character:
    jmp panel_console_putc

panel_cr:
    lda #13
    jmp panel_putc
panel_display_key = $84
panel_wait_key:
    jsr panel_poll_clock
    lda #key_profile_pending
    trb key_profile
    jsr panel_key
    bit key_profile
    bvs @display
    cmp #0
    beq panel_wait_key
    cmp #$8a
    beq @done
    cmp #$91
    beq @done
    cmp #$9d
    beq @done
    ; Accept upper/lower letter encodings for keyboard maps with case.
    and #$7f
    cmp #'a'
    bcc :+
    cmp #'z'+1
    bcs :+
    and #$df
:
@done:
    rts
@display:
    lda #panel_display_key
    rts
panel_ack:
    panel_text panel_key_text
    jmp panel_wait_key

; This zero-page pointer is already scratch for file overlays. Console
; output preserves Y and uses its own VRAM address state.
panel_accent_on = 1
panel_accent_off = 2

; Inline accent controls mark shortcuts in the settings forms. Leave the
; caller's console colors in place outside of the highlighted cells.
panel_print:
    stx save_src
    sty save_src+1
    lda console_attribute
    pha
    ldy #0
@char:
    lda (save_src),y
    beq @done
    cmp #panel_accent_on
    beq @accent
    cmp #panel_accent_off
    beq @normal
    jsr panel_putc
@next:
    iny
    bra @char
@accent:
    lda #$30
    sta console_attribute
    bra @next
@normal:
    pla
    pha
    sta console_attribute
    bra @next
@done:
    pla
    sta console_attribute
    rts

panel_title_text: .byte " SANCTUM SETTINGS ",0
panel_home_keys: .byte "TGPVRISX"
panel_home_keys_end:
panel_home_options:
    .byte 13," ",panel_accent_on," T ",panel_accent_off," TEXT DISPLAY",13
    .byte " ",panel_accent_on," G ",panel_accent_off," SCREEN GEOMETRY",13
    .byte " ",panel_accent_on," P ",panel_accent_off," STARTUP PROFILE",13
    .byte " ",panel_accent_on," V ",panel_accent_off," VIDEO SIGNAL",13
    .byte " ",panel_accent_on," R ",panel_accent_off," REAL-TIME CLOCK",13
    .byte " ",panel_accent_on," I ",panel_accent_off," SYSTEM INFO",13
    .byte " ",panel_accent_on," S ",panel_accent_off," BASIC SETTINGS",13
    .byte " ",panel_accent_on," X ",panel_accent_off," BACK TO BASIC",13
    .byte 13,"STARTUP: ",0
panel_current: .byte "CURRENT: ",0
panel_profile_heading: .byte 13,"RTC STARTUP PROFILE",13,0
panel_profile_zero: .byte " ",panel_accent_on," 0 ",panel_accent_off," PROFILE 0 ",0
panel_profile_one: .byte " ",panel_accent_on," 1 ",panel_accent_off," PROFILE 1 ",0
panel_profile_hint: .byte 13,"ENTER TO ACTIVATE",13,"ESC TO GO BACK",13,13,"ACTIVE: ",0
panel_profile_error: .byte "PROFILE UNAVAILABLE",13,0
panel_screen_options:
    .byte 13,"TEXT DISPLAY",13,"N/P  NEXT/PREVIOUS",13
    .byte "A    APPLY NOW",13,"S    SAVE FOR BOOT",13,"X    BACK",13,13
    .byte "SELECTED: ",0
panel_saved: .byte "STARTUP SAVED",13,0
panel_save_error: .byte "SETTINGS NOT SAVED",13,"CHECK RTC NVRAM",13,0
panel_clock_options: .byte 13,"REAL-TIME CLOCK",13,0
panel_century: .byte "20",0
panel_day: .byte "  DAY ",0
panel_clock_set_text: .byte 13,"E  EDIT   X  BACK",13,0
panel_clock_missing: .byte "RTC UNAVAILABLE",13,0
panel_clock_format: .byte "YYMMDDHHMMSSW",13,"W = WEEKDAY 1-7",13,"ENTER SETS, ESC BACK",13,0
panel_bad_date: .byte "INVALID DATE/TIME",13,0
panel_video_options:
    .byte 13,"VIDEO SIGNAL",13,"1  VGA",13,"2  NTSC",13,"3  NTSC 240P",13
    .byte "4  NTSC MONO",13,"5  RGB15 CSYNC",13,"6  RGB15 H/V",13
    .byte "7  RGB15 CSYNC 240P",13,"8  RGB15 H/V 240P",13,"X  BACK",13,"ACTIVE: ",0
panel_keep: .byte "Y TO KEEP SIGNAL",13,"REVERTS IN 3 SEC",13,0
panel_info_text: .byte 13,"OBSIDIAN ROM R",OBSIDIAN_ROM_REVISION,13,"SMC HEX: ",0
panel_key_text: .byte "PRESS A KEY",13,0


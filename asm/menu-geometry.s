; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Each axis uses three bytes: scale, start and stop. The foreground form
; borrows the file overlay's scratch RAM, mutually exclusive with file I/O.
geometry_flag = save_scratch+14
geometry_saved_flag = save_scratch+15
geometry_saved = save_scratch+16
geometry_live = geometry_saved+6
geometry_scale = geometry_live
geometry_start = geometry_live+1
geometry_stop = geometry_live+2
geometry_base = geometry_live+6
geometry_base_scale = geometry_base
geometry_base_span = geometry_base+1
geometry_target = geometry_base+6
geometry_low = geometry_target+1
geometry_high = geometry_target+2
geometry_span = geometry_target+3
geometry_near = geometry_target+4
.assert geometry_near < panel_pick_row, error, "Geometry workspace exceeds overlay scratch"

.segment "BANNEX"
; Reuse the text console's canonical dimensions. An adjusted window is
; a display-only preview: text-map dimensions and scale tables stay intact.
geometry_get_base_rom:
    ldx screen_mode
geometry_mode_base_rom:
    lda console_hscale,x
    sta geometry_base_scale
    lda console_window_width,x
    sta geometry_base_span
    lda console_vscale,x
    sta geometry_base_scale+3
    lda console_window_height,x
    sta geometry_base_span+3
    rts

.segment "FONTS"
rom_gate geometry_get_base, geometry_get_base_rom, 12
rom_gate geometry_position, console_position, 0

panel_geometry:
    jsr geometry_get_base
    jsr geometry_read
    lda geometry_flag
    sta geometry_saved_flag
    ldx #5
@save:
    lda geometry_live,x
    sta geometry_saved,x
    dex
    bpl @save
    jsr panel_clear_form
    jsr geometry_frame
    lda #3
    ldx #geometry_item_keys_end-geometry_item_keys
    jsr panel_picker_start
    jsr panel_title
    panel_text geometry_options
@choice:
    jsr geometry_status
    jsr panel_picker_key
    cmp #13
    bne :+
    lda geometry_item_keys,x
:
    cmp #'M'
    beq @select_move
    cmp #'Z'
    beq @select_size
    cmp #'B'
    beq @save_boot
    ldx #geometry_keys_end-geometry_keys-1
@match:
    cmp geometry_keys,x
    beq @found
    dex
    bpl @match
    bra @choice
@found:
    cmp #'X'
    beq @keep
    cmp #27
    beq @cancel
    cmp #3
    beq @cancel
    cpx #4
    bcs @dispatch
    lda panel_pick_selected
    cmp #2
    bcs @choice          ; WASD applies only to Move and Size.
@dispatch:
    txa
    asl
    tax
    jsr @action
    jsr geometry_write
    bra @choice
@action:
    jmp (geometry_actions,x)
@select_move:
    ldx #0
    bra @select
@select_size:
    ldx #1
@select:
    jsr panel_picker_select
    bra @choice
@save_boot:
    lda screen_mode
    jmp panel_save_ui
@cancel:
    lda geometry_saved_flag
    sta geometry_flag
    ldx #5
@restore:
    lda geometry_saved,x
    sta geometry_live,x
    dex
    bpl @restore
    jmp geometry_write
@keep:
    rts

geometry_status:
    jsr panel_left
    lda panel_pick_row
    clc
    adc #9
    sta screen_row
    lda geometry_flag
    beq @off
    panel_text geometry_enabled
    rts
@off:
    panel_text geometry_disabled
    rts
geometry_enabled: .byte "CRT-SAFE: ON ",0
geometry_disabled: .byte "CRT-SAFE: OFF",0

; Mark both ends of the visible text viewport for overscan checks.
geometry_frame:
    lda console_attribute
    pha
    lda screen_row
    pha
    lda #$60
    sta console_attribute
    stz screen_row
    jsr geometry_rule
    lda screen_height
    dec
    sta screen_row
    jsr geometry_rule
    pla
    bne :+
    inc
:
    sta screen_row
    pla
    sta console_attribute
    jmp panel_left

geometry_rule:
    stz screen_column
    jsr geometry_position
    ldx screen_width
    lda #' '
    ldy console_attribute
@tile:
    sta $9f23
    sty $9f23
    dex
    bne @tile
    rts

geometry_item_keys: .byte "MZCRBX",27
geometry_item_keys_end:
geometry_options:
    .byte 13,"SCREEN GEOMETRY",13
    .byte " ",panel_accent_on," M ",panel_accent_off," MOVE POSITION",13
    .byte " ",panel_accent_on," Z ",panel_accent_off," CHANGE SIZE",13
    .byte " ",panel_accent_on," C ",panel_accent_off," CRT-SAFE",13
    .byte " ",panel_accent_on," R ",panel_accent_off," MODE DEFAULT",13
    .byte " ",panel_accent_on," B ",panel_accent_off," SAVE FOR BOOT",13
    .byte " ",panel_accent_on," X ",panel_accent_off," KEEP CHANGES",13
    .byte " ",panel_accent_on,"ESC",panel_accent_off," CANCEL",13
    .byte 13,"WASD AT MOVE/SIZE",13,0

geometry_keys: .byte "ADWSCR",$8a,'X',27,3
geometry_keys_end:
geometry_actions:
    .word geometry_left, geometry_right, geometry_up, geometry_down
    .word geometry_preset, geometry_default, geometry_toggle_preset
.assert *-geometry_actions = 2*(geometry_keys_end-geometry_keys-3), error, "Geometry actions mismatch"

; Indexed by the axis offset, 0 horizontal and 3 vertical. Limits use
; VERA units of four pixels horizontally and two pixels vertically.
geometry_canvas: .byte 160,0,0,240
geometry_crt_limit: .byte 128,0,0,200

geometry_left:
    lda panel_pick_selected
    bne geometry_narrower
    ldx #0
    bra geometry_move_back
geometry_up:
    lda panel_pick_selected
    bne geometry_taller
    ldx #3
geometry_move_back:
    lda geometry_start,x
    beq geometry_move_done
    dec geometry_start,x
    dec geometry_stop,x
    stz geometry_flag
geometry_move_done:
    rts
geometry_right:
    lda panel_pick_selected
    bne geometry_wider
    ldx #0
    bra geometry_move_forward
geometry_down:
    lda panel_pick_selected
    bne geometry_shorter
    ldx #3
geometry_move_forward:
    lda geometry_stop,x
    cmp geometry_canvas,x
    bcs geometry_move_done
    inc geometry_start,x
    inc geometry_stop,x
    stz geometry_flag
    rts

geometry_wider:
    ldx #0
    bra geometry_expand
geometry_taller:
    ldx #3
geometry_expand:
    lda geometry_base_scale,x
    lsr
    lsr
    sta geometry_target
    lda geometry_base_scale,x
    sec
    sbc geometry_target
    sta geometry_target
    lda geometry_scale,x
    sec
    sbc #1
    bcc geometry_move_done
    cmp geometry_target
    bcc geometry_move_done
    jmp geometry_resize

geometry_narrower:
    ldx #0
    bra geometry_shrink
geometry_shorter:
    ldx #3
geometry_shrink:
    lda geometry_base_scale,x
    lsr
    clc
    adc geometry_base_scale,x
    sta geometry_target
    lda geometry_scale,x
    inc
    beq geometry_move_done
    cmp geometry_target
    jcc geometry_resize
    jeq geometry_resize
    rts

geometry_quick_preset:
    jsr geometry_get_base
    jsr geometry_read
    jsr geometry_toggle_preset
    jmp geometry_write

; Track the preset explicitly even in modes whose default already fits.
geometry_toggle_preset:
    lda geometry_flag
    bne geometry_default
geometry_preset:
    jsr geometry_default
    ldx #0
    jsr geometry_safe_axis
    ldx #3
    jsr geometry_safe_axis
    lda #1
    sta geometry_flag
    rts
geometry_safe_axis:
    lda geometry_stop,x
    sec
    sbc geometry_start,x
    cmp geometry_crt_limit,x
    bcc @done
    beq @done
    lda geometry_scale,x
    inc
    jsr geometry_resize
    bra geometry_safe_axis
@done:
    rts

geometry_default:
    stz geometry_flag
    ldx #0
    jsr geometry_center
    ldx #3
geometry_center:
    lda geometry_base_scale,x
    sta geometry_scale,x
    ldy geometry_base_span,x
    lda geometry_canvas,x
    lsr
    jmp geometry_place

; A = new source/output scale. Span = floor(default span * default
; scale / new scale). Round inward to avoid showing the next tile.
; Reject expansions that would exceed the visible raster.
geometry_resize:
    jsr geometry_fit
    bcs @done
    stz geometry_flag
    lda geometry_target
    sta geometry_scale,x
    lda geometry_stop,x
    sec
    sbc geometry_start,x
    lsr
    clc
    adc geometry_start,x
    jmp geometry_place
@done:
    rts

; Return the viewport span in Y, or carry set if it exceeds the raster.
geometry_fit:
    sta geometry_target
    stz geometry_low
    lda geometry_base_span,x
    ldy geometry_base_scale,x
    cpy #128
    beq @half
    cpy #64
    beq @quarter
    lsr
    ror geometry_low
@quarter:
    lsr
    ror geometry_low
@half:
    lsr
    ror geometry_low
    sta geometry_high
    ldy #0
@divide:
    lda geometry_high
    bne @subtract
    lda geometry_low
    cmp geometry_target
    bcc @fit
@subtract:
    tya
    cmp geometry_canvas,x
    beq @oversized
    lda geometry_low
    sec
    sbc geometry_target
    sta geometry_low
    bcs :+
    dec geometry_high
:
    iny
    bra @divide
@fit:
    clc
    rts
@oversized:
    sec
    rts

; A = old center in VERA units, Y = new span. Clamp the leading edge to
; 0 .. raster-span. Returning the matching opposite edge preserves size.
geometry_place:
    sty geometry_span
    sta geometry_near
    tya
    lsr
    sta geometry_target
    lda geometry_near
    sec
    sbc geometry_target
    bcs :+
    lda #0
:
    sta geometry_near
    lda geometry_canvas,x
    sec
    sbc geometry_span
    cmp geometry_near
    bcc :+
    lda geometry_near
:
    sta geometry_start,x
    clc
    adc geometry_span
    sta geometry_stop,x
    rts

; Change only the six public DC registers. Keep the DC bank, address
; port selection, border index, layers and video signal from the caller.
geometry_read:
    lda console_crt_safe
    sta geometry_flag
    php
    sei
    lda $9f25
    pha
    and #1
    sta $9f25
    lda $9f2a
    sta geometry_scale
    lda $9f2b
    sta geometry_scale+3
    lda $9f25
    ora #2
    sta $9f25
    lda $9f29
    sta geometry_start
    lda $9f2a
    sta geometry_stop
    lda $9f2b
    sta geometry_start+3
    lda $9f2c
    sta geometry_stop+3
    pla
    sta $9f25
    plp
    rts

geometry_write:
    lda geometry_flag
    sta console_crt_safe
    php
    sei
    lda $9f25
    pha
    and #1
    sta $9f25
    lda geometry_scale
    sta $9f2a
    lda geometry_scale+3
    sta $9f2b
    lda $9f25
    ora #2
    sta $9f25
    lda geometry_start
    sta $9f29
    lda geometry_stop
    sta $9f2a
    lda geometry_start+3
    sta $9f2b
    lda geometry_stop+3
    sta $9f2c
    pla
    sta $9f25
    plp
    rts

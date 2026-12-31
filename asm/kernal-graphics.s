; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Public GRAPH arguments use zero-page registers starting at $02.
graph_r0 = $02
graph_stroke = $b660
graph_fill = $b661
graph_background = $b662
graph_window_origin = $ac1a  ; word x, word y
graph_window_end = $ac1e     ; word exclusive x, word exclusive y
graph_window_active = $ac22

dos_bank0_gate graph_init, graph_init_guard, graph_init_call, graph_init_rom, 8, 0
dos_bank0_gate graph_clear, graph_clear_guard, graph_clear_call, graph_clear_rom, 8, 0
dos_bank0_gate graph_colors, graph_colors_guard, graph_colors_call, graph_colors_rom, 8, 0
dos_bank0_gate graph_line, graph_line_guard, graph_line_call, graph_line_rom, 8, 0
dos_bank0_gate graph_rect, graph_rect_guard, graph_rect_call, graph_rect_rom, 8, 0
dos_bank0_gate graph_move_rect, graph_move_guard, graph_move_call, graph_move_rect_rom, 8, 0
dos_bank0_gate graph_draw_image, graph_image_guard, graph_image_call, graph_image_rom, 8, 1
dos_bank0_gate graph_oval, graph_oval_guard, graph_oval_call, graph_oval_rom, 8, 0
dos_bank0_gate graph_set_window, graph_set_window_guard, graph_set_window_call, graph_set_window_rom, 8, 0
dos_bank0_gate graph_set_font, graph_set_font_guard, graph_set_font_call, graph_set_font_rom, 12, 1
dos_bank0_gate graph_get_char_size, graph_size_guard, graph_size_call, graph_get_char_size_rom, 12, 0
dos_bank0_gate graph_put_char, graph_put_char_guard, graph_put_char_call, graph_put_char_rom, 12, 0

.segment "GRAPH_JUMPS"
    jmp graph_init
    jmp graph_clear
    jmp graph_set_window
    jmp graph_colors
    jmp graph_line
    jmp graph_rect
    jmp graph_move_rect
    jmp graph_oval
    jmp graph_draw_image
    jmp graph_set_font
    jmp graph_get_char_size
    jmp graph_put_char

.segment "BASIC_GRAPH_JUMPS"
    jmp graph_init_from_basic
    jmp graph_clear_from_basic
    jmp graph_window_from_basic
    jmp graph_colors_from_basic
    jmp graph_line_from_basic
    jmp graph_rect_from_basic
    jmp graph_move_from_basic
    jmp graph_oval_from_basic
    jmp graph_image_from_basic
    jmp graph_font_from_basic
    jmp graph_size_from_basic
    jmp graph_put_char_from_basic

.segment "BASIC_SCREEN_MODE"
    jmp screen_mode_from_basic

.segment "BASIC_CORE"
rom_gate graph_font_from_basic, graph_set_font_guard, 12
.segment "BASIC_CORE"
rom_gate graph_image_from_basic, graph_image_guard, 12
.segment "BASIC_CORE"
rom_gate graph_oval_from_basic, graph_oval_guard, 12
rom_gate graph_window_from_basic, graph_set_window_guard, 12
rom_gate graph_size_from_basic, graph_size_guard, 12
rom_gate graph_put_char_from_basic, graph_put_char_guard, 12
.segment "BASIC_CORE"
rom_gate graph_init_from_basic, graph_init_guard, 12
rom_gate graph_clear_from_basic, graph_clear_guard, 12
rom_gate graph_colors_from_basic, graph_colors_guard, 12
rom_gate graph_line_from_basic, graph_line_guard, 12
rom_gate graph_move_from_basic, graph_move_guard, 12
rom_gate graph_rect_from_basic, graph_rect_guard, 12
rom_gate screen_mode_from_basic, native_screen_mode_guard, 12

.segment "GRAPHICS_CORE"
graph_init_rom:
    ; Set up the default VERA bitmap without changing Layer 1.
    lda graph_r0
    ora graph_r0+1
    bne @done
    jsr fb_init_rom
    lda #1
    sta graph_stroke
    sta graph_fill
    stz graph_background
    stz graph_char_style
    stz graph_font_base
    stz graph_font_base+1
    stz graph_window_active
@done:
    rts

fb_init_rom:
    stz $9f25
    lda #7
    sta $9f2d
    stz $9f2e
    stz $9f2f
    stz $9f30
    stz $9f31
    stz $9f32
    stz $9f33
    lda #$10
    tsb $9f29
    rts

graph_colors_rom:
    sta graph_stroke
    stx graph_fill
    sty graph_background
    rts

graph_set_window_rom:
    ldx #7
    lda #0
@check:
    ora graph_r0,x
    dex
    bpl @check
    cmp #0
    beq @reset
    lda #1
    sta graph_window_active
    ldx #0
@axis:
    lda graph_r0+1,x
    cmp graph_limits+1,x
    bcc @origin
    bne @outside
    lda graph_r0,x
    cmp graph_limits,x
    bcs @outside
@origin:
    lda graph_r0,x
    sta graph_window_origin,x
    lda graph_r0+1,x
    sta graph_window_origin+1,x
    clc
    lda graph_r0,x
    adc graph_r0+4,x
    tay
    lda graph_r0+1,x
    adc graph_r0+5,x
    bcs @cap
    cmp graph_limits+1,x
    bcc @end
    bne @cap
    tya
    cmp graph_limits,x
    lda graph_limits+1,x
    bcc @end
@cap:
    lda graph_limits,x
    tay
    lda graph_limits+1,x
@end:
    sta graph_window_end+1,x
    tya
    sta graph_window_end,x
    bra @next
@outside:
    lda graph_limits,x
    sta graph_window_origin,x
    sta graph_window_end,x
    lda graph_limits+1,x
    sta graph_window_origin+1,x
    sta graph_window_end+1,x
@next:
    inx
    inx
    cpx #4
    bne @axis
    rts
@reset:
    stz graph_window_active
    rts

graph_limits: .word 320,240

graph_clear_rom:
    lda graph_window_active
    bne graph_clear_window_rom
    stz $9f25
    stz $9f20
    stz $9f21
    lda #$10
    sta $9f22
    lda graph_background
    ldx #0
    ldy #0
@lower:
    sta $9f23
    iny
    bne @lower
    dex
    bne @lower
    ldx #44
@upper:
    sta $9f23
    iny
    bne @upper
    dex
    bne @upper
    rts

graph_clear_window_rom:
    sec
    lda graph_window_end
    sbc graph_window_origin
    sta graph_clear_width
    lda graph_window_end+1
    sbc graph_window_origin+1
    sta graph_clear_width+1
    ora graph_clear_width
    beq @done
    lda graph_window_origin
    sta bitmap_x0
    lda graph_window_origin+1
    sta bitmap_x0+1
    lda graph_window_origin+2
    sta bitmap_y0
@row:
    lda bitmap_y0
    cmp graph_window_end+2
    bcs @done
    jsr bitmap_row_address
    ldy graph_clear_width+1
    ldx graph_clear_width
    beq @page
    lda graph_background
@tail:
    sta $9f23
    dex
    bne @tail
@page:
    cpy #0
    beq @next
    lda graph_background
@pixel:
    sta $9f23
    inx
    bne @pixel
@next:
    inc bitmap_y0
    bra @row
@done:
    rts

graph_clear_width = $ac24

graph_copy_coordinates:
    ldx #7
@copy:
    lda graph_r0,x
    sta bitmap_args,x
    dex
    bpl @copy
    lda #8
    sta bitmap_count
    rts

graph_line_rom:
    php
    cld
    jsr graph_copy_coordinates
    lda #1
    sta bitmap_kind
    lda graph_stroke
    sta bitmap_color
    jsr bitmap_draw
    plp
    rts

graph_rect_rom:
    lda #2                  ; Frame outline
    bra graph_bounded_shape

graph_oval_rom:
    lda #4                  ; Ring outline

graph_bounded_shape:
    phx
    phy
    php
    cld
    pha
    bcc @outline
    jsr graph_shape_coordinates
    bcs @done
    pla
    pha
    cmp #4
    bne @rect_fill
    lda #3                  ; Filled oval
    bra @fill
@rect_fill:
    lda #0                  ; Filled rectangle
@fill:
    sta bitmap_kind
    lda graph_fill
    sta bitmap_color
    jsr bitmap_draw
@outline:
    jsr graph_shape_coordinates
    bcs @done
    pla
    pha
    sta bitmap_kind
    lda graph_stroke
    sta bitmap_color
    jsr bitmap_draw
@done:
    pla
    plp
    ply
    plx
    rts

; Convert origin and dimensions to inclusive corners. Reject empty and
; offscreen origins, and cap an overflowing extent at the bitmap edge.
graph_shape_coordinates:
    jsr graph_copy_coordinates
    lda bitmap_x1
    ora bitmap_x1+1
    beq @outside
    lda bitmap_y1
    ora bitmap_y1+1
    beq @outside
    lda bitmap_x0+1
    cmp #1
    bcc @y
    bne @outside
    lda bitmap_x0
    cmp #64
    bcs @outside
@y:
    lda bitmap_y0+1
    bne @outside
    lda bitmap_y0
    cmp #240
    bcs @outside
    ldx #0
    jsr graph_shape_extent
    bcs @cap_x
    lda bitmap_x1+1
    cmp #1
    bcc @height
    bne @cap_x
    lda bitmap_x1
    cmp #64
    bcc @height
@cap_x:
    lda #<319
    sta bitmap_x1
    lda #>319
    sta bitmap_x1+1
@height:
    ldx #2
    jsr graph_shape_extent
    bcs @cap_y
    lda bitmap_y1+1
    bne @cap_y
    lda bitmap_y1
    cmp #240
    bcc @inside
@cap_y:
    lda #239
    sta bitmap_y1
    stz bitmap_y1+1
@inside:
    clc
    rts
@outside:
    sec
    rts

graph_shape_extent:
    lda bitmap_args+4,x
    bne :+
    dec bitmap_args+5,x
:
    dec bitmap_args+4,x
    clc
    lda bitmap_args,x
    adc bitmap_args+4,x
    sta bitmap_args+4,x
    lda bitmap_args+1,x
    adc bitmap_args+5,x
    sta bitmap_args+5,x
    rts

; Image scratch is in system RAM. The indirect source pointer stays in
; zero page so a read can select the caller's RAM bank temporarily.
graph_image_row = $ac26
graph_image_width = $ac28
graph_image_rows = $ac2a
graph_image_read = string_pointer

graph_image_rom:
    php
    phx
    phy
    lda disk_transfer_bank
    pha
    cld
    lda graph_r0+3
    jne @done
    lda graph_r0+2
    cmp #240
    jcs @done
    sta bitmap_y0
    lda #240
    sec
    sbc graph_r0+2
    ldx graph_r0+9
    bne @height
    cmp graph_r0+8
    bcc @height
    lda graph_r0+8
@height:
    jeq @done
    sta graph_image_rows

    ; Visible width is min(source width, 320 - x).
    lda #<320
    sec
    sbc graph_r0
    tay
    lda #>320
    sbc graph_r0+1
    jcc @done
    cmp graph_r0+7
    bcc @width
    bne @source_width
    tya
    cmp graph_r0+6
    lda graph_r0+7
    bcc @width
@source_width:
    ldy graph_r0+6
    lda graph_r0+7
@width:
    sty graph_image_width
    sta graph_image_width+1
    ora graph_image_width
    jeq @done

    lda graph_r0
    sta bitmap_x0
    lda graph_r0+1
    sta bitmap_x0+1
    lda graph_r0+4
    sta graph_image_row
    lda graph_r0+5
    sta graph_image_row+1
    cmp #$c0
    jcs @done
@row:
    ; Retain the start bank separately from the visible pixel cursor.
    lda disk_transfer_bank
    pha
    jsr bitmap_row_address
    lda graph_image_row
    sta graph_image_read
    lda graph_image_row+1
    sta graph_image_read+1
    ; For a row inside a single window, select the bank once and
    ; stream via indexed reads. Never touch bank-zero state while mapped.
    lda graph_image_width+1
    bne @scalar
    lda graph_image_read+1
    cmp #$a0
    bcc @scalar
    cmp #$bf
    bcc @fast
    bne @scalar
    lda graph_image_read
    clc
    adc graph_image_width
    bcc @fast
    bne @scalar
@fast:
    lda graph_image_width
    lsr
    lsr
    lsr
    tax
    lda graph_image_width
    and #7
    tay
    lda disk_transfer_bank
    php
    sei
    sta $00
    tya
    ldy #0
    cmp #0
    beq @chunks
@prefix:
    pha
    lda (graph_image_read),y
    sta $9f23
    iny
    pla
    dec
    bne @prefix
@chunks:
    cpx #0
    beq @restore
@group:
    .repeat 8
        lda (graph_image_read),y
        sta $9f23
        iny
    .endrepeat
    dex
    bne @group
@restore:
    stz $00
    plp
    bra @row_done
@scalar:
    ldx graph_image_width
    ldy graph_image_width+1
    cpx #0
    bne @pixel
    dey
@pixel:
    lda graph_image_read+1
    cmp #$9f
    bcc @fixed
    beq @abort_row
    cmp #$c0
    bcs @abort_row
    lda disk_transfer_bank
    sta $00
    lda (graph_image_read)
    stz $00
    bra @write
@fixed:
    lda (graph_image_read)
@write:
    sta $9f23
    inc graph_image_read
    bne @count
    inc graph_image_read+1
    lda graph_image_read+1
    cmp #$c0
    bne @count
    lda #$a0
    sta graph_image_read+1
    inc disk_transfer_bank
@count:
    dex
    bne @pixel
    dey
    bpl @pixel
@row_done:
    pla
    sta disk_transfer_bank
    dec graph_image_rows
    jeq @done
    inc bitmap_y0
    clc
    lda graph_image_row
    adc graph_r0+6
    sta graph_image_row
    lda graph_image_row+1
    adc graph_r0+7
    sta graph_image_row+1
    ; Advance by full source stride, even for clipped rows.
    bcs @wrapped
@normalize:
    cmp #$c0
    jcc @row
@wrapped:
    inc disk_transfer_bank
    sec
    sbc #$20
    sta graph_image_row+1
    bcc @wrapped
    bra @normalize
@abort_row:
    pla
@done:
    pla
    sta disk_transfer_bank
    ply
    plx
    plp
    rts

.segment "GRAPHICS_CORE"
graph_move_width = $ac52
graph_move_height = $ac54
graph_move_x_offset = $ac56
graph_move_row = $ac58
graph_move_rows_left = $ac59
graph_move_x_decrement = $ac5a
graph_move_y_step = $ac5b

graph_move_rect_rom:
    php
    cld
    ldx #0
    jsr graph_move_clip
    jcc @done
    ldx #2
    jsr graph_move_clip
    jcc @done

    stz graph_move_x_offset
    stz graph_move_x_offset+1
    stz graph_move_x_decrement
    lda graph_r0
    cmp graph_r0+4
    lda graph_r0+1
    sbc graph_r0+5
    bcs @vertical
    lda graph_move_width
    sec
    sbc #1
    sta graph_move_x_offset
    lda graph_move_width+1
    sbc #0
    sta graph_move_x_offset+1
    lda #8
    sta graph_move_x_decrement

@vertical:
    lda graph_move_height
    sta graph_move_rows_left
    stz graph_move_row
    lda #1
    sta graph_move_y_step
    lda graph_r0+2
    cmp graph_r0+6
    bcs @row
    lda graph_move_height
    dec
    sta graph_move_row
    lda #$ff
    sta graph_move_y_step

@row:
    stz $9f25
    ldx #0
    jsr graph_move_address
    lda #1
    sta $9f25
    ldx #4
    jsr graph_move_address
    ldx graph_move_width
    ldy graph_move_width+1
    bne @high_count
    bra @pixel
@high_count:
    cpx #0
    bne @pixel
    dey
@pixel:
    lda $9f23
    sta $9f24
    dex
    bne @pixel
    dey
    bpl @pixel
    clc
    lda graph_move_row
    adc graph_move_y_step
    sta graph_move_row
    dec graph_move_rows_left
    bne @row
    stz $9f25
@done:
    plp
    rts

; X selects x or y. Keep the smallest of the requested size and the
; space from each origin to the physical bitmap edge.
graph_move_clip:
    lda graph_r0+8,x
    sta graph_move_width,x
    lda graph_r0+9,x
    sta graph_move_width+1,x
    lda graph_limits,x
    sec
    sbc graph_r0,x
    tay
    lda graph_limits+1,x
    sbc graph_r0+1,x
    bcc @outside
    jsr @limit
    lda graph_limits,x
    sec
    sbc graph_r0+4,x
    tay
    lda graph_limits+1,x
    sbc graph_r0+5,x
    bcc @outside
    jsr @limit
    lda graph_move_width,x
    ora graph_move_width+1,x
    cmp #1
@outside:
    rts
@limit:
    pha
    tya
    cmp graph_move_width,x
    pla
    pha
    sbc graph_move_width+1,x
    pla
    bcs @keep
    sta graph_move_width+1,x
    tya
    sta graph_move_width,x
@keep:
    rts

; X selects source or destination. ADDRSEL already selects its VERA port.
graph_move_address:
    clc
    lda graph_r0,x
    adc graph_move_x_offset
    sta bitmap_x0
    lda graph_r0+1,x
    adc graph_move_x_offset+1
    sta bitmap_x0+1
    clc
    lda graph_r0+2,x
    adc graph_move_row
    sta bitmap_y0
    jsr bitmap_row_address_selected
    lda $9f22
    ora graph_move_x_decrement
    sta $9f22
    rts

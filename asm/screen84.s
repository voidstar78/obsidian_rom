; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; A 640x480 2bpp bitmap at VRAM $00000 and an 80x60 tile console.
; The optional pair of RAM images shares the same packed drawing geometry.
.segment "SCREEN84"
rom_gate wide_text_screen, console_screen_rom, 12
rom_gate wide_order, bitmap_order, 8
rom_gate screen84_multiply, num_multiply, 0

wide_byte = $b62c
wide_row = $b62d
wide_bank = $b62f
wide_mask = $b630
wide_remaining = $b631
wide_edge = $b633
wide_fx = $b634
wide_pair = $b635
wide_scan = $b636              ; Physical 160-byte row for RAM dirty bounds.
wide_first = $b63e            ; First bank of the two RAM images, or zero.
wide_back = $b63f             ; First bank of the hidden RAM image.
.assert val_exponent_digit+1 = wide_first, error, "SCREEN 84 state overlaps VAL"
.assert wide_back+1 = sprite_index, error, "SCREEN 84 state overlaps sprites"

wide_byte_scratch = $c4
wide_copy_ptr = $c2           ; Foreground copy pointer, shared with memory_copy.
wide_page_banks = 10
wide_total_banks = 2 * wide_page_banks
wide_bitmap_bytes = 160 * 480
wide_tail_pages = (wide_bitmap_bytes .mod $2000) / $100

wide_top = native_workspace+$a0
wide_height = native_workspace+$a2
wide_width = native_workspace+$a4
wide_left = native_workspace+$a6
wide_right = native_workspace+$a8
wide_inset = native_workspace+$aa
wide_previous = native_workspace+$ac
wide_position = line_delta
wide_distance = line_delta+2
wide_ratio = line_direction
wide_factor = line_direction+1
wide_ring_right = line_left

screen84_enter:
    lda #1
    sta console_attribute
    lda #0
    jsr wide_text_screen
    lda #screen_full
    sta screen_mode
    stz $9f25
    lda #$05                   ; Bitmap, 2 bits per pixel.
    sta $9f2d
    stz $9f2e
    lda #1                     ; Base $00000, bitmap width 640.
    sta $9f2f
    stz $9f30
    lda #2                     ; Pixel 1..3 select palette $21..$23.
    sta $9f31
    stz $9f32
    stz $9f33
    jsr wide_fx_suspend
    stz wide_pair
    jsr wide_clear
    jsr wide_fx_restore
    lda console_signal
    ora #$30
    sta $9f29
    clc
    rts

; A 300-page byte stream. The VERA address counter crosses $10000.
wide_clear:
    stz $9f25
    stz $9f20
    stz $9f21
    lda #$10
    sta $9f22
    ldy #0
    jsr @pages
    ldy #44
@pages:
    lda wide_pair
@page:
    ldx #32
@chunk:
    .repeat 8
        sta $9f23
    .endrepeat
    dex
    bne @chunk
    dey
    bne @page
    rts

; A client can leave FX configured. Suspend the feature flags without
; overwriting the client's write cache or multiplier. Older VERA only
; recognizes the low DCSEL bit and must never see writes to DC_VIDEO.
wide_fx_suspend:
    stz wide_fx
    lda #4
    sta $9f25
    lda $9f25
    and #$0f
    cmp #4
    bne @done
    lda $9f29
    sta wide_fx
    stz $9f29
@done:
    stz $9f25
    rts

wide_fx_restore:
    lda wide_fx
    beq @done
    ldx #4
    stx $9f25
    sta $9f29
    stz $9f25
@done:
    rts

screen84_draw:
    ldy #0
    lda screen_mode
    cmp #screen_byte_buffered
    beq @byte_color
    lda bitmap_color
    cmp #4
    jcs @bounds_error
    tax
    lda wide_colors,x
    bra @color
@byte_color:
    iny
    lda bitmap_color
@color:
    sta wide_pair
    lda bitmap_count
    cmp #8
    beq @check
    ldx #3
@point:
    lda bitmap_args,x
    sta bitmap_args+4,x
    dex
    bpl @point
@check:
    ldx #4
@bounds:
    lda bitmap_x0+1,x
    cmp wide_x_limit_hi,y
    bcc @y
    bne @bounds_error
    lda bitmap_x0,x
    cmp wide_x_limit_lo,y
    bcs @bounds_error
@y:
    lda bitmap_y0+1,x
    cmp wide_y_limit_hi,y
    bcc @next
    bne @bounds_error
    lda bitmap_y0,x
    cmp wide_y_limit_lo,y
    bcs @bounds_error
@next:
    dex
    dex
    dex
    dex
    bpl @bounds
    lda wide_first
    bne @ram
    jsr wide_fx_suspend
    jsr wide_draw_shape
    jsr wide_fx_restore
    clc
    rts
@ram:
    jsr wide_draw_shape
    clc
    rts
@bounds_error:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

wide_draw_shape:
    lda bitmap_kind
    cmp #1
    bne @ordered
    lda bitmap_y0
    cmp bitmap_y1
    bne @line
    lda bitmap_y0+1
    cmp bitmap_y1+1
    bne @line
    ldx #0
    jsr wide_order
    jsr wide_set_width
    jmp wide_span
@line:
    jmp wide_line
@ordered:
    ldx #0
    jsr wide_order
    ldx #2
    jsr wide_order
    jsr wide_set_width
    lda bitmap_kind
    cmp #2
    jeq wide_frame
    jcs wide_oval
    ; Fast byte clear when RECT covers the whole bitmap.
    lda bitmap_x0
    ora bitmap_x0+1
    ora bitmap_y0
    ora bitmap_y0+1
    bne @row
    ldy #0
    lda screen_mode
    cmp #screen_byte_buffered
    bne :+
    iny
:
    lda bitmap_width
    cmp wide_x_limit_lo,y
    bne @row
    lda bitmap_width+1
    cmp wide_x_limit_hi,y
    bne @row
    lda bitmap_y1
    cmp wide_y_last_lo,y
    bne @row
    lda bitmap_y1+1
    cmp wide_y_limit_hi,y
    bne @row
    lda wide_first
    jeq wide_clear
    lda wide_back
    jsr wide_fill_page
    jmp wide_dirty_all
@row:
    jsr wide_span
    jsr wide_next_row
    bcc @row
    rts

; Carry set if the current row was the last one; otherwise advance.
wide_next_row:
    lda bitmap_y0
    cmp bitmap_y1
    bne @advance
    lda bitmap_y0+1
    cmp bitmap_y1+1
    beq @done
@advance:
    inc bitmap_y0
    bne :+
    inc bitmap_y0+1
:
    clc
    rts
@done:
    sec
    rts

wide_set_width:
    sec
    lda bitmap_x1
    sbc bitmap_x0
    sta bitmap_width
    lda bitmap_x1+1
    sbc bitmap_x0+1
    sta bitmap_width+1
    inc bitmap_width
    bne :+
    inc bitmap_width+1
:
    rts

wide_frame:
    jsr wide_span
    jsr wide_next_row
    bcs @done
@row:
    lda bitmap_y0
    cmp bitmap_y1
    bne @side
    lda bitmap_y0+1
    cmp bitmap_y1+1
    jeq wide_span
@side:
    jsr wide_plot
    lda bitmap_x0
    pha
    lda bitmap_x0+1
    pha
    lda bitmap_x1
    sta bitmap_x0
    lda bitmap_x1+1
    sta bitmap_x0+1
    jsr wide_plot
    pla
    sta bitmap_x0+1
    pla
    sta bitmap_x0
    jsr wide_next_row
    bra @row
@done:
    rts

.macro plot84
    jsr wide_plot
.endmacro
emit_line wide_line, plot84, wide_axis, wide_step
emit_line_axes wide_axis, wide_step

; 17-bit byte address = y*160 + floor(x/4). Leave ADDR0 at increment zero.
wide_address:
    lda bitmap_y0
    sta wide_scan
    lda bitmap_y0+1
    sta wide_scan+1
    jsr wide_packed_column

; A is the byte column within a 160-byte row. A SCREEN $82 scanline
; consists of two of these rows. The bitmap offsets and dirty metadata
; therefore have the same layout in both RAM-backed modes.
wide_byte_address:
    sta a:delta_column
    lda wide_scan
    sta wide_row
    lda wide_scan+1
    sta wide_row+1
    .repeat 2
        asl wide_row
        rol wide_row+1
    .endrepeat
    clc
    lda wide_row
    adc wide_scan
    sta wide_row
    lda wide_row+1
    adc wide_scan+1
    .repeat 5
        asl wide_row
        rol a
    .endrepeat
    sta wide_row+1
    lda #0
    rol a
    sta wide_bank
    lda a:delta_column
    clc
    adc wide_row
    sta wide_row
    bcc @target
    inc wide_row+1
    bne @target
    inc wide_bank
@target:
    lda wide_first
    bne @ram
    stz $9f25
    lda wide_row
    sta $9f20
    lda wide_row+1
    sta $9f21
    lda wide_bank
    sta $9f22
    rts
@ram:
    lda wide_row
    sta wide_copy_ptr
    lda wide_row+1
    and #$1f
    ora #$a0
    sta wide_copy_ptr+1
    lda wide_row+1
    .repeat 3
        asl a
        rol wide_bank
    .endrepeat
    lda wide_bank
    clc
    adc wide_back
    sta wide_bank
    rts

wide_plot:
    lda screen_mode
    cmp #screen_byte_buffered
    jeq screen82_plot
    jsr wide_address
    lda bitmap_x0
    and #3
    tax
    lda wide_pixel_mask,x
    jmp wide_write_mask

; The port must start at increment zero. Read old bits and then write
; with increment one so a leading partial byte can feed a full span.
wide_write_mask:
    sta wide_mask
    ldx wide_first
    beq @vram
    sta a:wide_mask_zp
    jmp wide_ram_mask
@vram:
    eor #$ff
    and $9f23
    sta wide_byte
    lda wide_pair
    and wide_mask
    ora wide_byte
    tay
    lda $9f22
    ora #$10
    sta $9f22
    sty $9f23
    rts

wide_span:
    lda screen_mode
    cmp #screen_byte_buffered
    jeq screen82_span
    jsr wide_address
    lda bitmap_width
    sta wide_remaining
    lda bitmap_width+1
    sta wide_remaining+1
    lda bitmap_x0
    and #3
    beq @full_address
    tax
    lda #4
    sec
    sbc bitmap_x0              ; Low two bits are extracted below.
    and #3
    sta wide_edge             ; Pixels available in the leading byte.
    lda wide_remaining+1
    bne @left
    lda wide_remaining
    cmp wide_edge
    bcs @left
    txa
    clc
    adc wide_remaining
    tay
    lda wide_left_masks,x
    and wide_right_masks,y
    jmp wide_write_mask
@left:
    lda wide_left_masks,x
    jsr wide_write_mask
    sec
    lda wide_remaining
    sbc wide_edge
    sta wide_remaining
    bcs @bytes
    dec wide_remaining+1
    bra @bytes
@full_address:
    lda wide_first
    bne @bytes
    lda $9f22
    ora #$10
    sta $9f22
@bytes:
    lda wide_remaining
    and #3
    sta wide_edge
    .repeat 2
        lsr wide_remaining+1
        ror wide_remaining
    .endrepeat
    ldx wide_remaining
    beq @tail
    lda wide_first
    bne @ram_bytes
    lda wide_pair
@byte:
    sta $9f23
    dex
    bne @byte
    bra @tail
@ram_bytes:
    jsr wide_ram_run
@tail:
    ldx wide_edge
    beq @done
    lda wide_first
    bne @tail_mask
    lda $9f22
    and #1
    sta $9f22
@tail_mask:
    lda wide_right_masks,x
    jmp wide_write_mask
@done:
    rts

wide_x_limit_lo: .byte <640,<320
wide_x_limit_hi: .byte >640,>320
wide_y_limit_lo: .byte <480,<240
wide_y_limit_hi: .byte >480,>240
wide_y_last_lo:  .byte <479,<239

wide_colors: .byte $00,$55,$aa,$ff
wide_x_pages: .byte $00,$40,$80
wide_pixel_mask: .byte $c0,$30,$0c,$03
wide_left_masks: .byte $ff,$3f,$0f,$03
wide_right_masks: .byte $00,$c0,$f0,$fc,$ff

; The existing scanline ellipse samples sqrt(1-t*t) at 1/128 steps.
; At 640x480 the height, row distance, and inset are all words.
wide_oval:
    lda bitmap_y0
    sta wide_top
    lda bitmap_y0+1
    sta wide_top+1
    sec
    lda bitmap_y1
    sbc wide_top
    sta wide_height
    lda bitmap_y1+1
    sbc wide_top+1
    sta wide_height+1
    ora wide_height
    jeq wide_frame
    lda bitmap_x0
    sta wide_left
    lda bitmap_x0+1
    sta wide_left+1
    lda bitmap_x1
    sta wide_right
    sec
    sbc wide_left
    sta wide_width
    lda bitmap_x1+1
    sta wide_right+1
    sbc wide_left+1
    sta wide_width+1
@row:
    jsr wide_oval_inset
    clc
    lda wide_left
    adc wide_inset
    sta bitmap_x0
    lda wide_left+1
    adc wide_inset+1
    sta bitmap_x0+1
    sec
    lda wide_right
    sbc wide_inset
    sta bitmap_x1
    lda wide_right+1
    sbc wide_inset+1
    sta bitmap_x1+1
    lda bitmap_kind
    cmp #4
    bne @fill
    jsr wide_ring
    bra @advance
@fill:
    jsr wide_set_width
    jsr wide_span
@advance:
    jsr wide_next_row
    bcc @row
    rts

wide_oval_inset:
    sec
    lda bitmap_y0
    sbc wide_top
    sta wide_position
    lda bitmap_y0+1
    sbc wide_top+1
    sta wide_position+1
    sec
    lda wide_height
    sbc wide_position
    sta wide_distance
    lda wide_height+1
    sbc wide_position+1
    sta wide_distance+1
    sec
    lda wide_distance
    sbc wide_position
    sta wide_distance
    lda wide_distance+1
    sbc wide_position+1
    sta wide_distance+1
    bcs @divide
    sec
    lda #0
    sbc wide_distance
    sta wide_distance
    lda #0
    sbc wide_distance+1
    sta wide_distance+1
@divide:
    ldx #128
    lda wide_distance
    cmp wide_height
    bne @fraction
    lda wide_distance+1
    cmp wide_height+1
    beq @factor
@fraction:
    stz wide_ratio
    ldx #7
@bit:
    asl wide_distance
    rol wide_distance+1
    lda wide_distance+1
    cmp wide_height+1
    bne @compare
    lda wide_distance
    cmp wide_height
@compare:
    bcc @shift
    lda wide_distance
    sbc wide_height
    sta wide_distance
    lda wide_distance+1
    sbc wide_height+1
    sta wide_distance+1
@shift:
    rol wide_ratio
    dex
    bne @bit
    ldx wide_ratio
@factor:
    lda wide_oval_factors,x
    sta wide_factor
    sta num_value
    stz num_value+1
    lda wide_width
    sta num_left
    stz num_left+1
    jsr screen84_multiply
    ; floor((width * factor) / 256) without dropping product bit 16.
    lda num_value+1
    sta wide_inset
    stz wide_inset+1
    ldx wide_width+1
    beq @done
@upper:
    clc
    lda wide_inset
    adc wide_factor
    sta wide_inset
    bcc :+
    inc wide_inset+1
:
    dex
    bne @upper
@done:
    rts

; Join adjacent edges as the inset changes, including the two end caps.
wide_ring:
    lda bitmap_y0
    cmp wide_top
    bne @join
    lda bitmap_y0+1
    cmp wide_top+1
    beq @cap
@join:
    lda bitmap_x1
    sta wide_ring_right
    lda bitmap_x1+1
    sta wide_ring_right+1
    sec
    lda wide_inset
    sbc wide_previous
    sta bitmap_width
    lda wide_inset+1
    sbc wide_previous+1
    sta bitmap_width+1
    bcc @expand
    sec
    lda bitmap_x0
    sbc bitmap_width
    sta bitmap_x0
    lda bitmap_x0+1
    sbc bitmap_width+1
    sta bitmap_x0+1
    bra @sides
@expand:
    sec
    lda #0
    sbc bitmap_width
    sta bitmap_width
    lda #0
    sbc bitmap_width+1
    sta bitmap_width+1
    sec
    lda wide_ring_right
    sbc bitmap_width
    sta wide_ring_right
    lda wide_ring_right+1
    sbc bitmap_width+1
    sta wide_ring_right+1
@sides:
    inc bitmap_width
    bne :+
    inc bitmap_width+1
:
    jsr wide_span
    lda wide_ring_right
    sta bitmap_x0
    lda wide_ring_right+1
    sta bitmap_x0+1
    bra @draw
@cap:
    jsr wide_set_width
@draw:
    lda wide_inset
    sta wide_previous
    lda wide_inset+1
    sta wide_previous+1
    jmp wide_span

emit_oval_factors wide_oval_factors

rom_gate wide_expression, video_expression, 0
rom_gate wide_spaces, basic_spaces, 0

; Only the BASIC SCREEN statement accepts a bank argument.
screen84_arguments:
    jsr wide_expression
    bcs @syntax
    lda num_value+1
    bne @syntax
    lda num_value
    pha
    jsr wide_spaces
    tay
    pla
    cpy #0
    bne @bank
    clc
    jmp wide_public_screen
@bank:
    cpy #','
    bne @syntax
    cmp #screen_full
    beq @parse_bank
    cmp #screen_byte_buffered
    bne @syntax
@parse_bank:
    pha
    inx
    jsr wide_expression
    bcs @bank_syntax
    jsr wide_spaces
    cmp #0
    bne @bank_syntax
    jsr wide_validate_banks
    bcs @bank_invalid

    ldy num_value
    pla
    phy
    cmp #screen_byte_buffered
    bne @enter_packed
    jsr wide_fx_suspend
    lda #screen_byte_buffered
    jsr screen82_enter_gate
    jsr wide_fx_restore
    lda #1
    sta wide_pair
    bra @init_ram
@enter_packed:
    jsr screen84_enter
@init_ram:
    pla
    sta wide_first
    clc
    adc #wide_page_banks
    sta wide_back
    jsr wide_fill_page
    lda wide_first
    jsr wide_fill_page
    jsr wide_dirty_init
    clc
    rts
@bank_syntax:
    pla
@syntax:
    sec
    rts
@bank_invalid:
    pla
    bra wide_bank_error

wide_validate_banks:
    lda num_wide
    ora num_value+1
    bne @bad
    lda num_value
    beq @bad
    clc
    adc #wide_total_banks-1
    bcs @done
    ldy basic_mem_banks
    beq @audio
    cmp basic_mem_banks
    bcs @done
@audio:
    lda bg_bank
    sec
    sbc num_value
    cmp #wide_total_banks
    bcc @bad
    clc
@done:
    rts
@bad:
    sec
    rts

rom_gate wide_public_screen, kernal_screen_mode_rom, 12
rom_gate screen82_enter_gate, console_graphics_rom, 12

wide_bank_error:
    lda #error_illegal_quantity
    sta num_error
wide_flip_error:
    sec
    rts

; Called from AUDIOBANK while system RAM is mapped.
wide_check_audio:
    ldy wide_first
    beq @free
    sec
    sbc wide_first
    cmp #wide_total_banks
    bcc @overlap
@free:
    clc
    rts
@overlap:
    sec
    rts

; Update a masked byte or a run of full bytes and return to bank zero.
; Compare the old value when drawing, so clearing already blank pixels does
; not expand the byte ranges FLIP needs to review.
wide_ram_mask:
    lda wide_pair
    ldx wide_bank
    stx $00
    eor (wide_copy_ptr)
    and a:wide_mask_zp
    beq @advance
    eor (wide_copy_ptr)
    sta (wide_copy_ptr)
    stz $00
    lda a:delta_column
    sta a:delta_last
    jsr wide_dirty_mark
    lda wide_bank
    sta $00
@advance:
    inc a:delta_column
    ldy #1
    jsr wide_ram_pointer
    bra wide_ram_finish

wide_ram_run:
    lda wide_pair
    sta a:delta_fill
    stx a:delta_end
    lda #wide_empty
    sta a:delta_range_first
    lda wide_bank
    sta $00
@bank:
    ldx a:delta_end
    lda wide_copy_ptr+1
    cmp #$bf
    bne @start
    lda wide_copy_ptr
    eor #$ff
    inc a                       ; Bytes left before the mapped bank ends.
    beq @start
    cmp a:delta_end
    bcs @start
    tax
@start:
    ldy #0
@byte:
    lda (wide_copy_ptr),y
    cmp a:delta_fill
    beq @next
    lda a:delta_fill
    sta (wide_copy_ptr),y
    tya
    clc
    adc a:delta_column
    sta a:delta_last
    lda a:delta_range_first
    cmp #wide_empty
    bne @next
    lda a:delta_last
    sta a:delta_range_first
@next:
    iny
    dex
    bne @byte
    tya
    clc
    adc a:delta_column
    sta a:delta_column
    jsr wide_ram_pointer
    tya
    eor #$ff
    sec
    adc a:delta_end
    sta a:delta_end
    bne @bank
    jsr wide_ram_finish
    lda a:delta_range_first
    cmp #wide_empty
    jne wide_dirty_mark
    rts

wide_ram_finish:
    lda $00
    stz $00
    sta wide_bank
    rts

; Y is the number of bytes covered in the current window.
wide_ram_pointer:
    tya
    clc
    adc wide_copy_ptr
    sta wide_copy_ptr
    bcc @done
    inc wide_copy_ptr+1
    bit wide_copy_ptr+1
    bvc @done
    lda #$a0
    sta wide_copy_ptr+1
    inc $00
@done:
    rts

; A is the first RAM bank. Only the bitmap bytes are written.
wide_fill_page:
    ldy wide_pair
    sty wide_byte_scratch
    jsr wide_begin_pages
@bank:
    jsr wide_bank_pages
    pha
    lda wide_byte_scratch
@page:
    ldy #0
@byte:
    sta (wide_copy_ptr),y
    iny
    bne @byte
    inc wide_copy_ptr+1
    dex
    bne @page
    inc $00
    pla
    dec a
    bne @bank
    stz $00
    rts

; Leave only the graphics bitmap in RAM. The VRAM tile console remains live.
screen_ram_flip:
    lda wide_first
    jeq wide_bank_error
    jsr wide_fx_suspend
    jsr wide_prepare_delta
    bcs @stream
    jsr wide_wait_blank
    jsr wide_commit_delta
    bra @swap
@stream:
    ; Changes larger than the pending list can be streamed directly.
    stz a:delta_collect
    jsr wide_wait_blank
    jsr wide_delta_copy
@swap:
    lda wide_first
    ldx wide_back
    cpx wide_first
    bne @selected
    clc
    adc #wide_page_banks
@selected:
    sta wide_back
    stz $9f25
    jsr wide_fx_restore
    clc
    rts

wide_begin_pages:
    sta $00
    lda #wide_page_banks
    rts

; A is the number of banks remaining. Return the number of 256-byte blocks
; in X and initialize the pointer for the current RAM bank.
wide_bank_pages:
    ldx #$a0
    stx wide_copy_ptr+1
    stz wide_copy_ptr
    ldx #32
    cmp #1
    bne @count
    ldx #wide_tail_pages
@count:
    rts

.include "screen82.s"
.include "screen84-delta.s"

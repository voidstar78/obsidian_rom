; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

bitmap_args = $b620
bitmap_x0 = bitmap_args
bitmap_y0 = bitmap_args+2
bitmap_x1 = bitmap_args+4
bitmap_y1 = bitmap_args+6
bitmap_count = $b628
bitmap_color = $b629
bitmap_width = $b62a
bitmap_kind = $b650

basic_rect:
    ldy #0
    bra bitmap_shape
basic_line_draw:
    ldy #1
    bra bitmap_shape
basic_frame:
    ldy #2
    bra bitmap_shape
basic_oval:
    ldy #3
    bra bitmap_shape
basic_ring:
    ldy #4
bitmap_shape:
    lda #8
    bra bitmap_statement
basic_pset:
    ldy #0
    lda #4
bitmap_statement:
    sty bitmap_kind
    sta bitmap_count
    lda screen_mode
    cmp #$80
    beq @start
    cmp #screen_byte_buffered
    beq @start
    cmp #screen_full
    beq @start
    cmp #screen_paged
    jne video_bad
@start:
    ldy #0
@coordinate:
    phy
    jsr video_expression
    ply
    jcs video_bad
    lda num_wide
    beq :+
    lda #$ff
    bra :++
:
    lda num_value+1
:
    sta bitmap_args+1,y
    lda num_value
    sta bitmap_args,y
    iny
    iny
    phy
    jsr video_comma
    ply
    jcs bitmap_rect_default
    cpy bitmap_count
    bne @coordinate
    jsr video_byte
    jcs video_bad
    sta bitmap_color
    jsr video_end
    jcs video_bad

bitmap_draw_checked:
    jmp bitmap_draw_gate

.segment "BITMAP_DISPATCH"
rom_gate bitmap_draw84_gate, screen84_draw, 11
bitmap_basic_draw:
    lda screen_mode
    cmp #$80
    jeq bitmap_draw
    cmp #screen_paged
    beq @packed
    jmp bitmap_draw84_gate
@packed:
    lda bitmap_color
    cmp #16
    jcs bitmap_bad_bounds
    jsr bitmap_back4
    jmp bitmap_draw4

.segment "GRAPHICS_CORE"
; The original formats share the geometry at assembly time. Each instance calls
; only its own raster routines once drawing starts.
.macro bitmap_renderer routine, line, frame, oval, span, rectangle
routine:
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
    lda bitmap_y0+1,x
    jne bitmap_bad_bounds
    lda bitmap_y0,x
    cmp #240
    jcs bitmap_bad_bounds
    lda bitmap_x0+1,x
    beq @valid_x
    cmp #1
    jne bitmap_bad_bounds
    lda bitmap_x0,x
    cmp #64
    jcs bitmap_bad_bounds
@valid_x:
    dex
    dex
    dex
    dex
    bpl @bounds

    lda bitmap_kind
    cmp #1
    jeq line
    ldx #0
    jsr bitmap_order
    ldx #2
    jsr bitmap_order
    jsr bitmap_set_width
    lda bitmap_kind
    cmp #2
    jeq frame
    cmp #3
    jcs oval
    .ifnblank rectangle
        jmp rectangle
    .else
@row:
    jsr span
    lda bitmap_y0
    cmp bitmap_y1
    beq @done
    inc bitmap_y0
    bra @row
@done:
    clc
    rts
    .endif

.endmacro

bitmap_renderer bitmap_draw, bitmap_line, bitmap_frame, bitmap_oval, bitmap_span
bitmap_renderer bitmap_draw4, bitmap_line4, bitmap_frame4, bitmap_oval4, bitmap_write_span4, bitmap_rect4_gate

bitmap_set_width:
    sec
    lda bitmap_x1
    sbc bitmap_x0
    tax
    lda bitmap_x1+1
    sbc bitmap_x0+1
    sta bitmap_width+1
    inx
    stx bitmap_width
    bne :+
    inc bitmap_width+1
:
    rts

bitmap_span:
    jsr bitmap_row_address
    ldx bitmap_width
    ldy bitmap_width+1
    cpx #0
    beq :+
    iny
:
    lda bitmap_color
@pixel:
    sta $9f23
    dex
    bne @pixel
    dey
    bne @pixel
    rts

; Put the lower coordinate first, for either axis.
bitmap_order:
    lda bitmap_args+1,x
    cmp bitmap_args+5,x
    bne @order
    lda bitmap_args,x
    cmp bitmap_args+4,x
@order:
    bcc @done
    lda bitmap_args,x
    ldy bitmap_args+4,x
    sta bitmap_args+4,x
    tya
    sta bitmap_args,x
    lda bitmap_args+1,x
    ldy bitmap_args+5,x
    sta bitmap_args+5,x
    tya
    sta bitmap_args+1,x
@done:
    rts

.segment "GRAPHICS_CORE"
; y*320+x = y*256 + y*64 + x.
bitmap_row_address:
    stz $9f25
bitmap_row_address_selected:
    lda bitmap_y0
    lsr
    lsr
    tay
    lda bitmap_y0
    and #3
    lsr
    ror
    ror
    and #$c0
    clc
    adc bitmap_x0
    sta $9f20
    tya
    adc bitmap_x0+1
    clc
    adc bitmap_y0
    sta $9f21
    lda #$10
    adc #0
    sta $9f22
    rts

.segment "CODE"
.segment "CODE"
; Stock R49 permits an omitted final RECT or LINE color and uses zero.
bitmap_rect_default:
    cpy #8
    bne @bad
    lda bitmap_kind
    cmp #2
    bcs @bad
    jsr video_end
    bcs @bad
    stz bitmap_color
    jmp bitmap_draw_checked

@bad:
    sec
    rts

.segment "GRAPHICS_CORE"
bitmap_bad_bounds:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; 320x240 packed pixels on two 2 KiB-aligned pages. L0_TILEBASE is
; the only persistent page selector. The text layer keeps its map and font.
screen88_page2 = $09800
screen88_tile2 = screen88_page2 >> 9
screen88_page_bytes = 160 * 240
packed_page = $b66b
packed_color = $b66c
packed_pair = $b66d
packed_address = $b66e
packed_row_high = packed_pair  ; The address is ready before expanding the color.

.segment "CODE"
rom_gate basic_flip, screen88_flip, 6

.segment "GRAPHICS_CORE"
rom_gate bitmap_back4, screen88_back_page, 6
rom_gate bitmap_plot4, bitmap_pixel4, 6
rom_gate bitmap_write_span4, bitmap_span4, 6
rom_gate bitmap_rect4_gate, screen88_rect4, 6

.segment "SCREEN88"
rom_gate screen88_end, video_end, 0
rom_gate flip_ram_gate, screen_ram_flip, 11

screen88_enter:
    stz $9f25
    lda console_signal
    sta $9f29
    lda #6                     ; bitmap, 4 bits per pixel, 320 columns
    sta $9f2d
    stz $9f2e
    stz $9f2f
    stz $9f30
    stz $9f31
    stz $9f32
    stz $9f33
    stz packed_page
    lda #1
    jsr screen88_fill_page
    lda #>screen88_page2
    sta packed_page
    lda #1
    jsr screen88_fill_page
    lda console_signal
    ora #$30
    sta $9f29
    clc
    rts

screen88_flip:
    jsr screen88_end
    bcs @done
    lda screen_mode
    cmp #screen_full
    beq flip_ram_gate
    cmp #screen_byte_buffered
    beq flip_ram_gate
    cmp #screen_paged
    bne @wrong_mode

    ; Wait for a visible scanline, then the next blank. Read the beam
    ; instead of acknowledging VSYNC or depending on an IRQ client's clock.
@visible:
    bit $9f26                  ; Bit 6 is the beam's ninth scanline bit.
    bvc @blank
    lda $9f28
    cmp #<480
    bcs @visible
@blank:
    bit $9f26
    bvc @blank
    lda $9f28
    cmp #<480
    bcc @blank
    php
    sei
    ; An IRQ can have interrupted the poll just before SEI.
    bit $9f26
    bvc @retry
    lda $9f28
    cmp #<480
    bcc @retry
    lda $9f2f
    eor #screen88_tile2
    sta $9f2f
    plp
    clc
@done:
    rts
@retry:
    plp
    bra @visible
@wrong_mode:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

screen88_back_page:
    lda $9f2f
    ldy #0
    cmp #screen88_tile2
    beq @selected
    ldy #>screen88_page2
@selected:
    sty packed_page
    rts

screen88_clear_back:
    pha
    jsr screen88_back_page
    pla
screen88_fill_page:
    jsr packed_expand_color
    jsr packed_fx_detect
    jeq packed_fx_page_fill
    stz $9f25
    stz $9f20
    lda packed_page
    sta $9f21
    lda #$10
    sta $9f22
    ldy #>screen88_page_bytes
packed_byte_fill_pages:
    lda packed_pair
@page:
    ldx #32
@group:
    .repeat 8
        sta $9f23
    .endrepeat
    dex
    bne @group
    dey
    bne @page
    rts

; Leave the byte address selected at increment zero. X and Y are preserved.
packed_row_address:
    stz $9f25
    ; y*160 = (y*5)*32. Install the 17-bit address with increment zero.
    stz packed_row_high
    lda bitmap_y0
    asl a
    rol packed_row_high
    asl a
    rol packed_row_high
    clc
    adc bitmap_y0
    bcc :+
    inc packed_row_high
:
    .repeat 5
        asl a
        rol packed_row_high
    .endrepeat
    sta packed_address
    lda bitmap_x0+1
    lsr a
    lda bitmap_x0
    ror a
    clc
    adc packed_address
    sta $9f20
    lda packed_row_high
    adc packed_page
    sta $9f21
    lda #0
    adc #0
    sta $9f22
    rts

packed_expand_color:
    and #$0f
    sta packed_color
    asl a
    asl a
    asl a
    asl a
    ora packed_color
    sta packed_pair
    rts

; A is the pixel color. Coordinates and the prior nibble remain intact.
bitmap_pixel4:
    pha
    jsr packed_row_address
    pla
    jsr packed_expand_color
    lda bitmap_x0
    lsr a
    bcs packed_low_pixel
packed_high_pixel:
    lda $9f23
    and #$0f
    sta packed_address
    lda packed_pair
    and #$f0
    ora packed_address
    sta $9f23
    rts
packed_low_pixel:
    lda $9f23
    and #$f0
    ora packed_color
    sta $9f23
    rts

bitmap_span4:
    jsr packed_row_address
    lda bitmap_color
    jsr packed_expand_color
    lda bitmap_width
    sta packed_address
    lda bitmap_width+1
    sta packed_address+1
    lda bitmap_x0
    lsr a
    bcc @pairs
    ; Reading with increment zero keeps the first byte selected. The
    ; write with increment one advances to the aligned pixel pairs.
    lda $9f23
    and #$f0
    ora packed_color
    tay
    lda $9f22
    ora #$10
    sta $9f22
    sty $9f23
    lda packed_address
    bne :+
    dec packed_address+1
:
    dec packed_address
@pairs:
    lda $9f22
    ora #$10
    sta $9f22
    lsr packed_address+1
    ror packed_address
    php                        ; Remember whether a final high nibble remains.
    lda packed_address
    and #7
    tax
    lda packed_pair
    cpx #0
    beq @groups
@remainder:
    sta $9f23
    dex
    bne @remainder
@groups:
    lda packed_address
    lsr a
    lsr a
    lsr a
    tax
    lda packed_pair
    cpx #0
    beq @end
@group:
    .repeat 8
        sta $9f23
    .endrepeat
    dex
    bne @group
@end:
    plp
    bcc @done
    lda $9f22
    and #1
    sta $9f22
    jmp packed_high_pixel
@done:
    rts

; The BASIC glyph processor has already applied text styles to the mask.
; A transparent pixel leaves its neighboring nibble and old color alone.
screen88_char_row:
    jsr screen88_back_page
    ldx #8
@pixel:
    lda bitmap_x0+1
    beq @mask
    lda bitmap_x0
    cmp #64
    bcs @done
@mask:
    asl char_mask
    bcc @background
    lda bitmap_color
    ldy char_scan
    iny
    cpy char_draw_height
    bne @draw
    lda char_style
    and #char_underline
    beq @ink
    lda char_fill
    bra @draw
@ink:
    lda bitmap_color
    bra @draw
@background:
    lda char_style
    and #char_reverse
    beq @advance
    lda char_fill
@draw:
    jsr bitmap_pixel4
@advance:
    inc bitmap_x0
    bne :+
    inc bitmap_x0+1
:
    dex
    bne @pixel
@done:
    rts

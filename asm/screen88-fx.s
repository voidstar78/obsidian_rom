; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "SCREEN88"

; These fills own the shape workspace until they return. RECT and whole
; page fills never enter the line walker.
packed_fx_saved = line_delta
packed_fx_groups = line_delta+1
packed_fx_left = line_delta+2
packed_fx_right = line_delta+3

; Page clear reuses the rectangle-only scratch.
packed_fx_band_high = packed_fx_groups
packed_fx_band_bank = packed_fx_left
packed_fx_bands = packed_fx_right

; Confirm DCSEL=2 can be selected before touching the FX register bank.
; Earlier VERA versions only implement the original DCSEL selector.
packed_fx_detect:
    lda #4
    sta $9f25
    lda $9f25
    and #$0f
    cmp #4
    stz $9f25
    rts

; Call with IRQs masked and packed_pair ready. If another client owns
; FX, suspend its control flags and use byte writes without changing
; its write-only cache or multiplier registers.
packed_fx_begin:
    lda #4
    sta $9f25
    lda $9f29
    sta packed_fx_saved
    bne @borrow
    stz $9f2c                  ; Disable multiplication during cache writes.
    lda #12
    sta $9f25
    lda packed_pair
    sta $9f29
    sta $9f2a
    sta $9f2b
    sta $9f2c
    lda #4
    sta $9f25
    lda #$40                   ; Cache writes with opaque zeroes.
    sta $9f29
    stz $9f25
    clc
    rts
@borrow:
    stz $9f29
    stz $9f25
    sec
    rts

packed_fx_end:
    lda #4
    sta $9f25
    lda packed_fx_saved
    sta $9f29
    stz $9f25
    rts

; Draw 25 bands of six CPU address pages. Release FX and restore IRQs
; between bands, with the next 17-bit VRAM address kept in RAM.
packed_fx_page_fill:
    .assert screen88_page_bytes = 25 * 6 * 256, error, "Packed band size"
    lda packed_page
    sta packed_fx_band_high
    stz packed_fx_band_bank
    lda #25
    sta packed_fx_bands
@band:
    php
    sei
    jsr packed_fx_begin
    stz $9f20
    lda packed_fx_band_high
    sta $9f21
    lda packed_fx_band_bank
    ldy #6
    bcs @byte_band
    ora #$30                   ; Advance four bytes per cache write.
    sta $9f22
@page:
    ldx #8
@group:
    .repeat 8
        stz $9f23
    .endrepeat
    dex
    bne @group
    dey
    bne @page
    bra @end
@byte_band:
    ora #$10
    sta $9f22
    jsr packed_byte_fill_pages
@end:
    jsr packed_fx_end
    plp
    clc
    lda packed_fx_band_high
    adc #6
    sta packed_fx_band_high
    bcc :+
    inc packed_fx_band_bank
:
    dec packed_fx_bands
    bne @band
    rts

; Bounds and coordinate order are already checked by the packed renderer.
screen88_rect4:
    lda bitmap_width+1
    beq @width_low
    lda bitmap_width
    cmp #<320
    bne @try_fx
    lda bitmap_y0
    bne @try_fx
    lda bitmap_y1
    cmp #239
    bne @try_fx
    lda bitmap_color
    jsr screen88_fill_page
    clc
    rts
@width_low:
    lda bitmap_width
    cmp #8
    bcc @software
@try_fx:
    jsr packed_fx_detect
    bne @software
    jsr packed_fx_rect_setup
@row:
    php
    sei
    jsr packed_row_address
    lda bitmap_color
    jsr packed_expand_color
    jsr packed_fx_begin
    bcs @borrowed
    lda $9f20
    and #$fc
    sta $9f20
    lda $9f22
    ora #$30
    sta $9f22
    ldx packed_fx_groups
    lda packed_fx_left
    cpx #0
    beq @last
    sta $9f23
    dex
    beq @right
@middle:
    stz $9f23
    dex
    bne @middle
@right:
    lda #0
@last:
    ora packed_fx_right
    sta $9f23
    bra @end_row
@borrowed:
    jsr bitmap_span4
@end_row:
    jsr packed_fx_end
    plp
    lda bitmap_y0
    cmp bitmap_y1
    beq @done
    inc bitmap_y0
    bra @row
@software:
    jsr bitmap_span4
    lda bitmap_y0
    cmp bitmap_y1
    beq @done
    inc bitmap_y0
    bra @software
@done:
    clc
    rts

packed_fx_rect_setup:
    lda bitmap_x0
    and #7
    tax
    lda packed_fx_left_mask,x
    sta packed_fx_left
    lda bitmap_x0+1
    lsr a
    lda bitmap_x0
    ror a
    lsr a
    lsr a
    sta packed_fx_groups

    lda bitmap_x1
    and #7
    tax
    lda packed_fx_right_mask,x
    sta packed_fx_right
    lda bitmap_x1+1
    lsr a
    lda bitmap_x1
    ror a
    lsr a
    lsr a
    sec
    sbc packed_fx_groups
    sta packed_fx_groups
    rts

; Pixel 0 is the high nibble of byte 0, so its preserve bit is 1.
; The left edge preserves preceding pixels, the right edge subsequent
; pixels. OR combines the two masks if a span uses only one group.
packed_fx_left_mask:
    .repeat 8, edge
        .byte (((1 << edge) - 1) & $55) << 1 | (((1 << edge) - 1) & $aa) >> 1
    .endrepeat
packed_fx_right_mask:
    .repeat 8, edge
        .byte (($100 - (1 << (edge + 1))) & $55) << 1 | (($100 - (1 << (edge + 1))) & $aa) >> 1
    .endrepeat

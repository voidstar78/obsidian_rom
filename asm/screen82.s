; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; The 320x240 byte bitmap has the same byte count as the 640x480 packed
; bitmap. Use two dirty ranges per logical row without changing FLIP.
screen82_address:
    lda bitmap_y0
    asl a
    sta wide_scan
    lda #0
    rol a
    sta wide_scan+1
    lda bitmap_x0
    ldx bitmap_x0+1
    bne @right
    cmp #wide_stride
    bcc @address
@right:
    sec
    sbc #wide_stride            ; 256..319 wraps into column 96..159.
    inc wide_scan              ; The left half always has an even index.
@address:
    jmp wide_byte_address

screen82_plot:
    jsr screen82_address
    lda #$ff
    sta a:wide_mask_zp
    jmp wide_ram_mask

screen82_span:
    jsr screen82_address
    lda #wide_stride
    sec
    sbc a:delta_column
    tax                         ; Number of bytes before the dirty range ends.
    lda bitmap_width+1
    bne @split
    cpx bitmap_width
    bcc @split
    ldx bitmap_width
    jmp wide_ram_run
@split:
    stx wide_remaining
    sec
    lda bitmap_width
    sbc wide_remaining
    sta wide_remaining          ; Remaining span is at most 160 pixels.
    jsr wide_ram_run
    inc wide_scan
    bne :+
    inc wide_scan+1
:
    stz a:delta_column
    ldx wide_remaining
    jmp wide_ram_run

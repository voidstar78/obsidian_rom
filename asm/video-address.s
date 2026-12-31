; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"
; Address a two-byte tile entry using the active Layer 1 map registers.
; X = column, Y = row. Reject bitmap mode and out-of-map coordinates.
video_layer_tile_address_keyword_rom:
    stz $9f25
    lda $9f34
    and #4
    jne @bad
    lda $9f34
    asl
    rol
    rol
    and #3
    tax
    sty video_arg1
    lda video_map_max,x
    cmp video_arg1
    bcc @bad
    lda $9f34
    lsr
    lsr
    lsr
    lsr
    and #3
    tax
    lda video_map_max,x
    cmp video_arg0
    bcc @bad
    txa
    clc
    adc #5
    tax
    stz video_arg1+1
@shift:
    asl video_arg1
    rol video_arg1+1
    dex
    bne @shift
    clc
    lda video_arg1
    adc video_arg0
    sta video_arg1
    bcc :+
    inc video_arg1+1
:
    asl video_arg1
    rol video_arg1+1
    lda #$10
    adc #0
    sta video_arg0+1
    lda $9f35
    asl
    pha
    lda #0
    rol
    sta video_arg0
    pla
    clc
    adc video_arg1+1
    sta $9f21
    lda video_arg0
    adc video_arg0+1
    and #$11
    sta $9f22
    lda video_arg1
    sta $9f20
    clc
    rts
@bad:
    sec
    rts

video_map_max: .byte 31,63,127,255

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Move within the active console viewport without redrawing.
; A is a PETSCII cursor control: $11 down, $91 up, $1d right, $9d left.
; Carry is clear for recognized controls, including movement clamped at an edge.
; Carry is set for other input bytes.

editor_move:
    cmp #$11
    beq @down
    cmp #$91
    beq @up
    cmp #$1d
    beq @right
    cmp #$9d
    beq @left

    ; Not a recognized control byte
    sec
    rts

@down:
    lda screen_row
    clc
    adc #1
    cmp screen_height
    bcs @clamp_down
    sta screen_row
    clc
    rts
@clamp_down:
    clc
    rts

@up:
    lda screen_row
    sec
    sbc #1
    bpl @check_up
    lda #0
@check_up:
    sta screen_row
    clc
    rts

@right:
    lda screen_column
    clc
    adc #1
    cmp screen_width
    bcs @clamp_right
    sta screen_column
    clc
    rts
@clamp_right:
    clc
    rts

@left:
    lda screen_column
    sec
    sbc #1
    bpl @check_left
    lda #0
@check_left:
    sta screen_column
    clc
    rts

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Emit separate hot paths while sharing the shape algorithms.
.macro plot8
    jsr bitmap_row_address
    lda bitmap_color
    sta $9f23
.endmacro

.macro plot4
    lda bitmap_color
    jsr bitmap_plot4
.endmacro

.segment "GRAPHICS_CORE"

line_delta = $b651
line_direction = $b655
line_major = $b659
line_minor = $b65a
line_left = $b65b
line_error = $b65d

.macro emit_line routine, plot, axis, step
routine:
    ldx #2
    jsr axis
    ldx #0
    jsr axis
    lda line_delta+1
    cmp line_delta+3
    bne @major
    lda line_delta
    cmp line_delta+2
@major:
    ldx #0
    bcs :+
    ldx #2
:
    stx line_major
    txa
    eor #2
    sta line_minor
    lda line_delta+1,x
    sta line_left+1
    lsr a
    sta line_error+1
    lda line_delta,x
    sta line_left
    ror a
    sta line_error
@plot:
    plot
    lda line_left
    ora line_left+1
    beq @done
    lda line_left
    bne :+
    dec line_left+1
:
    dec line_left
    ldx line_major
    jsr step
    ldy line_minor
    clc
    lda line_error
    adc line_delta,y
    sta line_error
    lda line_error+1
    adc line_delta+1,y
    sta line_error+1
    cmp line_delta+1,x
    bcc @plot
    bne @step_minor
    lda line_error
    cmp line_delta,x
    bcc @plot
@step_minor:
    sec
    lda line_error
    sbc line_delta,x
    sta line_error
    lda line_error+1
    sbc line_delta+1,x
    sta line_error+1
    ldx line_minor
    jsr step
    bra @plot
@done:
    clc
    rts

.endmacro

emit_line bitmap_line, plot8, line_axis, line_step
emit_line bitmap_line4, plot4, line_axis, line_step

.macro emit_line_axes axis, step
axis:
    sec
    lda bitmap_args+4,x
    sbc bitmap_args,x
    sta line_delta,x
    lda bitmap_args+5,x
    sbc bitmap_args+1,x
    sta line_delta+1,x
    sta line_direction,x
    bpl @done
    sec
    lda #0
    sbc line_delta,x
    sta line_delta,x
    lda #0
    sbc line_delta+1,x
    sta line_delta+1,x
@done:
    rts

step:
    lda line_direction,x
    bmi @down
    inc bitmap_args,x
    bne @done
    inc bitmap_args+1,x
    rts
@down:
    lda bitmap_args,x
    bne :+
    dec bitmap_args+1,x
:
    dec bitmap_args,x
@done:
    rts

.endmacro

emit_line_axes line_axis, line_step

.macro emit_frame routine, span, plot
routine:
    jsr span
@next:
    lda bitmap_y0
    cmp bitmap_y1
    beq @done
    inc bitmap_y0
    lda bitmap_y0
    cmp bitmap_y1
    beq routine
    plot
    lda bitmap_x0
    pha
    lda bitmap_x0+1
    pha
    lda bitmap_x1
    sta bitmap_x0
    lda bitmap_x1+1
    sta bitmap_x0+1
    plot
    pla
    sta bitmap_x0+1
    pla
    sta bitmap_x0
    bra @next
@done:
    clc
    rts

.endmacro

emit_frame bitmap_frame, bitmap_span, plot8
emit_frame bitmap_frame4, bitmap_write_span4, plot4

oval_top = $b65f
oval_height = native_workspace+$a0
oval_width = native_workspace+$a1
oval_previous = native_workspace+$a3
ring_right = native_workspace+$ac
oval_inset = native_workspace+$a5
oval_left = native_workspace+$a7
oval_right = native_workspace+$a9

; For each scanline, look up sqrt(1-t*t) at t in increments of 1/128.
; The unfilled inset on each side is floor(width * (1-sqrt(1-t*t))/2).
.macro emit_oval routine, frame, span, ring
routine:
    lda bitmap_y0
    sta oval_top
    stz oval_previous
    lda bitmap_y1
    sec
    sbc oval_top
    jeq @flat
    sta oval_height
    lda bitmap_x0
    sta oval_left
    lda bitmap_x0+1
    sta oval_left+1
    lda bitmap_x1
    sta oval_right
    sec
    sbc oval_left
    sta oval_width
    lda bitmap_x1+1
    sta oval_right+1
    sbc oval_left+1
    sta oval_width+1
@next:
    lda bitmap_y0
    sec
    sbc oval_top
    sta oval_inset
    lda bitmap_y1
    sec
    sbc bitmap_y0
    sec
    sbc oval_inset
    bcs :+
    eor #$ff
    inc a
:
    ; Compute floor(128 * distance / height) using seven fractional bits.
    ldx #128
    cmp oval_height
    beq @factor
    stz num_value
    ldx #7
@ratio:
    asl a
    bcs @subtract
    cmp oval_height
    bcc @bit
@subtract:
    sec
    sbc oval_height
    sec
@bit:
    rol num_value
    dex
    bne @ratio
    ldx num_value
@factor:
    lda oval_factor,x
    sta num_value
    stz num_value+1
    lda oval_width
    sta num_left
    lda oval_width+1
    sta num_left+1
    jsr graphics_multiply
    ; Floor the inset so an even-width cap retains its two central pixels.
    lda num_value+1
    sta oval_inset
    clc
    adc oval_left
    sta bitmap_x0
    lda oval_left+1
    adc #0
    sta bitmap_x0+1
    sec
    lda oval_right
    sbc oval_inset
    sta bitmap_x1
    lda oval_right+1
    sbc #0
    sta bitmap_x1+1
    lda bitmap_kind
    cmp #4
    bne @filled
    jsr ring
    bra @advance
@filled:
    jsr bitmap_set_width
    jsr span
@advance:
    lda bitmap_y0
    cmp bitmap_y1
    beq @done
    inc bitmap_y0
    jmp @next
@flat:
    jmp frame
@done:
    clc
    rts

; Start with a cap, then join each pair of adjacent scanline edges.
; The final join closes the outline even when the inset jumps sharply.
ring:
    lda bitmap_y0
    cmp oval_top
    beq @cap
    lda oval_inset
    sec
    sbc oval_previous
    bcs @closing
    eor #$ff
    inc a
    sta bitmap_width
    pha
    lda bitmap_x1
    sec
    sbc bitmap_width
    sta ring_right
    lda bitmap_x1+1
    sbc #0
    sta ring_right+1
    pla
    bra @edges
@closing:
    pha
    lda bitmap_x1
    sta ring_right
    lda bitmap_x1+1
    sta ring_right+1
    pla
    pha
    sta bitmap_width
    sec
    lda bitmap_x0
    sbc bitmap_width
    sta bitmap_x0
    bcs :+
    dec bitmap_x0+1
:
    pla
@edges:
    inc a
    sta bitmap_width
    stz bitmap_width+1
    jsr span
    lda ring_right
    sta bitmap_x0
    lda ring_right+1
    sta bitmap_x0+1
    bra @draw
@cap:
    jsr bitmap_set_width
@draw:
    lda oval_inset
    sta oval_previous
    jmp span

.endmacro

emit_oval bitmap_oval, bitmap_frame, bitmap_span, ring_span
emit_oval bitmap_oval4, bitmap_frame4, bitmap_write_span4, ring_span4

.segment "GRAPHICS_CORE"
.macro emit_oval_factors table
table:
    .byte 0,0,0,0,0,0,0,0,0,0,0,0,1,1,1,1
    .byte 1,1,1,1,2,2,2,2,2,2,3,3,3,3,4,4
    .byte 4,4,5,5,5,5,6,6,6,7,7,7,8,8,9,9
    .byte 9,10,10,11,11,11,12,12,13,13,14,14,15,15,16,17
    .byte 17,18,18,19,20,20,21,21,22,23,24,24,25,26,27,27
    .byte 28,29,30,31,31,32,33,34,35,36,37,38,39,40,41,42
    .byte 43,44,46,47,48,49,51,52,53,55,56,58,59,61,63,64
    .byte 66,68,70,72,74,76,78,81,83,86,89,93,96,100,105,112
    .byte 128
.endmacro

emit_oval_factors oval_factor

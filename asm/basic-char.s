; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BANNEX"

char_x = $ac00
char_y = $ac02
char_index = $ac03
char_length = $ac04
char_scan = $ac05
char_mask = $ac06
char_glyph = $ac08
char_style = $ac10
char_outline_row = $ac14
char_previous_row = $ac15
char_fill = $ac16
char_y_high = $ac17
char_paper = $ac18
graph_char_style = $ac19
char_clip = $ac23
graph_font_base = $ac2b
graph_font_bank = $ac2d
char_native = $ac5c
char_draw_width = $ac5d
char_draw_height = $ac5e
char_draw_baseline = $ac5f
char_custom = $ac6d

; These glyph bytes are scratch for custom font rendering instead of an 8x8 glyph.
font_row = char_glyph
font_stride = char_glyph+2
font_start_bit = char_glyph+4
font_bits_left = char_glyph+5
font_index = char_glyph+6
font_read = console_font_pointer

char_width = 8
char_height = 8
char_baseline = 6

char_underline = $01
char_bold = $02
char_italic = $04
char_outline = $08
char_reverse = $10

rom_gate char_call_video_bad, video_bad, 0
rom_gate char_call_video_expression, video_expression, 0
rom_gate char_call_video_comma, video_comma, 0
rom_gate char_call_video_byte, video_byte, 0
rom_gate char_call_video_end, video_end, 0
rom_gate char_call_keyword_quantity_keyword_rom, keyword_quantity_keyword_rom, 4
rom_gate char_save_string, string_save_operand, 4
rom_gate char_concat_string, string_concat, 0
rom_gate char_call_bitmap_row_address, bitmap_row_address, 8
rom_gate char_clear_window, graph_clear_window_rom, 8
rom_gate char_packed_row, screen88_char_row, 6
rom_gate char_packed_clear, screen88_clear_back, 6
basic_char_keyword_rom:
    lda screen_mode
    cmp #$80
    beq @parse_x
    cmp #screen_paged
    jne char_call_video_bad
@parse_x:
    jsr char_call_video_expression
    jcs char_call_video_bad
    lda num_value
    sta char_x
    lda num_value+1
    sta char_x+1
    beq @parse_y
    cmp #1
    jne char_call_keyword_quantity_keyword_rom
    lda char_x
    cmp #64
    jcs char_call_keyword_quantity_keyword_rom
@parse_y:
    jsr char_call_video_comma
    jcs char_call_video_bad
    jsr char_call_video_byte
    jcs char_call_video_bad
    cmp #240
    jcs char_call_keyword_quantity_keyword_rom
    sta char_y
    stz char_y_high
    jsr char_call_video_comma
    jcs char_call_video_bad
    jsr char_call_video_byte
    jcs char_call_video_bad
    sta bitmap_color
    lda screen_mode
    cmp #screen_paged
    bne @color_ready
    lda bitmap_color
    cmp #16
    jcs char_call_keyword_quantity_keyword_rom
@color_ready:
    lda #15
    sta char_fill
    jsr char_call_video_comma
    jcs char_call_video_bad
    stz num_depth
    jsr char_save_string
    jcs char_call_video_bad
    jsr char_concat_string
    jcs char_call_video_bad
    lda string_first_length
    sta char_length
    jsr char_call_video_end
    jcs char_call_video_bad
    lda #1
    sta char_paper
    stz char_clip
    stz char_native
    stz char_index
    stz char_style
@character:
    ldy char_index
    cpy char_length
    jeq @done
    lda $00
    pha
    lda string_source_bank
    sta $00
    lda (string_source),y
    tay
    pla
    sta $00
    tya
    jsr char_put_one
    inc char_index
    jmp @character
@done:
    clc
    rts

; BASIC and the native GRAPH entry share glyph lookup, pixels and controls.
char_put_one:
    jsr char_classify
    jcs char_control
    jsr char_prepare_metrics
    jcs @custom
    ldy char_y_high
    jne @advance
    ; Use Obsidian's ISO glyphs so ASCII case does not depend on the text face.
    stz char_mask
    asl
    rol char_mask
    asl
    rol char_mask
    asl
    rol char_mask
    clc
    adc #<(console_font+$1000)
    sta console_font_pointer
    lda char_mask
    adc #>(console_font+$1000)
    sta console_font_pointer+1
    jsr char_load_glyph
    jsr char_shape_glyph
    lda #char_outline
    bit char_style
    beq @start_rows
    jsr char_outline_metrics
    bra @start_rows
@custom:
    lda char_draw_width
    jeq @advance
@start_rows:
    stz char_scan
    stz char_previous_row
@row:
    lda char_custom
    beq @built_in_row
    jsr font_start_row
    bra @row_position
@built_in_row:
    jsr char_render_mask
    sta char_mask
@row_position:
    lda char_y
    clc
    adc char_scan
    tay
    lda char_y_high
    adc #0
    tax
    tya
    ; The public graphics cursor is a baseline. Clip rows above y=0.
    sec
    sbc char_draw_baseline
    tay
    txa
    sbc #0
    jcc @next_row
    jne @advance
    tya
    cmp #240
    jcs @advance
    sta bitmap_y0
    ldy char_clip
    beq @position
    cmp graph_window_origin+2
    jcc @next_row
    cmp graph_window_end+2
    jcs @advance
@position:
    lda char_x
    sta bitmap_x0
    lda char_x+1
    sta bitmap_x0+1
    lda screen_mode
    cmp #screen_paged
    bne @byte_row
    lda char_native
    bne @byte_row
    jsr char_packed_row
    jmp @next_row
@byte_row:
    jsr char_call_bitmap_row_address
    ldx #0
@pixel:
    lda char_x+1
    beq @draw
    cmp #1
    bne @advance
    txa
    clc
    adc char_x
    jcs @next_row
    cmp #64
    jcs @next_row
@draw:
    lda char_clip
    beq @mask_pixel
    jsr char_window_pixel
    bcc @mask_pixel
    jsr char_pixel_bit
    bra @transparent
@mask_pixel:
    jsr char_pixel_bit
    bcc @skip
    lda bitmap_color
    ldy char_scan
    iny
    cpy char_draw_height
    bne :+
    ldy char_style
    tya
    and #char_underline
    beq @stroke
    lda char_fill
    bra :+
@stroke:
    lda bitmap_color
:
    sta $9f23
    bra @next_pixel
@skip:
    lda #char_reverse
    bit char_style
    beq @transparent
    lda char_fill
    sta $9f23
    bra @next_pixel
@transparent:
    lda $9f23
@next_pixel:
    inx
    cpx char_draw_width
    bne @pixel
@next_row:
    lda char_custom
    beq :+
    jsr font_next_row
    bcs @advance
:
    inc char_scan
    lda char_scan
    cmp char_draw_height
    jne @row
@advance:
    clc
    lda char_x
    adc char_draw_width
    sta char_x
    bcc @done
    inc char_x+1
@done:
    rts

; Test the absolute X of the next glyph pixel against the active window.
; The caller already checked the physical bounds.
char_window_pixel:
    txa
    clc
    adc char_x
    tay
    lda char_x+1
    adc #0
    cmp graph_window_origin+1
    bcc @outside
    bne @right
    cpy graph_window_origin
    bcc @outside
@right:
    cmp graph_window_end+1
    bne @done
    cpy graph_window_end
@done:
    rts
@outside:
    sec
    rts

; Carry clear identifies the printable repertoire of the current font.
char_classify:
    cmp #$20
    bcc @control
    cmp #$7f
    rts
@control:
    sec
    rts

graph_get_char_size_rom:
    jsr char_classify
    bcs @control
    phx
    ldx #1
    stx char_native
    jsr char_prepare_metrics
    plx
    lda char_draw_baseline
    ldx char_draw_width
    ldy char_draw_height
    clc
    rts
@control:
    jsr char_next_format
    sec
    rts

graph_put_char_rom:
    pha
    lda #1
    sta char_native
    lda graph_window_active
    sta char_clip
    lda a:graph_r0
    sta char_x
    lda a:graph_r0+1
    sta char_x+1
    lda a:graph_r0+2
    sta char_y
    lda a:graph_r0+3
    sta char_y_high
    lda graph_stroke
    sta bitmap_color
    lda graph_fill
    sta char_fill
    lda graph_background
    sta char_paper
    lda graph_char_style
    sta char_style
    pla
    jsr char_put_one
    lda char_x
    sta a:graph_r0
    lda char_x+1
    sta a:graph_r0+1
    lda char_y
    sta a:graph_r0+2
    lda char_y_high
    sta a:graph_r0+3
    lda bitmap_color
    sta graph_stroke
    lda char_fill
    sta graph_fill
    lda char_style
    sta graph_char_style
    rts

; Shape the project's 8x8 glyph in place. Keep the advance fixed.
char_shape_glyph:
    ldy #0
@row:
    lda char_style
    and #char_italic
    beq @bold
    cpy #3
    bcs @bold
    lda char_glyph,y
    lsr a
    sta char_glyph,y
@bold:
    lda char_style
    and #char_bold
    beq @next
    lda char_glyph,y
    lsr a
    ora char_glyph,y
    sta char_glyph,y
@next:
    iny
    cpy #8
    bne @row
    rts

rom_gate char_outline_metrics, char_outline_metrics_rom, 6
.segment "FONTS"

; SCREEN $80 outlined CHAR uses the visible bounds of the built-in glyph.
; Reserve one pixel on each side for the outline, even for narrow punctuation.
; Leave native font metrics and the SCREEN $88 packed renderer alone.
char_outline_metrics_rom:
    lda char_native
    bne @done
    lda screen_mode
    cmp #$80
    bne @done
    lda #0
    ldy #7
@bounds:
    ora char_glyph,y
    dey
    bpl @bounds
    cmp #0
    beq @space
    ldx #0
@trim_right:
    lsr a
    bcs @width
    inx
    bra @trim_right
@width:
    ldy #3                  ; One ink column plus two outline columns.
    cmp #0
    beq @measure
:
    iny
    lsr a
    bne :-
@measure:
    cpy #9
    bcs @done              ; Wide glyphs retain the original eight-pixel cell.
    sty char_draw_width
    tya
    sec
    sbc #9
    sta char_outline_row
    txa
    clc
    adc char_outline_row    ; Positive means shift the glyph right.
    beq @done
    bmi @shift_left
    tax
@right:
    ldy #7
:
    lda char_glyph,y
    lsr a
    sta char_glyph,y
    dey
    bpl :-
    dex
    bne @right
    rts
@shift_left:
    tax
@left:
    ldy #7
:
    lda char_glyph,y
    asl a
    sta char_glyph,y
    dey
    bpl :-
    inx
    bne @left
@done:
    rts
@space:
    lda #3
    sta char_draw_width
    rts

.segment "BANNEX"
char_render_mask:
    ldy char_scan
    lda char_style
    and #char_underline
    beq @shape
    cpy #7
    bne @shape
    lda #$ff
    rts
@shape:
    lda char_style
    and #char_outline
    beq @plain
    lda char_glyph,y
    ora char_previous_row
    cpy #7
    beq :+
    ora char_glyph+1,y
:
    sta char_outline_row
    asl a
    ora char_outline_row
    sta char_mask
    lda char_outline_row
    lsr a
    ora char_mask
    sta char_mask
    lda char_glyph,y
    sta char_previous_row
    eor #$ff
    and char_mask
    rts
@plain:
    lda char_glyph,y
    rts

; A is a control byte, X the prior format. Return the new format in Y.
char_next_format:
    ldy #4
@style:
    cmp char_style_codes,y
    beq @set_style
    dey
    bpl @style
    cmp #$92
    beq @plain
    cmp #$0d
    beq @plain
    cmp #$8d
    beq @plain
    txa
    tay
    rts
@set_style:
    txa
    ora char_style_bits,y
    tay
    rts
@plain:
    ldy #0
    rts

char_control:
    pha
    ldx char_style
    jsr char_next_format
    sty char_style
    pla
    cmp #$0d
    beq @newline
    cmp #$8d
    beq @newline
    cmp #$0a
    beq @newline
    cmp #$11
    beq @down
    cmp #$91
    beq @up
    cmp #$08
    beq @left
    cmp #$14
    beq @left
    cmp #$13
    jeq @home
    cmp #$93
    beq @clear
    cmp #$01
    beq @swap
    ldx #15
@color:
    cmp char_color_codes,x
    beq @set_color
    dex
    bpl @color
    rts
@set_color:
    stx bitmap_color
    rts
@swap:
    lda bitmap_color
    ldx char_fill
    sta char_fill
    stx bitmap_color
    rts
@newline:
    jsr char_left_margin
@down:
    lda char_y
    clc
    adc #10
    sta char_y
    bcc @move_done
    inc char_y_high
@move_done:
    rts
@up:
    lda char_y
    sec
    sbc #10
    tay
    lda char_y_high
    sbc #0
    bcc @move_done
    sta char_y_high
    sty char_y
    rts
@left:
    lda char_x
    sec
    sbc #8
    tay
    lda char_x+1
    sbc #0
    bcc @done
    sty char_x
    sta char_x+1
@done:
    rts
@clear:
    lda char_clip
    beq @clear_all
    jsr char_clear_window
    bra @home
@clear_all:
    lda screen_mode
    cmp #screen_paged
    bne @clear8
    lda char_native
    bne @clear8
    lda char_paper
    jsr char_packed_clear
    bra @home
@clear8:
    lda char_paper
    jsr graphics_fill_bitmap
@home:
    stz char_y_high
    stz char_y
    lda char_clip
    beq char_left_margin
    lda graph_window_origin+2
    clc
    adc #9                 ; R49 home baseline relative to the window
    sta char_y
    bcc char_left_margin
    inc char_y_high
char_left_margin:
    stz char_x
    stz char_x+1
    lda char_clip
    beq @done
    lda graph_window_origin
    sta char_x
    lda graph_window_origin+1
    sta char_x+1
@done:
    rts

char_style_codes: .byte $04,$06,$0b,$0c,$12
char_style_bits: .byte char_underline,char_bold,char_italic,char_outline,char_reverse
char_color_codes:
    .byte $90,$05,$1c,$9f,$9c,$1e,$1f,$9e,$81,$95,$96,$97,$98,$99,$9a,$9b

.segment "CODE"

.segment "BANNEX"
rom_gate char_load_glyph, char_load_glyph_rom, 6
.segment "FONTS"
char_load_glyph_rom:
    ldy #0
@glyph:
    lda (console_font_pointer),y
    sta char_glyph,y
    iny
    cpy #8
    bne @glyph
    rts

font_bank_nmi:
    rti
.segment "FONT_VECTORS"
    .word font_bank_nmi, reset, irq_entry

.segment "BANNEX"
graph_set_font_rom:
    lda a:graph_r0+1
    cmp #$9f
    beq @default
    cmp #$c0
    bcs @default
    sta graph_font_base+1
    lda a:graph_r0
    sta graph_font_base
    lda disk_transfer_bank
    sta graph_font_bank
    rts
@default:
    stz graph_font_base
    stz graph_font_base+1
    rts

; A is a printable character. Keep BASIC CHAR on its usual built-in face.
; Return A unchanged for built-in lookup, or carry set with custom metrics.
char_prepare_metrics:
    pha
    stz char_custom
    lda #char_width
    sta char_draw_width
    lda #char_height
    sta char_draw_height
    lda #char_baseline
    sta char_draw_baseline
    lda char_native
    beq @built_in
    lda graph_font_base
    ora graph_font_base+1
    beq @built_in
    pla
    jsr font_prepare_glyph
    bcs @invalid
    inc char_custom
    sec
    rts
@invalid:
    stz char_draw_width
    stz char_draw_height
    stz char_draw_baseline
    sec
    rts
@built_in:
    pla
    clc
    rts

font_prepare_glyph:
    sec
    sbc #$20
    asl
    sta font_index
    lda graph_font_base
    sta font_read
    lda graph_font_base+1
    sta font_read+1
    jsr font_read_byte
    sta char_draw_baseline
    jsr font_read_byte
    sta font_stride
    jsr font_read_byte
    sta font_stride+1
    jsr font_read_byte
    cmp #0
    jeq @invalid
    sta char_draw_height
    jsr font_read_word
    jcs @invalid
    clc
    adc font_index
    bcc :+
    inx
    jeq @invalid
:
    ; Save the address of the bitmap offset while reading the index table.
    sta font_row
    lda font_read+1
    pha
    lda font_read
    pha
    lda font_row
    jsr font_point_at_offset
    jcs @bad_table
    jsr font_read_word
    jcs @bad_table
    sta font_index
    stx font_index+1
    jsr font_read_word
    jcs @bad_table
    sta font_row
    stx font_row+1
    sec
    sbc font_index
    sta char_draw_width
    txa
    sbc font_index+1
    jne @bad_table
    lda char_draw_width
    jeq @bad_table

    ; The last pixel's byte index must be less than the row stride.
    lda font_row
    sec
    sbc #1
    sta font_row
    bcs :+
    dec font_row+1
:
    .repeat 3
        lsr font_row+1
        ror font_row
    .endrepeat
    lda font_row
    cmp font_stride
    lda font_row+1
    sbc font_stride+1
    jcs @bad_table

    pla
    sta font_read
    pla
    sta font_read+1
    jsr font_read_word
    bcs @invalid
    jsr font_point_at_offset
    bcs @invalid
    ; Convert the glyph's bit index to a row byte offset and initial shift.
    lda font_index
    and #7
    sta font_start_bit
    .repeat 3
        lsr font_index+1
        ror font_index
    .endrepeat
    clc
    lda font_read
    adc font_index
    sta font_row
    lda font_read+1
    adc font_index+1
    sta font_row+1
    rts
@bad_table:
    pla
    pla
@invalid:
    sec
    rts

; Read a little-endian word from the current stream, returning low A/high X.
font_read_word:
    jsr font_read_byte
    bcs @done
    pha
    jsr font_read_byte
    tax
    pla
@done:
    rts

; A/X is an offset relative to the selected font record.
font_point_at_offset:
    clc
    adc graph_font_base
    sta font_read
    txa
    adc graph_font_base+1
    sta font_read+1
    rts

; Keep reads in the region where the header lives, away from mapped I/O and ROM.
font_read_byte:
    lda graph_font_base+1
    cmp #$9f
    lda font_read+1
    bcs @banked
    cmp #$9f
    bcs @bad
    lda (font_read)
    bra @next
@banked:
    cmp #$a0
    bcc @bad
    cmp #$c0
    bcs @bad
    lda graph_font_bank
    sta $00
    lda (font_read)
    stz $00
@next:
    inc font_read
    bne :+
    inc font_read+1
:
    clc
    rts
@bad:
    lda #0
    sec
    rts

font_start_row:
    lda font_row
    sta font_read
    lda font_row+1
    sta font_read+1
    jsr font_read_byte
    ldy font_start_bit
    beq @aligned
@shift:
    asl
    dey
    bne @shift
@aligned:
    sta char_mask
    lda #8
    sec
    sbc font_start_bit
    sta font_bits_left
    rts

font_next_row:
    clc
    lda font_row
    adc font_stride
    sta font_row
    lda font_row+1
    adc font_stride+1
    sta font_row+1
    rts

char_pixel_bit:
    lda char_custom
    beq @shift
    lda font_bits_left
    bne @consume
    jsr font_read_byte
    sta char_mask
    lda #8
    sta font_bits_left
@consume:
    dec font_bits_left
@shift:
    asl char_mask
    rts

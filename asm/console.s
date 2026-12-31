; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

; Console state shares page $98 with the relocated BASIC workspace.
console_low_state = native_workspace+$40
console_state = native_workspace+$40
numeric_state = $b770
.assert editor_links+editor_link_count <= native_workspace+$a0, error, "Console state overlaps graphics workspace"
.assert basic_program_top <= disk_ram_limit, error, "BASIC arena overlaps disk state"

screen_column = console_low_state+$00
screen_row = console_low_state+$01
native_screen_codes = $0259
console_iso_face = $025a
console_verbatim = console_low_state+$02
screen_width = console_low_state+$03
screen_height = console_low_state+$04
screen_mode = console_low_state+$05
console_signal = console_low_state+$08
startup_screen_mode = console_low_state+$0c
console_crt_safe = console_low_state+$0e
console_font_pointer = $9d
console_attribute = $0376 ; Shared with native text clients
font_ram = $0342

rom_gate console_init, console_init_rom, 12
rom_gate console_screen, console_screen_rom, 12

.segment "BANNEX"
rom_gate init_font, console_upload_font, 0
console_init_rom:
    stz graph_window_active
    stz graph_font_base
    stz graph_font_base+1
    stz native_screen_codes
    stz console_verbatim
    lda #1
    sta console_attribute
    ; Full 640x480 VGA in a 128x64, 1bpp VERA map. Each map row is $100 bytes.
    lda #2
    sta $9f25
    stz $9f29
    lda #160
    sta $9f2a
    stz $9f2b
    lda #240
    sta $9f2c
    stz $9f25
    stz $9f2c
    lda #$60
    sta $9f34
    lda #$d8
    sta $9f35
    lda #$f8
    sta $9f36             ; Character glyphs at VRAM $1F000.
    stz $9f37
    stz $9f38
    stz $9f39
    stz $9f3a
    lda #$80              ; Initial upload also resets native screen state.
    jsr init_font
    lda startup_screen_mode
    jsr console_screen_rom
    jmp panel_apply_startup

; Initialize the 128 by 64 text backing map once at BASIC startup.
; Native clients may reuse scroll and map settings outside the console
; viewport. A mode change still clears only its visible cells.
console_blank_cold_map:
    stz $9f25
    stz $9f20
    lda #$b0
    sta $9f21
    lda #$11
    sta $9f22
    lda #$20
    ldy console_attribute
@row:
    ldx #128
@cell:
    sta $9f23
    sty $9f23
    dex
    bne @cell
    ldx $9f21
    cpx #$f0
    bcc @row
    rts

rom_gate screen_clear_gate, console_clear_text, 0
; A=R49 text modes 0 through 11. Mode changes clear the visible viewport.
console_screen_rom:
    stz wide_first
    stz console_crt_safe
    sta screen_mode
    pha
    stz $9f25
    lda console_signal
    ora #$20
    sta $9f29
    pla
    tax
    lda console_width,x
    sta screen_width
    lda console_height,x
    sta screen_height
    lda #2
    sta $9f25
    ; VERA measures horizontal positions in units of four pixels and
    ; vertical positions in units of two. Center within 640 by 480.
    lda #160
    sec
    sbc console_window_width,x
    lsr
    sta $9f29
    clc
    adc console_window_width,x
    sta $9f2a
    lda #240
    sec
    sbc console_window_height,x
    lsr
    sta $9f2b
    clc
    adc console_window_height,x
    sta $9f2c
    stz $9f25
    lda console_hscale,x
    sta $9f2a
    lda console_vscale,x
    sta $9f2b
    jmp screen_clear_gate

console_width: .byte 80,80,40,40,40,20,20,22,64,64,32,32
console_height: .byte 60,30,60,30,15,30,15,23,50,25,50,25
console_hscale: .byte 128,128,64,64,64,32,32,64,128,128,64,64
console_vscale: .byte 128,64,128,64,32,64,32,64,128,64,128,64
console_window_width: .byte 160,160,160,160,160,160,160,88,128,128,128,128
console_window_height: .byte 240,240,240,240,240,240,240,184,200,200,200,200

.segment "CODE"
console_clear_text:
    stz screen_row
    stz screen_column
    ldx #editor_link_count-1
@unlink:
    stz editor_links,x
    dex
    bpl @unlink
@clear:
    jsr console_clear_row
    inc screen_row
    lda screen_row
    cmp screen_height
    bcc @clear
    stz screen_row
    rts

; A=character, preserves X/Y. Output marks at most two linked rows.
console_putc:
    bit seq_emitting
    bvc @screen
    ; Bit 0 distinguishes PRINT# on the DOS command channel.
    pha
    lda seq_emitting
    lsr
    pla
    jcc seq_emit_byte
    phx
    ldx seq_target
    cpx #command_capacity
    bcs @overflow
    sta command_buffer,x
    inc seq_target
    plx
    rts
@overflow:
    ldx #$80
    stx seq_target
    plx
    rts
@screen:
    cmp #13
    beq console_end_statement
console_put_glyph:
    jsr console_encode_cell
console_put_glyph_raw:
    jsr console_write_cell_raw
    inc screen_column
    lda screen_column
    cmp screen_width
    bcc console_done
    phx
    ldx screen_row
    lda editor_links,x
    eor #1
    pha
    jsr console_wrap_row
    ldx screen_row
    pla
    sta editor_links,x
    plx
    rts

; A newline immediately after a wrap leaves the cursor at the wrapped position.
console_end_statement:
    lda screen_column
    bne console_newline
    phx
    ldx screen_row
    lda editor_links,x
    beq @new
    stz editor_links,x
    plx
    rts
@new:
    plx

; A hard return moves the cursor without erasing an existing row.
; Like a soft wrap, bottom-row scrolling still opens a blank row.
console_newline:
    jsr console_wrap_row
    phx
    ldx screen_row
    stz editor_links,x
    plx
console_done:
    rts

; A soft wrap continues on the existing row. Scrolling still opens a blank row.
console_wrap_row:
    stz screen_column
    inc screen_row
    lda screen_row
    cmp screen_height
    bcc console_done
    bra console_scroll_row

console_next_row:
    stz screen_column
    inc screen_row
    lda screen_row
    cmp screen_height
    bcc console_clear_row
console_scroll_row:
    dec screen_row
    jsr console_scroll_up
    jmp console_clear_row

console_clear_row:
    phx
    phy
    jsr console_position
    ldx screen_width
    ldy #$20
    lda console_attribute
@blank:
    sty $9f23
    sta $9f23
    dex
    bne @blank
    ply
    plx
    rts

; Ports ADDR0 and ADDR1 copy disjoint rows from top to bottom.
console_scroll_up:
    phx
    phy
    stz $9f25
    stz $9f20
    lda #$b0
    sta $9f21
    lda #$11
    sta $9f22
    lda #1
    sta $9f25
    stz $9f20
    lda #$b1
    sta $9f21
    lda #$11
    sta $9f22
    ldy screen_height
    dey
    ldx #0
@page:
    lda $9f24
    sta $9f23
    inx
    bne @page
    dey
    bne @page
    ldx #0
@metadata:
    lda editor_links+1,x
    sta editor_links,x
    inx
    cpx screen_row
    bcc @metadata
    stz editor_links
    stz editor_links,x
    lda editor_input_row
    beq @cursor
    dec editor_input_row
@cursor:
    stz $9f25
    ply
    plx
    rts

console_write_cell:
    jsr console_encode_cell
console_write_cell_raw:
    pha
    jsr console_position
    pla
    sta $9f23
    lda console_attribute
    sta $9f23
    rts

console_position:
    ; The console always uses its fixed 128-column text backing map.
    ; Use the cached cursor coordinates without borrowing the caller's X/Y.
    stz $9f25
    lda screen_column
    asl a
    sta $9f20
    lda screen_row
    clc
    adc #$b0
    sta $9f21
    lda #$11
    sta $9f22
    rts

.segment "BANNEX"
console_upload_font_rom:
    cmp #$80
    bne @face
    stz $0377             ; Screen-code mask used by native screen clients.
    stz $037b             ; Native cursor state and saved cell.
    stz $037e
    stz $0380
    stz $0383
    lda #1
    sta console_attribute
    lda #0
@face:
    sta console_face
    tax
    stz console_iso_face
    cpx #2
    bne :+
    lda #$9f
    sta iso_glyph
    dec console_iso_face
:
    lda console_font_modes,x
    sta kernal_charset_mode
    ldy #font_code_end-font_code-1
@install:
    lda font_code,y
    sta font_ram,y
    dey
    bpl @install
    stz $9f25
    lda #<console_font
    sta console_font_pointer
    cpx #2
    bcs @page
    txa
    clc
    adc #3
    tax
@page:
    lda console_font_pages,x
    sta console_font_pointer+1
    stz $9f20
    lda #$f0
    sta $9f21
    lda #$11
    sta $9f22
    jmp font_ram

; Execute from fixed RAM while ROM bank 6 supplies the font data.
font_code:
    php
    sei
    lda $01
    pha
    lda #6
    sta $01
    ldx #8
    ldy #0
@byte:
    lda (console_font_pointer),y
    sta $9f23
    iny
    bne @byte
    inc console_font_pointer+1
    dex
    bne @byte
    pla
    sta $01
    plp
    rts
font_code_end:
.assert font_ram+font_code_end-font_code <= save_copy_ram, error, "Font uploader crosses bank copier"

.segment "BANNEX"
console_font_modes: .byte 2, 3, $41
.segment "BANNEX"
console_font_pages:
    .byte >console_font, >(console_font+$0800), >(console_font+$1000), >native_console_font, >(native_console_font+$0800)
.segment "FONTS"
console_font:
.incbin "fonts.bin"
native_console_font:
.incbin "native-fonts.bin"
.segment "CODE"

; Scroll display down one row. Reverse row order avoids overlap.
console_scroll_down:
    phx
    phy
    ldy screen_height
    dey
    ldx #0
@row:
    stz $9f25
    stz $9f20
    tya
    clc
    adc #$b0
    sta $9f21
    lda #$11
    sta $9f22
    lda #1
    sta $9f25
    stz $9f20
    tya
    clc
    adc #$af
    sta $9f21
    lda #$11
    sta $9f22
@page:
    lda $9f24
    sta $9f23
    inx
    bne @page
    lda editor_links-1,y
    sta editor_links,y
    dey
    bne @row
    stz editor_links
    stz editor_links+1
    lda editor_input_row
    inc a
    cmp screen_height
    bcs @done
    sta editor_input_row
@done:
    stz $9f25
    ply
    plx
    rts

.segment "CODE"
; Convert PETSCII bytes to the tile index for the selected face.
; The ISO face and EDIT's existing raw I/O path use identity encoding.
console_encode_cell:
    bit edit_charset
    bvs @done
    bit console_iso_face
    bmi @done
    cmp #$ff
    beq @pi
    cmp #$40
    bcc @done
    cmp #$60
    bcc @low
    cmp #$80
    bcc @mid
    cmp #$a0
    bcc @done
    cmp #$c0
    bcc @high
    and #$7f
    rts
@low:
    and #$1f
    rts
@mid:
    eor #$20
    rts
@high:
    eor #$c0
@done:
    rts
@pi:
    lda #$5e
    rts

.segment "CODE"
native_console_character:
    bit edit_charset
    bvs @ordinary
    bit console_verbatim
    bmi @ordinary
    jsr editor_move
    bcs :+
    rts
:
    cmp #$0e
    beq @select
    cmp #$8e
    bne @ordinary
@select:
    ldx #$80
    stx native_screen_codes
@ordinary:
    jmp basic_print_character

.segment "BANNEX"
console_restore_interpreter_font_rom:
    bit native_screen_codes
    bpl @done
    stz native_screen_codes
    lda console_face
    jsr console_upload_font_rom
@done:
    clc
    rts

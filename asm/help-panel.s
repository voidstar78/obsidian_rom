; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "HELP_ROM"
rom_gate help_key, keyboard_get, 0
rom_gate help_clock_poll, basic_clock_poll, 0
rom_gate help_plain_screen, console_clear_text, 0
rom_gate help_encode, console_encode_cell, 0
rom_gate help_status_ram, system_ram_kib_rom, 12
rom_gate help_capacity, system_loram_capacity_rom, 12
rom_gate help_free, math_fre, 0
rom_gate help_status_cpu, system_cpu_rom, 12
rom_gate help_number, num_print_unsigned, 0
rom_gate help_putc, console_putc, 0

help_columns = 64
help_rows = 25
help_category_row = 2
help_first_rule = 3
help_topic_row = 4
help_topic_columns = 4
help_second_rule = 7
help_detail_row = 8
help_detail_rows = 16
help_report_row = 25
help_report_end = 60
help_map_page = $b0                  ; $1B000, 128 cells per map row

; Foreground statement scratch in system RAM bank 0, already selected by
; files_dispatch. The system report uses separate SAVE and numeric scratch.
help_state = statement_string_buffer
help_saved_mode = help_state
help_saved_width = help_state+1
help_saved_height = help_state+2
help_saved_color = help_state+3
help_saved_ctrl = help_state+4
help_saved_fx = help_state+5
help_saved_addr0 = help_state+6
help_saved_addr1 = help_state+9
help_saved_dc = help_state+12
help_saved_geometry = help_state+16
help_saved_layer = help_state+20
help_focus = help_state+27
help_category = help_state+28
help_option = help_state+29
help_page = help_state+30
help_count = help_state+31
help_first = help_state+32
help_topics = help_state+33
help_item = help_state+34
help_color = help_state+35
help_index = help_state+36
help_line = help_state+37
help_report_lines = help_state+38
help_report_ready = help_state+39
help_paper = help_state+40           ; background nibble in text attributes
help_bar = help_state+41
help_free_bytes = help_state+42
help_max_bytes = help_state+44
help_ram_kib = help_state+46
help_cpu_type = help_state+48
help_page_column = help_state+49
help_category_topics = help_page_column+1
help_category_pages = help_category_topics+help_category_total
.assert help_category_pages+help_category_total <= statement_string_buffer+$100, error, "HELP workspace overflow"

help_interactive:
    lda save_src
    pha
    lda save_src+1
    pha
    jsr help_load_status
    jsr help_enter
    stz help_focus
    lda #help_category_total-1
    sta help_category              ; Preserve the original system report.
    stz help_report_ready
    ldx #help_category_total-1
@clear_history:
    stz help_category_topics,x
    stz help_category_pages,x
    dex
    bpl @clear_history
    stz help_option
@topic:
    stz help_page
@draw:
    jsr help_draw
@read:
    jsr help_clock_poll
    jsr help_key
    cmp #27
    jeq @exit
    cmp #3
    jeq @exit
    cmp #$09                     ; Tab
    beq @tab
    cmp #$18                     ; Shift+Tab
    beq @tab
    cmp #$82                     ; Page Up
    jeq @page_up
    cmp #$02                     ; Page Down
    jeq @page_down
    ldx help_focus
    bne @topics
    bra @tabs
@tab:
    lda help_focus
    eor #1                       ; Two sections, so either direction wraps.
    sta help_focus
    bra @draw
@tabs:
    ldx help_category
    cmp #$9d
    beq @prev_category
    cmp #$1d
    bne @read
    inx
    cpx #help_category_total
    bcc @select_category
    ldx #0
    bra @select_category
@prev_category:
    dex
    bpl @select_category
    ldx #help_category_total-1
@select_category:
    ldy help_category
    lda help_option
    sta help_category_topics,y
    lda help_page
    sta help_category_pages,y
    stx help_category
    lda help_category_topics,x
    sta help_option
    lda help_category_pages,x
    sta help_page
    jmp @draw
@topics:
    ldx help_option
    cmp #$91                     ; Up stays in this column.
    beq @topic_up
    cmp #$11
    beq @topic_down
    cmp #$9d
    beq @topic_left
    cmp #$1d
    jne @read

    ; Horizontal moves never wrap into the adjacent row.
    txa
    and #help_topic_columns-1
    cmp #help_topic_columns-1
    jeq @read
    inx
    bra @check_topic
@topic_left:
    txa
    and #help_topic_columns-1
    jeq @read
    dex
    bra @select_topic
@topic_up:
    txa
    sec
    sbc #help_topic_columns
    jcc @read
    tax
    bra @select_topic
@topic_down:
    txa
    clc
    adc #help_topic_columns
    tax
@check_topic:
    ; The final row can be incomplete. Leave selection and page intact
    ; when an arrow points at an empty cell.
    cpx help_topics
    jcs @read
@select_topic:
    stx help_option
    jmp @topic
@page_up:
    lda help_page
    jeq @read
    dec help_page
    jmp @draw
@page_down:
    lda help_page
    inc a
    cmp help_count
    jcs @read
    sta help_page
    jmp @draw
@exit:
    jsr help_leave
    pla
    sta save_src+1
    pla
    sta save_src
    clc
    rts

; Configure the SCREEN 9 viewport directly. The normal mode selector clears
; bitmap pages when it reenters a graphics mode, so HELP never calls it.
; L0 and sprite registers, bitmap pixels, and the palette are untouched.
help_enter:
    lda screen_mode
    sta help_saved_mode
    lda screen_width
    sta help_saved_width
    lda screen_height
    sta help_saved_height
    lda console_attribute
    sta help_saved_color
    php
    sei
    lda $9f25
    sta help_saved_ctrl
    stz $9f25
    ldx #2
@addr0:
    lda $9f20,x
    sta help_saved_addr0,x
    dex
    bpl @addr0
    ldx #3
@dc:
    lda $9f29,x
    sta help_saved_dc,x
    dex
    bpl @dc
    ldx #6
@layer:
    lda $9f34,x
    sta help_saved_layer,x
    dex
    bpl @layer
    lda #1
    sta $9f25
    ldx #2
@addr1:
    lda $9f20,x
    sta help_saved_addr1,x
    dex
    bpl @addr1
    lda #2
    sta $9f25
    ldx #3
@geometry:
    lda $9f29,x
    sta help_saved_geometry,x
    lda help_screen9_bounds,x
    sta $9f29,x
    dex
    bpl @geometry

    ; VERA versions with one DCSEL bit do not expose FX_CTRL.
    stz help_saved_fx
    lda #4
    sta $9f25
    lda $9f25
    and #$0f
    cmp #4
    bne @display
    lda $9f29
    sta help_saved_fx
    stz $9f29
@display:
    stz $9f25
    lda help_saved_dc
    and #$0f
    sta $9f29                    ; Blank during setup.
    lda #128
    sta $9f2a
    lda #64
    sta $9f2b
    stz $9f2c
    lda #$60
    sta $9f34
    lda #$d8
    sta $9f35
    lda #$f8
    sta $9f36
    stz $9f37
    stz $9f38
    stz $9f39
    stz $9f3a
    lda help_paper
    lsr a
    lsr a
    lsr a
    lsr a
    sta $9f2c
    lda help_paper
    ora #1
    sta console_attribute
    lda #9
    sta screen_mode
    lda #help_columns
    sta screen_width
    lda #help_rows
    sta screen_height
    plp
    rts

help_leave:
    ; Return to a clean console in the caller's mode. Clear the temporary
    ; text plus any larger caller viewport, using the caller's attribute.
    lda help_saved_color
    sta console_attribute
    lda #help_rows
    ldx help_report_ready
    beq :+
    lda #help_report_end
:
    cmp help_saved_height
    bcs :+
    lda help_saved_height
:
    sta screen_height
    lda #help_columns
    cmp help_saved_width
    bcs :+
    lda help_saved_width
:
    sta screen_width
    jsr help_plain_screen
    lda help_saved_mode
    sta screen_mode
    lda help_saved_width
    sta screen_width
    lda help_saved_height
    sta screen_height

    php
    sei
    stz $9f25
    lda help_saved_dc
    and #$0f
    sta $9f29
    ldx #6
@layer:
    lda help_saved_layer,x
    sta $9f34,x
    dex
    bpl @layer
    ldx #3
@dc:
    lda help_saved_dc,x
    sta $9f29,x
    dex
    bne @dc
    lda #2
    sta $9f25
    ldx #3
@geometry:
    lda help_saved_geometry,x
    sta $9f29,x
    dex
    bpl @geometry
    ldx help_saved_fx
    beq :+
    lda #4
    sta $9f25
    stx $9f29
:
    lda #1
    sta $9f25
    ldx #2
@addr1:
    lda help_saved_addr1,x
    sta $9f20,x
    dex
    bpl @addr1
    stz $9f25
    ldx #2
@addr0:
    lda help_saved_addr0,x
    sta $9f20,x
    dex
    bpl @addr0
    lda help_saved_dc
    sta $9f29
    lda help_saved_ctrl
    sta $9f25
    plp
    rts

help_screen9_bounds: .byte 16,144,20,220

; A=row, X=column. Build each frame in the hidden right half of the
; existing text map. The display keeps showing the previous frame until
; the complete new tile rows are copied into its visible left half.
help_at:
    pha
    txa
    ora #$40
    tax
    pla
help_at_left:
    stz $9f25
    clc
    adc #help_map_page
    sta $9f21
    txa
    asl a
    sta $9f20
    lda #$11
    sta $9f22
    rts

.macro help_message message
    lda #<message
    ldy #>message
    jsr help_string
.endmacro

help_load_status:
    ; FRE performs BASIC's normal string collection. Take the snapshot
    ; before reserving the foreground statement workspace.
    jsr help_free
    lda num_value
    sta help_free_bytes
    lda num_value+1
    sta help_free_bytes+1
    jsr help_capacity
    lda num_value
    sta help_max_bytes
    lda num_value+1
    sta help_max_bytes+1
    jsr help_status_ram
    lda num_value
    sta help_ram_kib
    lda num_value+1
    sta help_ram_kib+1
    jsr help_status_cpu
    sta help_cpu_type
    stz help_paper
    lda startup_options
    and #option_blue_background
    beq @black
    lda #$60
    sta help_paper
    lda #$57                     ; Yellow on green with blue body.
    bra @bar
@black:
    lda #$67
@bar:
    sta help_bar
    rts

help_draw:
    jsr help_draw_frame
    lda help_bar
    and #$f0
    ora #1                       ; White legend text on the themed bar.
    sta help_color
    ldx #1
    lda #0
    jsr help_at
    help_message help_title
    help_message help_controls
    stz help_index
@tabs:
    ldx help_index
    lda help_tab_columns,x
    tax
    lda #help_category_row
    jsr help_at
    lda help_category
    ldy #0
    jsr help_menu_color
    lda help_index
    asl a
    tay
    lda help_category_labels,y
    pha
    lda help_category_labels+1,y
    tay
    pla
    jsr help_menu_label
    inc help_index
    lda help_index
    cmp #help_category_total
    bcc @tabs

    ldx help_category
    lda help_category_count,x
    sta help_topics
    lda help_category_start,x
    sta help_first
    clc
    adc help_option
    sta help_item
    stz help_index
@topics:
    lda help_index
    and #help_topic_columns-1
    .repeat 4
        asl a
    .endrepeat
    tax
    lda help_index
    lsr a
    lsr a
    clc
    adc #help_topic_row
    jsr help_at
    lda help_option
    ldy #1
    jsr help_menu_color
    lda help_index
    clc
    adc help_first
    jsr help_topic_label
    inc help_index
    lda help_index
    cmp help_topics
    bcc @topics

    ldx help_category
    cpx #help_category_total-1
    beq @info
    ldx help_item
    lda help_page_count,x
    sta help_count
    lda help_page_start,x
    clc
    adc help_page
    asl a
    tax
    lda help_page_text,x
    sta save_src
    lda help_page_text+1,x
    sta save_src+1
    jsr help_paragraph
    bra @footer
@info:
    jsr help_info
@footer:
    jsr help_footer
    jsr help_present
    lda help_saved_dc
    and #$0f
    ora #$20
    sta $9f29
    rts

help_draw_frame:
    stz help_line
@row:
    ldx #0
    lda help_line
    jsr help_at
    ldy help_line
    beq @bar
    cpy #help_rows-1
    beq @bar
    lda help_paper
    ora #1
    ldy #$20
    ldx help_line
    cpx #help_first_rule
    beq @rule
    cpx #help_second_rule
    bne @fill
@rule:
    ldy #$40                      ; Horizontal PETSCII line in native font.
    lda help_paper
    ora #3
    ldx console_iso_face
    bpl @fill
    ldy #$2d                      ; ISO has a dash where PETSCII has art.
    bra @fill
@bar:
    lda help_bar
    ldy #$20
@fill:
    ldx #help_columns
@cell:
    sty $9f23
    sta $9f23
    dex
    bne @cell
    inc help_line
    lda help_line
    cmp #help_rows
    bcc @row
    rts

help_present:
    stz help_line
@row:
    lda #1
    sta $9f25
    lda #$80
    sta $9f20
    lda help_line
    clc
    adc #help_map_page
    sta $9f21
    lda #$11
    sta $9f22
    ldx #0
    lda help_line
    jsr help_at_left
    ldx #help_columns*2
@byte:
    lda $9f24
    sta $9f23
    dex
    bne @byte
    inc help_line
    lda help_line
    cmp #help_rows
    bcc @row
    rts

help_footer:
    ; Use the existing unsigned number renderer in the hidden columns.
    lda seq_emitting
    pha
    stz seq_emitting
    lda #128
    sta screen_width
    lda #65
    sta screen_column
    lda #help_rows-1
    sta screen_row
    lda help_bar
    sta console_attribute
    lda help_cpu_type
    beq @c02
    ldx #help_footer_816-help_status_text
    bra @cpu
@c02:
    ldx #help_footer_c02-help_status_text
@cpu:
    jsr help_footer_text
    lda help_ram_kib
    ldx help_ram_kib+1
    jsr help_footer_number
    ldx #help_footer_ram-help_status_text
    jsr help_footer_text
    lda help_free_bytes
    ldx help_free_bytes+1
    jsr help_footer_number
    lda #'/'
    jsr help_putc
    lda help_max_bytes
    ldx help_max_bytes+1
    jsr help_footer_number
    lda #help_columns
    sta screen_width
    lda help_paper
    ora #1
    sta console_attribute
    pla
    sta seq_emitting

    lda help_page
    inc a
    jsr help_digit_count
    stx help_page_column
    lda help_count
    jsr help_digit_count
    txa
    clc
    adc help_page_column
    sta help_page_column
    lda #help_columns-1
    sec
    sbc help_page_column
    tax
    lda #help_rows-1
    jsr help_at
    lda help_bar
    sta help_color
    lda help_page
    inc a
    jsr help_page_number
    lda #'/'
    jsr help_glyph
    lda help_count
    jmp help_page_number

help_footer_text:
    lda help_status_text,x
    beq @done
    jsr help_putc
    inx
    bra help_footer_text
@done:
    rts

help_footer_number:
    sta num_value
    stx num_value+1
    jmp help_number

help_digit_count:
    ldx #1
    cmp #10
    bcc @done
    inx
    cmp #100
    bcc @done
    inx
@done:
    rts

help_status_text:
help_footer_c02: .asciiz "65C02  RAM "
help_footer_816: .asciiz "65C816  RAM "
help_footer_ram: .asciiz "K  LORAM FREE/MAX "

; A is the selected index, Y is this section's focus value.
; The focused label gets a light-gray background and two black marks.
help_menu_color:
    cmp help_index
    bne @plain
    cpy help_focus
    bne @selected
    lda #$f0
    bra @color
@selected:
    lda #3
    bra @paper
@plain:
    lda #1
@paper:
    ora help_paper
@color:
    sta help_color
    rts

help_topic_label:
    asl a
    tax
    lda help_topic_labels,x
    ldy help_topic_labels+1,x
    ; Fall through.
help_menu_label:
    pha
    phy
    lda help_color
    cmp #$f0
    beq @marked
    lda #' '
    bra @left
@marked:
    lda #'*'
@left:
    jsr help_glyph
    ply
    pla
    jsr help_string
    lda help_color
    cmp #$f0
    bne @done
    lda #'*'
    jmp help_glyph
@done:
    rts

help_string:
    sta save_src
    sty save_src+1
    ldy #0
@next:
    lda (save_src),y
    beq @done
    jsr help_styled_cell
    iny
    bra @next
@done:
    rts

; High-bit catalog bytes change the foreground and retain the current
; background, whether drawing body text or the top-bar legend.
help_styled_cell:
    cmp #$80
    bcc help_glyph
    cmp #$90
    bcs help_repeat_spaces
    and #$0f
    pha
    lda help_color
    and #$f0
    sta help_color
    pla
    tsb help_color
    rts

; $90 through $CD encode two through 63 ordinary spaces.
help_repeat_spaces:
    sbc #$8e                  ; Carry is set by the preceding comparison.
    phx
    tax
@space:
    lda #' '
    sta $9f23
    lda help_color
    sta $9f23
    dex
    bne @space
    plx
    rts

help_glyph:
    jsr help_encode
    sta $9f23
    lda help_color
    sta $9f23
    rts

help_paragraph:
    lda #help_detail_row
    sta help_line
    ldx #1
    jsr help_at
    lda help_paper
    ora #1
    sta help_color
    ldy #0
@next:
    lda (save_src)
    beq @done
    cmp #13
    beq @newline
    jsr help_styled_cell
@advance:
    inc save_src
    bne @next
    inc save_src+1
    bra @next
@newline:
    inc help_line
    lda help_line
    ldx #1
    jsr help_at
    bra @advance
@done:
    rts

; Render the existing hardware report once into the hidden rows of the
; console tilemap. This preserves its live probes and can page long reports.
help_info:
    lda help_report_ready
    bne @copy
    ldx #help_report_row
@clear:
    phx
    txa
    ldx #0
    jsr help_at_left
    ldx #help_columns
@blank:
    lda #$20
    sta $9f23
    lda console_attribute
    sta $9f23
    dex
    bne @blank
    plx
    inx
    cpx #help_report_end
    bcc @clear
    lda #help_report_end
    sta screen_height
    lda #help_report_row
    sta screen_row
    stz screen_column
    lda seq_emitting
    pha
    stz seq_emitting
    jsr help_system_report
    pla
    sta seq_emitting
    lda #help_rows
    sta screen_height
    lda screen_row
    sec
    sbc #help_report_row
    sta help_report_lines
    dec a
    .repeat 4
        lsr a
    .endrepeat
    inc a
    sta help_report_ready
@copy:
    sta help_count
    lda help_page
    .repeat 4
        asl a
    .endrepeat
    sta help_index
    lda #help_detail_row
    sta help_line
@row:
    lda help_index
    cmp help_report_lines
    bcs @done
    clc
    adc #help_map_page+help_report_row
    ldx #1
    stx $9f25
    sta $9f21
    stz $9f20
    lda #$11
    sta $9f22
    lda help_line
    jsr help_at
    ldx #help_columns-1
@cell:
    lda $9f24
    sta $9f23
    lda $9f24
    sta $9f23
    dex
    bne @cell
    inc help_index
    inc help_line
    lda help_line
    cmp #help_detail_row+help_detail_rows
    bcc @row
@done:
    rts

; A=1..128. Emit the page number without using BASIC's numeric state.
help_page_number:
    ldx #0
    cmp #100
    bcc @tens
    sbc #100
    pha
    lda #'1'
    jsr help_glyph
    pla
    inx
@tens:
    ldy #'0'
@count:
    cmp #10
    bcc @print
    sbc #10
    iny
    bra @count
@print:
    cpy #'0'
    bne @emit
    cpx #0
    beq @units
@emit:
    pha
    tya
    jsr help_glyph
    pla
@units:
    ora #'0'
    jmp help_glyph

.include "help-content.inc"
help_nmi:
    rti
.assert * <= $FFFA, lderror, "Interactive HELP overlaps the CPU vectors"

.segment "HELP_VECTORS"
    .word help_nmi, reset, irq_entry

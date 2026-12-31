; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

kernal_getin:
    bit edit_charset
    jvs edit_getin
    lda dir_selected
    beq @keyboard
    jmp directory_chrin
@keyboard:
    jmp kernal_getin_keyboard

.segment "BANNEX"
kernal_screen_charset_rom:
    tax
    dex
    cpx #6
    bcs @unsupported
    lda kernal_charset_faces,x
    jmp console_upload_font_rom
@unsupported:
    sec
    rts
; Thin selectors keep their ISO/PETSCII encoding on the matching face.
kernal_charset_faces: .byte 2,0,1,0,1,2

.segment "CHARSET_JUMP"
    jmp native_charset
.segment "CLALL_JUMP"
    jmp ($032c)

; Standalone EDIT enters at $02C4 with A=target ROM bank and
; saved caller ROM bank, flags, and accumulator on the stack.
edit_far_ram = $02c4
.segment "CODE"
install_edit_far:
    ldx #edit_far_end-edit_far_code-1
@copy:
    lda edit_far_code,x
    sta edit_far_ram,x
    dex
    bpl @copy
    rts

.segment "BASIC_CORE"
.segment "CODE"
; Implements the X16-Edit fixed-RAM far-call interface.
; Corresponding X16 memory driver:
; Copyright (c) 2019 Michael Steil, BSD-2-Clause.
; See THIRD-PARTY-NOTICES.TXT.
edit_far_code:
    sta $01
    pla
    plp
    jsr $02df
    php
    pha
    phx
    tsx
    lda $0104,x
    sta $01
    lda $0103,x
    sta $0104,x
    plx
    pla
    plp
    plp
    rts
    .res $02df-edit_far_ram-(*-edit_far_code), $ea
    jmp $ffff
edit_far_end:
.assert edit_far_ram + (edit_far_end - edit_far_code) <= $02e4, error, "EDIT bridge reaches framebuffer vectors"
.segment "BASIC_CORE"



.segment "MCIOUT_JUMP"
    jmp dos_mciout
.segment "MON_JUMP"
    jmp monitor_gate
.segment "CODE"
rom_gate monitor_gate, monitor_rom, 3
read_indirect0:
    lda (edit_file_pointer)
    rts
.segment "BASIC_MCIOUT"
    jmp basic_mciout
.segment "BASIC_MON"
    jmp basic_mon_gate
.segment "BASIC_CORE"
rom_gate basic_mciout, dos_mciout, 0
rom_gate basic_mon_gate, monitor_rom, 3

.segment "MACPTR_JUMP"
    jmp dos_macptr
.segment "BUS_IO_JUMPS"
    jmp device8_acptr
    jmp device8_ciout
    jmp device8_untalk
.segment "DEVICE8_SECOND_JUMP"
    jmp device8_second
    jmp device8_tksa
.segment "DEVICE8_UNLISTEN_JUMPS"
    jmp device8_unlisten
    jmp device8_listen
    jmp device8_talk

.segment "SETMSG_JUMP"
    jmp kernal_setmsg

.segment "CODE"
rom_gate kernal_setmsg, setmsg_rom, 3

; Bank 0 snapshot for programs that fetch and process raw input themselves.
ps2_packet = $ac97
ps2_count = $ac9b
ps2_key = $ac9c
ps2_extended = $ac9d

.segment "BANNEX"
rom_gate ext_ps2_mouse_byte, mouse_read_byte, 0

ext_ps2_fetch_rom:
    php
    sei
    stz ps2_extended
    jsr keyboard_raw_rom
    sta ps2_key
    cmp #$7f
    beq @extended
    cmp #$ff
    bne @mouse
@extended:
    jsr keyboard_raw_rom
    sta ps2_extended
@mouse:
    jsr ps2_mouse_fetch
    plp
    rts

; Retain the raw bytes for EXTAPI 9. Consume a complete packet once.
ps2_mouse_fetch:
    stz mouse_pending
    stz ps2_count
    lda mouse_enabled
    beq @done
    jsr ext_ps2_mouse_byte
    bcs @done
    cmp #0
    beq @done
    sta ps2_packet
    jsr ext_ps2_mouse_byte
    bcs @done
    sta ps2_packet+1
    jsr ext_ps2_mouse_byte
    bcs @done
    sta ps2_packet+2
    lda wheel_device
    beq @three
    jsr ext_ps2_mouse_byte
    bcs @done
    sta ps2_packet+3
    lda #4
    bra @save
@three:
    lda #3
@save:
    sta ps2_count
    sta mouse_pending
@done:
    rts

ext_ps2_raw_rom:
    php
    sei
    ldx ps2_count
    beq @key
    ldy #0
@copy:
    lda ps2_packet,y
    sta $02,y
    iny
    cpy ps2_count
    bne @copy
@key:
    ldy ps2_extended
    lda ps2_key
    plp
    cmp #0
    bne @done
    cpx #0
@done:
    rts

.segment "FAT_CORE"
rom_gate bulk_editor, edit_write_byte_rom, 12
rom_gate bulk_emit, seq_emit_body, 8
rom_gate bulk_command, command_write, 0
rom_gate io_out, console_putc, 0
rom_gate io_native_load, load_with_reader_rom, 11
rom_gate io_read_rom0, read_indirect0, 0

; Enter with system RAM selected by the common disk guard. Carry controls
; the source only. The stream and sector transaction are shared with CIOUT.
bulk_write:
    sta edit_limit
    lda #0
    rol
    sta edit_increment
    ; Avoid overwriting a zero-page source with our own pointer.
    stz macptr_zero_page
    cpy #0
    bne :+
    inc macptr_zero_page
    stx macptr_low_offset
    bra @prepared
:
    stx a:edit_file_pointer
    sty a:edit_file_pointer+1
@prepared:
    stz edit_count
    stz macptr_count_high
    lda device8_bus_state
    cmp #device8_command
    beq @next
    cmp #0
    jne @unsupported
    bit edit_write_selected
    bvs @next
    lda command_output
    ora seq_selected
    jeq @disconnected
@next:
    lda macptr_zero_page
    beq @indirect
    ldx macptr_low_offset
    lda $0000,x
    cpx #0
    bne :+
    lda disk_transfer_bank
:
    bra @send
@indirect:
    lda a:edit_file_pointer+1
    cmp #$c0
    bcs @rom
    cmp #$a0
    bcc @read
    lda disk_transfer_bank
    sta $00
@read:
    lda (edit_file_pointer)
    stz $00
    bra @send
@rom:
    jsr io_read_rom0
@send:
    ; Match CHROUT routing for a selected editor file. Count only accepted bytes.
    bit edit_write_selected
    bvc :+
    jsr bulk_editor
    bcs @error
    bra @count
:
    ldx seq_selected
    beq @command
    jsr bulk_emit
    lda seq_error
    bne @error
    bra @count
@command:
    jsr bulk_command
    bcs @error
@count:
    inc edit_count
    bne :+
    inc macptr_count_high
:
    lda edit_increment
    bne @test
    lda macptr_zero_page
    beq @advance
    inc macptr_low_offset
    bne @test
    stz macptr_zero_page
    stz a:edit_file_pointer
    lda #1
    sta a:edit_file_pointer+1
    bra @test
@advance:
    inc a:edit_file_pointer
    bne @test
    inc a:edit_file_pointer+1
    lda a:edit_file_pointer+1
    cmp #$c0
    bne @test
    lda #$a0
    sta a:edit_file_pointer+1
    inc disk_transfer_bank
@test:
    lda edit_count
    cmp edit_limit
    jne @next
    stz dir_status
    bra @result
@error:
    lda #$42
    bra @status
@disconnected:
    lda #1
@status:
    sta dir_status
@result:
    ldx edit_count
    ldy macptr_count_high
    clc
    rts
@unsupported:
    ldx #0
    ldy #0
    sec
    rts

; Only public KERNAL calls honor the verbose flags. Internal BASIC
; transfers already have their own UI. Preserve LOAD's result registers.
msg_flags = basic_low_workspace+31
.assert msg_flags+1 <= time_string_buffer, error, "SETMSG overlaps time data"
setmsg_rom:
    phx
    ldx $00
    stz $00
    sta msg_flags
    stx $00
    plx
    rts

verbose_load:
    pha
    phx
    phy
    bit msg_flags
    bpl @run
    jsr io_cr
    ldx #msg_search-msg_text
    jsr msg_filename
@run:
    ply
    plx
    pla
    jsr io_native_load
    php
    pha
    phx
    phy
    bcs @failure
    bit msg_flags
    bpl @restore
    lda load_operation
    cmp #1
    bne :+
    jsr io_cr
    ldx #msg_verify-msg_text
    jsr io_text
    bra @restore
:
    jsr msg_loading
    lda prg_entry+1
    jsr io_hex
    lda prg_entry
    jsr io_hex
    ldx #msg_to-msg_text
    jsr io_text
    ply
    plx
    phx
    phy
    tya
    jsr io_hex
    txa
    jsr io_hex
    bra @restore
@failure:
    bit msg_flags
    bpl @error
    lda load_operation
    cmp #1
    bne :+
    jsr io_cr
    ldx #msg_verify-msg_text
    jsr io_text
    bra @error
:
    jsr msg_loading
    lda load_address+1
    jsr io_hex
    lda load_address
    jsr io_hex
@error:
    jmp msg_report
@restore:
    jmp msg_restore
msg_report:
    bit msg_flags
    bvc msg_restore
    jsr io_cr
    ldx #msg_error-msg_text
    jsr io_text
    tsx
    lda $0103,x
    ldx #0
@tens:
    cmp #10
    bcc @ones
    sbc #10
    inx
    bra @tens
@ones:
    cpx #0
    beq :+
    pha
    txa
    jsr io_digit
    pla
:
    jsr io_digit
msg_restore:
    ply
    plx
    pla
    plp
    rts
msg_filename:
    jsr io_text
    ldy #0
@name:
    cpy load_name_length
    beq @done
    jsr fat_lfn_read_name
    jsr io_out
    iny
    bra @name
@done:
    rts
msg_loading:
    jsr io_cr
    ldx #msg_load-msg_text
io_text:
    lda msg_text,x
    beq @done
    jsr io_out
    inx
    bra io_text
@done:
    rts
io_cr:
    lda #13
    jmp io_out
io_space:
    lda #32
    jmp io_out
io_hex:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr io_digit
    pla
    and #15
io_digit:
    cmp #10
    bcc :+
    adc #6
:
    clc
    adc #'0'
    jmp io_out
msg_text:
msg_search: .asciiz "SEARCHING FOR "
msg_load: .asciiz "LOADING FROM $"
msg_verify: .asciiz "VERIFYING"
msg_saving: .asciiz "SAVING "
msg_to: .asciiz " TO $"
msg_error: .asciiz "I/O ERROR #"
msg_header: .byte "  PC   RA RO AC XR YR SP NV-BDIZC",13,46,59,0
msg_prompt: .asciiz "."
.assert *-msg_text < 256, error, "monitor text offset overflow"

; Report native channel errors without changing any of the API results.
.macro msg_wrap wrapper, invoke, target, bank
    rom_gate invoke, target, bank
wrapper:
    jsr invoke
    bcs msg_failed
    rts
.endmacro
msg_wrap msg_open, msg_do_open, basload_open_dispatch_rom, 2
msg_wrap msg_close, msg_do_close, basload_close_dispatch_rom, 12
msg_wrap msg_in, msg_do_in, basload_chkin_dispatch_rom, 12
msg_wrap msg_out, msg_do_out, edit_chkout_gate, 0
msg_wrap msg_save, msg_do_save, basload_kernal_save, 0
msg_failed:
    php
    pha
    phx
    phy
    jmp msg_report

rom_gate msg_do_bsave, kernal_bsave_rom, 2
msg_bsave:
    bit msg_flags
    bpl @call
    pha
    phx
    phy
    jsr io_cr
    ldx #msg_saving-msg_text
    jsr msg_filename
    ply
    plx
    pla
@call:
    jsr msg_do_bsave
    bcs msg_failed
    rts

; Small read-only monitor. Use a private command line in idle SAVE
; scratch so MON can also return to a numbered program or SYS caller.
.segment "FAT_CORE"
rom_gate mon_fetch, bank_fetch, 0
rom_gate mon_key, keyboard_get, 0
rom_gate mon_poll, keyboard_break_check, 0
rom_gate mon_cursor, editor_show_cursor, 0
rom_gate mon_hide, editor_hide_cursor, 0
mon_pc = save_buffer+$80
mon_ra = mon_pc+2
mon_ro = mon_ra+1
mon_a = mon_ro+1
mon_x = mon_a+1
mon_y = mon_x+1
mon_sp = mon_y+1
mon_p = mon_sp+1
mon_end = mon_p+1
mon_value = mon_end+2
mon_line = mon_value+2
mon_saved_bank = mon_line+25
mon_saved_ptr = mon_saved_bank+1
mon_ptr = edit_file_pointer
; Reuse the command buffer after parsing the range.
mon_row = mon_line
mon_columns = mon_line+16

monitor_rom:
    php
    cld
    pha
    lda $00
    stz $00
    sta mon_saved_bank
    sta mon_ra
    pla
    sta mon_a
    stx mon_x
    sty mon_y
    pla
    sta mon_p
    ; The bank bridge stacks a return, the original ROM bank and
    ; the gate return. Report the PC following the caller's JSR.
    tsx
    lda $0103,x
    sta mon_ro
    ; The BASIC keyword crosses from the statement dispatcher in
    ; bank 2. Inspect its BANK selection rather than system workspace.
    cmp #2
    bne :+
    lda basic_ram_bank
    sta mon_ra
    lda basic_rom_bank
    sta mon_ro
:
    clc
    lda $0106,x
    adc #1
    sta mon_pc
    lda $0107,x
    adc #0
    sta mon_pc+1
    txa
    clc
    adc #5
    sta mon_sp
    lda mon_ptr
    sta mon_saved_ptr
    lda mon_ptr+1
    sta mon_saved_ptr+1
@registers:
    jsr mon_registers
@prompt:
    ldx #msg_prompt-msg_text
    jsr io_text
    ldx #0
@input:
    phx
    jsr mon_cursor
@wait:
    jsr mon_key
    cmp #0
    beq @wait
    pha
    jsr mon_hide
    pla
    plx
    cmp #13
    beq @enter
    cmp #3
    beq @cancel
    cmp #$14
    beq @back
    cmp #32
    bcc @input
    cmp #127
    bcs @input
    cpx #24
    bcs @input
    cmp #'a'
    bcc :+
    and #$df
:
    sta mon_line,x
    inx
    jsr io_out
    bra @input
@back:
    cpx #0
    beq @input
    dex
    dec screen_column
    jsr io_space
    dec screen_column
    bra @input
@cancel:
    jsr io_cr
    bra @prompt
@enter:
    stz mon_line,x
    jsr io_cr
    ldx #0
    jsr mon_spaces
    beq @prompt
    inx
    cmp #'M'
    beq @memory
    pha
    jsr mon_spaces
    tay
    pla
    cpy #0
    bne @bad
    cmp #'R'
    jeq @registers
    cmp #'X'
    bne @bad
    lda mon_saved_ptr+1
    sta mon_ptr+1
    lda mon_saved_ptr
    sta mon_ptr
    lda mon_p
    pha
    lda mon_a
    pha
    ldx mon_x
    ldy mon_y
    lda mon_saved_bank
    sta $00
    pla
    plp
    rts
@memory:
    jsr mon_parse
    bcs @bad
    jmp @prompt
@bad:
    lda #'?'
    jsr io_out
    jsr io_cr
    jmp @prompt

mon_registers:
    ldx #msg_header-msg_text
    jsr io_text
    lda mon_pc+1
    jsr io_hex
    lda mon_pc
    jsr io_hex
    ldx #0
@byte:
    jsr io_space
    lda mon_ra,x
    jsr io_hex
    inx
    cpx #6
    bne @byte
    jsr io_space
    ldx #$80
@flag:
    txa
    and mon_p
    beq :+
    lda #1
:
    ora #'0'
    jsr io_out
    txa
    lsr
    tax
    bne @flag
    jmp io_cr

mon_spaces:
    lda mon_line,x
    cmp #32
    bne :+
    inx
    bra mon_spaces
:
    cmp #0
    rts

; Accept one to four hex digits, optionally prefixed by $.
mon_address:
    jsr mon_spaces
    cmp #'$'
    bne :+
    inx
:
    stz mon_value
    stz mon_value+1
    ldy #0
@digit:
    lda mon_line,x
    cmp #'0'
    bcc @end
    cmp #'9'+1
    bcc @decimal
    cmp #'A'
    bcc @end
    cmp #'F'+1
    bcs @end
    sbc #6
@decimal:
    and #15
    cpy #4
    bcs @bad
    .repeat 4
    asl mon_value
    rol mon_value+1
    .endrepeat
    ora mon_value
    sta mon_value
    inx
    iny
    bra @digit
@end:
    cpy #1
    bcc @bad
    clc
    rts
@bad:
    sec
    rts

mon_parse:
    jsr mon_address
    bcs @bad
    lda mon_value
    sta mon_ptr
    lda mon_value+1
    sta mon_ptr+1
    jsr mon_spaces
    beq @limit
    cmp #','
    bne :+
    inx
:
    jsr mon_address
    bcs @bad
    jsr mon_spaces
    bne @bad
@limit:
    lda mon_value
    sta mon_end
    cmp mon_ptr
    lda mon_value+1
    sta mon_end+1
    sbc mon_ptr+1
    bcs mon_dump
@bad:
    sec
    rts
mon_dump:
    lda screen_width
    ldx #16
    cmp #72
    bcs @width
    ldx #8
    cmp #40
    bcs @width
    ldx #4
    cmp #24
    bcs @width
    ldx #3
@width:
    stx mon_columns
@row:
    jsr mon_poll
    bcs @stop
    lda #'>'
    jsr io_out
    lda mon_ptr+1
    jsr io_hex
    lda mon_ptr
    jsr io_hex
    ldx #0
@next:
    jsr io_space
    jsr mon_read
    sta mon_row,x
    jsr io_hex
    inx
    lda mon_ptr
    cmp mon_end
    bne @more
    lda mon_ptr+1
    cmp mon_end+1
    beq @done
@more:
    inc mon_ptr
    bne :+
    inc mon_ptr+1
:
    cpx mon_columns
    bne @next
    jsr mon_gutter
    bra @row
@done:
    jsr mon_gutter
@stop:
    clc
    rts

rom_gate mon_gutter, mon_gutter_rom, 11

.segment "LIST_UI"
mon_gutter_space:
    lda #' '
rom_gate mon_gutter_out, console_putc, 0

; Pad the hex field of a partial row and print only the bytes already read.
; The character gutter uses the active face, with dots for control bytes.
mon_gutter_rom:
    phx
@pad:
    cpx mon_columns
    beq @start
    jsr mon_gutter_space
    jsr mon_gutter_space
    jsr mon_gutter_space
    inx
    bra @pad
@start:
    plx
    jsr mon_gutter_space
    jsr mon_gutter_space
    ldy #0
@char:
    lda mon_row,y
    cmp #$20
    bcc @dot
    cmp #$7f
    bcc @print
    beq @del
    cmp #$a0
    bcs @print
    bra @dot
@del:
    bit console_iso_face
    bpl @print
@dot:
    lda #'.'
@print:
    jsr mon_gutter_out
    iny
    dex
    bne @char
    lda #13
    jmp mon_gutter_out

.segment "FAT_CORE"
mon_read:
    lda mon_ptr+1
    cmp #$c0
    bcc @ram
    phx
    ldx mon_ro
    ldy #0
    lda #mon_ptr
    jsr mon_fetch
    plx
    rts
@ram:
    cmp #0
    bne :+
    lda mon_ptr
    cmp #2
    bcs @ptr
    tay
    lda mon_ra,y
    rts
@ptr:
    sec
    sbc #mon_ptr
    cmp #2
    bcs @plain
    tay
    lda mon_saved_ptr,y
    rts
:

    cmp #$a0
    bcs @bank
@plain:
    lda (mon_ptr)
    rts
@bank:
    lda mon_ra
    sta $00
    lda (mon_ptr)
    stz $00
    rts

.segment "CODE"

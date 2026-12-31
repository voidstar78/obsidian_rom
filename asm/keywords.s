; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"

continue_loop_depth = $b741
continue_loops = $bc80 ; system RAM bank 0
continue_valid = $b742
continue_number = $b743
continue_offset = $b745
basic_ram_bank = $b746
basic_rom_bank = $b747
joy_keys = console_low_state+$09
wheel_pending = native_workspace+$13
wheel_device = native_workspace+$14

basic_direct_keyword_keyword_rom:
    phx
    ldy #0
@scan:
    lda basic_line,x
    cmp @boot,y
    bne @unknown
    inx
    iny
    cpy #4
    bne @scan
    jsr bank4_basic_spaces
    cmp #0
    bne @unknown
    plx
    clc
    rts
@unknown:
    plx
    sec
    rts
@boot: .byte "BOOT"

.segment "CODE"
basic_boot:
    lda #9
    jsr file_overlay
    bcs @ready
    jsr basic_run
    jcs basic_error
@ready:
    jmp basic_ready

rom_gate basic_cont, basic_cont_keyword_rom, 4

.segment "BASIC_CORE"
; 0 invalid, 1 saved statement, 2 normal end of program.
; The latter is resumable but must never restore a previous STOP.
cont_saved = 1
cont_complete = 2
basic_cont_keyword_rom:
    jsr keyword_call_video_end
    bcs @done
    lda basic_running
    bne @active
    lda continue_valid
    beq @invalid
    cmp #cont_complete
    beq @finished
    lda continue_number
    sta basic_number
    lda continue_number+1
    sta basic_number+1
    lda continue_offset
    sta basic_resume
    ; Direct dispatcher starts the interpreter after it restores the
    ; separator. A next-line continuation can fall in a numbering gap.
    lda #$80
    sta basic_jump
    clc
@done:
    rts
@finished:
    inc basic_skip
    clc
    rts
@invalid:
    lda #8
    sta num_error
    sec
    rts
@active:
    ; CONT in stored code re-enters the statement through normal break
    ; polling. No recursive calls, even for a self-repeating CONT.
    lda basic_executing_line
    sta basic_number
    lda basic_executing_line+1
    sta basic_number+1
    lda basic_statement
    sta basic_resume
    inc basic_jump
    clc
    rts

basic_stop_keyword_rom:
    jsr keyword_call_video_end
    bcs basic_stop_done
    jsr basic_remember_next_keyword_rom
basic_break_result_keyword_rom:
    lda #6
    sta num_error
    sec
basic_stop_done:
    rts

basic_remember_next_keyword_rom:
    ldx #0
    lda basic_more
    beq @next_line
    ldx basic_separator
    inx
    bra basic_remember_keyword_rom
@next_line:
    jsr basic_remember_keyword_rom
    bcc @done
    inc continue_number
    bne @done
    inc continue_number+1
@done:
    rts

; X is the offset of the statement that should execute next.
basic_remember_keyword_rom:
    lda basic_running
    beq @direct
    stx continue_offset
    ldy loop_depth
    sty continue_loop_depth
@save_loop:
    dey
    bmi @saved
    lda loop_stack,y
    sta continue_loops,y
    bra @save_loop
@saved:
    lda basic_executing_line
    sta continue_number
    lda basic_executing_line+1
    sta continue_number+1
    lda #cont_saved
    sta continue_valid
    sec
    rts
@direct:
    clc
    rts

basic_bank_keyword_rom:
    jsr keyword_call_video_byte
    bcs @done
    pha
    jsr bank4_basic_spaces
    cmp #0
    beq @commit
    cmp #','
    bne @bad
    inx
    jsr keyword_call_video_byte
    bcs @bad
    pha
    jsr keyword_call_video_end
    pla
    bcs @bad
    sta basic_rom_bank
@commit:
    pla
    sta basic_ram_bank
    sta basic_bank_register
    clc
@done:
    rts
@bad:
    pla
    sec
    rts

.segment "BANNEX"
; A program can POKE the hardware register without changing BANK's
; selected window. Immediate input resumes with the selected bank.
basic_bank_register = $b66a
bank_read_rom:
    lda basic_memory_pointer+1
    cmp #$c0
    bcs @rom
    cmp #$a0
    bcs @ram
    lda basic_memory_pointer
    ldy basic_memory_pointer+1
    bne @plain
    cmp #0
    bne @rom_register
    lda basic_running
    beq :+
    lda basic_bank_register
    rts
:
    lda basic_ram_bank
    rts
@rom_register:
    jsr peek_basic_rom_bank
    bcc @read_done
@plain:
    lda (basic_memory_pointer)
@read_done:
    rts
@rom:
    php
    sei
    jsr install_dynamic_memory
    lda basic_rom_bank
    jsr font_ram
    plp
    rts
@ram:
    lda $00
    pha
    lda basic_ram_bank
    sta $00
    lda (basic_memory_pointer)
    tay
    pla
    sta $00
    tya
    rts

; PEEK(1) reports the public BASIC ROM bank.
peek_basic_rom_bank:
    cmp #1
    bne @include_other
@include_self:
    lda #4
    clc
    rts
@include_other:
    sec
    rts

bank_write_rom:
    ldy basic_memory_pointer+1
    cpy #$c0
    bcs @rom
    cpy #$a0
    bcs @ram
    cpy #0
    bne @plain
    ldy basic_memory_pointer
    bne @plain
    sta basic_bank_register
    rts
@ram:
    ldy $00
    phy
    ldy basic_ram_bank
    sty $00
    sta (basic_memory_pointer)
    ply
    sty $00
    rts
@plain:
    sta (basic_memory_pointer)
    rts
@rom:
    php
    sei
    pha
    jsr install_dynamic_memory
    pla
    jsr font_ram+(dynamic_memory_write-dynamic_memory)
    plp
    rts

; Reuse the synchronous font-uploader area only while interrupts are
; disabled. The target ROM is arbitrary, including an external add-on.
install_dynamic_memory:
    phx
    ldx #dynamic_memory_end-dynamic_memory-1
@copy:
    lda dynamic_memory,x
    sta font_ram,x
    dex
    bpl @copy
    plx
    rts
dynamic_memory:
    sta $01
    lda (basic_memory_pointer)
    bra dynamic_memory_restore
dynamic_memory_write:
    ldy basic_rom_bank
    sty $01
    sta (basic_memory_pointer)
dynamic_memory_restore:
    ldy #12
    sty $01
    rts
dynamic_memory_end:
.assert font_ram+dynamic_memory_end-dynamic_memory <= save_copy_ram, error, "Dynamic-memory trampoline overlaps bank copier"



.segment "BASIC_CORE"
; Match full function names followed by an opening parenthesis. Return
; Z=1 and C=1 on a miss, Z=0 and C=1 on an invalid matched expression.
keyword_function_keyword_rom:
    lda basic_line,x
    ldy #keyword_usr-keyword_names
    cmp #'U'
    beq @try
    ldy #keyword_fre-keyword_names
    cmp #'F'
    bne :+
    lda basic_line+1,x
    cmp #'N'
    jeq fn_legacy
    bra @try
:
    ldy #keyword_joy-keyword_names
    cmp #'J'
    beq @try
    ldy #keyword_mod-keyword_names
    cmp #'M'
    beq @try
    ldy #keyword_pos-keyword_names
    cmp #'P'
    beq @try
    cmp #'T'
    bne @miss
    lda basic_line+1,x
    ldy #keyword_tdata-keyword_names
    cmp #'D'
    beq @try
    ldy #keyword_tattr-keyword_names
    cmp #'A'
    bne @miss
@try:
    phx
@name:
    lda keyword_names,y
    beq @found
    cmp basic_line,x
    bne @skip
    inx
    iny
    bra @name
@skip:
    plx
@miss:
    lda #0
    sec
    rts
@found:
    pla
    iny
    lda keyword_names,y
    tay
    phy
    jsr keyword_call_num_enter_depth
    bcs @fail
    jsr keyword_call_keyword_argument
    bcs @nested_fail
    pla
    tay
    beq @single
    cpy #1
    beq @single
    cpy #5
    bcs @single
    phy
    lda num_value
    pha
    lda num_value+1
    pha
    jsr keyword_call_basic_file_comma
    bcs @pair_fail
    stx keyword_argument_position
    tsx
    ldy $0103,x
    ldx keyword_argument_position
    jsr keyword_call_keyword_argument
    bcs @pair_fail
    pla
    sta num_left+1
    pla
    sta num_left
    ply
@single:
    dec num_depth
    phy
    jsr bank4_basic_spaces
    ply
    cmp #')'
    bne @err
    inx
    phx
    lda keyword_targets_lo,y
    sta a:math_function_vector
    lda keyword_targets_hi,y
    sta a:math_function_vector+1
    phy
    jsr math_invoke
    ply
    plx
    bcs @err
    ; FRE returns an unsigned count. Other keyword functions retain
    ; their existing signed narrowing.
    cpy #6
    beq @wide
    cpy #0
    bne @narrow
@wide:
    clc
    rts
@narrow:
    ; CPY above sets carry. wide_narrow preserves it as the error flag.
    clc
    jmp keyword_call_wide_narrow
@err:
    lda #1
    sec
@done:
    rts
@pair_fail:
    pla
    pla
@nested_fail:
    dec num_depth
@fail:
    pla
    bra @err
keyword_names:
keyword_fre: .byte "FRE(",0,0
keyword_joy: .byte "JOY(",0,1
keyword_mod: .byte "MOD(",0,2
keyword_tdata: .byte "TDATA(",0,3
keyword_tattr: .byte "TATTR(",0,4
keyword_usr: .byte "USR(",0,6
keyword_pos: .byte "POS(",0,5
keyword_targets_lo: .lobytes keyword_call_math_fre,math_joy,math_mod,math_tdata,math_tattr,math_pos,math_usr
keyword_targets_hi: .hibytes keyword_call_math_fre,math_joy,math_mod,math_tdata,math_tattr,math_pos,math_usr

math_tdata:
    ldy #0
    bra read_tile
math_tattr:
    ldy #1
read_tile:
    lda num_value+1
    ora num_left+1
    ora num_fraction
    ora num_fraction+1
    jne keyword_quantity_keyword_rom
    phy
    lda num_left
    sta video_arg0
    ldy num_value
    jsr video_layer_tile_address_keyword_rom
    ply
    bcs keyword_quantity_keyword_rom
    cpy #0
    beq :+
    lda $9f23
:
    lda $9f23
    jmp basic_unsigned_byte_ext_rom

math_mod:
    lda num_value
    ora num_value+1
    beq @zero
    stz num_left_fraction
    stz num_left_fraction+1
    stz num_fraction
    stz num_fraction+1
    lda num_left+1
    pha
    jsr keyword_call_math_operands
    stz num_value
    stz num_value+1
    ldy #16
@bit:
    asl math_a+2
    rol math_a+3
    rol num_value
    rol num_value+1
    lda num_value+1
    cmp math_b+3
    bcc @next
    bne @subtract
    lda num_value
    cmp math_b+2
    bcc @next
@subtract:
    sec
    lda num_value
    sbc math_b+2
    sta num_value
    lda num_value+1
    sbc math_b+3
    sta num_value+1
@next:
    dey
    bne @bit
    pla
    bpl keyword_integer_keyword_rom
    jmp keyword_call_num_negate_value
@zero:
    lda #1
    sta num_error
    sec
    rts

keyword_integer_keyword_rom:
    stz num_fraction
    stz num_fraction+1
    clc
    rts
keyword_quantity_keyword_rom:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

math_joy:
    lda num_value+1
    ora num_fraction
    ora num_fraction+1
    bne keyword_quantity_keyword_rom
    lda num_value
    beq @keyboard
    cmp #5
    bcs keyword_quantity_keyword_rom
    ; BASIC polls frames with native VSYNC interrupts disabled.
    pha
    jsr basic_api_scan
    pla
    jsr kernal_joystick_get_rom
    cpy #0
    bne @absent
    eor #$ff
    sta num_value
    txa
    eor #$ff
    lsr
    lsr
    lsr
    lsr
    sta num_value+1
    jmp keyword_integer_keyword_rom
@absent:
    lda #$ff
    sta num_value
    sta num_value+1
    jmp keyword_integer_keyword_rom
@keyboard:
    lda #0
    jsr kernal_joystick_get_rom
    eor #$ff
    sta num_value
    txa
    eor #$ff
    lsr
    lsr
    lsr
    lsr
    sta num_value+1
    jmp keyword_integer_keyword_rom

; Read one coherent 24-bit port snapshot, including the raw third byte.
kernal_joystick_get_rom:
    cmp #0
    beq @key
    cmp #5
    bcs @absent
    tax
    php
    sei
    ldy joy_snapshot+7,x
    lda joy_snapshot-1,x
    pha
    lda joy_snapshot+3,x
    tax
    pla
    plp
    rts
@absent:
    lda #$ff
    tax
    tay
    rts
@key:
    jsr keyword_call_keyboard_break_check
    lda joy_modifier_keys
    and #8
    ora joy_keys+1
    asl a
    asl a
    asl a
    asl a
    eor #$ff
    tax
    lda joy_modifier_keys
    and #$80
    ora joy_keys
    eor #$ff
    ldy #0
    rts
joy_modifier_keys = console_low_state+$0b


; A contains the SMC key position with release in bit 7.
rom_gate joy_keyboard_event_keyword_rom, ext_joy_event, 8
rom_gate joy_map_init, ext_joy_init, 8

.segment "CODE"
wheel_detect:
    stz wheel_pending
    stz wheel_device
    ldy #$22
    jsr mouse_read_register
    bcs @done
    cmp #3
    beq @save
    cmp #4
    bne @done
@save:
    sta wheel_device
@done:
    rts

.segment "DOS_FILES"
wheel_read_packet:
    lda ps2_count
    cmp #4
    bne @done
    lda ps2_packet+3
    ldy wheel_device
    cpy #4
    bne @accumulate
    and #$30
    tsb mouse_buttons
    lda ps2_packet+3
    and #15
    cmp #8
    bcc @accumulate
    ora #$f0
@accumulate:
    clc
    adc wheel_pending
    bvc @store
    bmi @positive
    lda #$80
    bra @store
@positive:
    lda #$7f
@store:
    sta wheel_pending
@done:
    rts

.segment "BASIC_CORE"
math_mwheel_keyword_rom:
    phx
    ldy #0
@match:
    lda wheel_word,y
    cmp basic_line,x
    bne @miss
    inx
    iny
    cpy #6
    bne @match
    pla
    php
    sei
    lda wheel_pending
    stz wheel_pending
    plp
    jsr basic_unsigned_byte_ext_rom
    ora #0
    bpl :+
    dec num_value+1
:
    clc
    rts
@miss:
    plx
    sec
    rts
wheel_word: .byte "MWHEEL"

keyword_init_keyword_rom:
    stz if_expression
    stz value_name_context
    stz input_active
    stz loop_delimiter
    stz basic_rom_bank
    jsr joy_map_init
    stz wheel_pending
    stz wheel_device
    rts

.segment "DOS_CORE"
; The optional startup probes leave a completed transfer on attached
; media, even with no startup program. Failed SD init leaves slow mode set.
boot_overlay:
    jsr boot_probe
    ldx sd_mode
    beq basic_transfer_end
    lda #$80
    bra basic_transfer_status
basic_transfer_end:
    lda #$40
basic_transfer_status:
    sta basic_io_status
    rts                         ; preserve carry from the probe
boot_probe:
    stz save_error_code
    ldx #0
    jsr boot_set_name
    jsr load_program
    bcc @done
    lda save_error_code
    cmp #5
    beq @legacy
    sec
@done:
    rts
@legacy:
    ldx #autoexec_name-autoboot_name
    jsr boot_set_name
    jsr load_program
    bcc @finished
    ; Optional startup files are probed before the user's first OPEN.
    ; Do not expose their absence as the first command-channel error.
    lda command_reply
    cmp #3
    bne :+
    stz command_reply
:
    sec
@finished:
    rts

; Disk routines select their own ROM bank, so pass the name in RAM.
boot_set_name:
    ldy #0
@copy:
    lda autoboot_name,x
    sta val_buffer,y
    inx
    iny
    cpy #autoboot_name_end-autoboot_name
    bne @copy
    tya
    ldx #<val_buffer
    ldy #>val_buffer
    jmp file_call_kernal_setnam

autoboot_name: .byte "AUTOBOOT.X16"
autoboot_name_end:
autoexec_name: .byte "AUTOEXEC.X16"
autoexec_name_end:
.assert autoboot_name_end-autoboot_name = autoexec_name_end-autoexec_name, error, "BOOT filename lengths differ"
.segment "CODE"

keyword_argument_position = $b73e
keyword_argument_end = $b73d
keyword_argument_limit = $b73c
keyword_argument_length = $b73b
keyword_argument_digit = $b73a

keyword_argument:
    phy
    jsr basic_spaces
    phx
    jsr num_expression
    bcs @failed
    stx keyword_argument_end
    plx
    ply
    cpy #2
    bne @valid
    jsr mod_literal_range
    bra @restore
@valid:
    clc
@restore:
    ldx keyword_argument_end
    rts
@failed:
    ply
    ply
    sec
    rts

; Validate a simple signed decimal literal using a lexical comparison.
; Computed arguments retain the interpreter's existing fixed-point range.
mod_literal_range:
    lda #'7'
    sta keyword_argument_limit
    lda basic_line,x
    cmp #'-'
    bne @plus
    inc keyword_argument_limit
    inx
    bra @leading
@plus:
    cmp #'+'
    bne @leading
    inx
@leading:
    jsr basic_spaces
@zeros:
    cpx keyword_argument_end
    beq @valid
    lda basic_line,x
    cmp #'0'
    bne @start
    inx
    bra @zeros
@start:
    stx keyword_argument_digit
    stz keyword_argument_length
@digits:
    cpx keyword_argument_end
    beq @length
    lda basic_line,x
    cmp #' '
    beq @trailing
    sec
    sbc #'0'
    cmp #10
    bcs @valid
    inc keyword_argument_length
    inx
    bra @digits
@trailing:
    inx
    cpx keyword_argument_end
    beq @length
    lda basic_line,x
    cmp #' '
    beq @trailing
    bra @valid
@length:
    lda keyword_argument_length
    cmp #5
    bcc @valid
    bne @invalid
    ldx keyword_argument_digit
    ldy #0
@prefix:
    lda basic_line,x
    cmp signed_limit_prefix,y
    bcc @valid
    bne @invalid
    inx
    iny
    cpy #4
    bne @prefix
    lda basic_line,x
    cmp keyword_argument_limit
    bcc @valid
    beq @valid
@invalid:
    jmp keyword_quantity
@valid:
    clc
    rts
signed_limit_prefix: .byte "3276"

; BASIC keywords can abut a variable or another token. At the end of a
; variable in an expression, honor operators and the enclosing grammar's
; delimiters without changing variable lookup in assignment targets.
value_name_context = $b736
if_expression = $b735

.segment "BASIC_CORE"
; All variable-name parsers now run in this bank.
decimal_name_boundary:
    lda basic_line,x
basic_name_boundary:
    cmp #'A'
    beq @and
    cmp #'O'
    beq @or
    cmp #'T'
    beq @t_word
    cmp #'S'
    beq @step
    cmp #'G'
    beq @goto
@name:
    clc
    rts
@and:
    ldy basic_line+1,x
    cpy #'N'
    bne @name
    ldy basic_line+2,x
    cpy #'D'
    bra @matched
@or:
    ldy basic_line+1,x
    cpy #'R'
    bra @matched
@t_word:
    ldy loop_delimiter
    cpy #1
    bne @then
    ldy basic_line+1,x
    cpy #'O'
    beq @boundary
@then:
    ldy if_expression
    beq @name
    ldy basic_line+1,x
    cpy #'H'
    bne @name
    ldy basic_line+2,x
    cpy #'E'
    bne @name
    ldy basic_line+3,x
    cpy #'N'
    bra @matched
@step:
    ldy loop_delimiter
    cpy #2
    bne @name
    ldy basic_line+1,x
    cpy #'T'
    bne @name
    ldy basic_line+2,x
    cpy #'E'
    bne @name
    ldy basic_line+3,x
    cpy #'P'
    bra @matched
@goto:
    ldy if_expression
    beq @name
    ldy basic_line+1,x
    cpy #'O'
    bne @name
    ldy basic_line+2,x
    ; The statement parser validates the remaining keyword characters.
    cpy #'T'
    beq @boundary
    cpy #'S'
@matched:
    bne @name
@boundary:
    sec
    rts

.segment "CODE"
basic_if_truth:
    lda num_wide
    ora num_value
    ora num_value+1
    ora num_fraction
    ora num_fraction+1
    rts


.segment "CODE"
math_fre:
    jsr string_collect
    sec
    lda arena_top
    sbc arena_bottom
    sta num_value
    lda arena_top+1
    sbc arena_bottom+1
    sta num_value+1
    stz num_wide
    stz num_fraction
    stz num_fraction+1
    clc
    rts

.segment "BASIC_CORE"
math_pos:
    ldy screen_row
    lda editor_links,y
    beq @first_row
    lda screen_width
    clc
    adc screen_column
    bra @result
@first_row:
    lda screen_column
@result:
    jmp basic_unsigned_byte_ext_rom

.segment "BASIC_CORE"
; BASIC bank 4 supplies the public Math Library to the callback.
usr_jump = $0310
math_usr:
    jsr mb_from_legacy
    lda #$ff
    sta line_index_count
    lda $00
    pha
    lda basic_ram_bank
    sta $00
    jsr usr_jump
    cld
    pla
    sta $00
    lda num_error
    bne @fail
    jmp mb_to_legacy
@fail:
    sec
    rts
usr_unset:
    stz $00
    lda #error_illegal_quantity
    sta num_error
    rts

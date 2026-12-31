; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

basic_line = $bd00 ; System RAM bank 0
basic_number = $b724
basic_decimal = $b4ab
basic_candidate = $b4ad
; BASIC-only state uses the free tail of the fixed DOS state page.
basic_low_workspace = $b4c6
.assert basic_low_workspace >= console_input_pos+1, error, "BASIC state overlaps console channels"
.assert basic_low_workspace+$20 <= time_string_buffer, error, "BASIC state overlaps RTC string"
basic_separator = basic_low_workspace
basic_statement = basic_low_workspace+1
basic_running = basic_low_workspace+2
basic_jump = basic_low_workspace+3
basic_skip = basic_low_workspace+4
basic_packed_mode = basic_low_workspace+28
basic_digit = $b726
basic_times_two = $b727
basic_pointer = $9b
var_pointer = $a5
basic_failed_line = $b707

.segment "ENTER_BASIC_JUMP"
    jmp kernal_enter_basic

.segment "CODE"
; A native caller relinquishes its stack and RAM bank on either entry.
kernal_enter_basic:
    sei
    cld
    ldx #$ff
    txs
    stz $00
    bcs basic_start
    jmp basic_ready

basic_start:
    jsr basic_prepare_cold
    stz basic_line
    ldx #0
    jsr basic_banner
    cli
    jmp basic_boot

; Prepare a warm BASIC return even when a cartridge takes over at reset.
basic_prepare_cold:
    stz cmd_active
    stz exec_active
    stz basic_jiffy
    stz basic_jiffy+1
    jsr keyboard_init
    jsr basic_runtime_init
    jsr basic_clear_program
    jmp audio_boot_init

basic_ready:
    cli
    jsr cmd_ready
basic_read:
    stz crunch_hint
    ; $FF is outside the legal line range. Line zero is a real location.
    lda #$ff
    sta basic_failed_line+1
    stz num_error
    jsr exec_line
    bcc :+
    jsr editor_read_line
:
    ldx #0
    jsr basic_spaces
    lda basic_line,x
    beq basic_read
    cmp #'0'
    bcc @direct
    cmp #'9'+1
    bcs @direct
    jsr basic_numbered_line
    jcs basic_error
    jsr num_clear_variables
    jsr editor_advance_edited
    jmp basic_read
@direct:
    stz native_command
    jsr basic_direct_keyword
    bcs @normal
    jmp basic_boot
@normal:
    lda basic_line,x
    ldy basic_line+1,x
    cpy #'='
    beq @execute
    cpy #' '
    beq @execute
    cmp #'R'
    bne @other
    cpy #'U'
    jeq @run
    bra @execute
@other:
    cmp #'D'
    bne @not_dos
    ldy basic_line+1,x
    cpy #'O'
    beq @dos
    bra @execute
@not_dos:
    cmp #'L'
    beq @list_or_let
    cmp #'N'
    jeq @new
    cmp #'O'
    bne @execute
    jsr old_direct
    jcc basic_ready
@execute:
    stz basic_running
    stz basic_jump
    stz basic_resume
    stz loop_depth
    jsr basic_execute_line
    jcs basic_error
    lda basic_jump
    jeq basic_ready
    jmp direct_resume
@dos:
    lda #11
    jsr file_overlay
    jcc basic_read
    jmp basic_error
@list_or_let:
    lda basic_line+1,x
    cmp #'I'
    bne @execute
    lda basic_line+2,x
    cmp #'S'
    bne @execute
    ldy #0
@list_keyword:
    lda basic_line,x
    cmp basic_list_word,y
    jne basic_error
    inx
    iny
    cpy #4
    bne @list_keyword
    jsr basic_list
    jcs basic_error
    jmp basic_ready
@run:
    inx
    inx
    lda basic_line,x
    cmp #'N'
    bne basic_error
    inx
    jsr run_argument
    jcc basic_ready
    bra basic_error
@new:
    inx
    lda basic_line,x
    cmp #'E'
    bne basic_error
    inx
    lda basic_line,x
    cmp #'W'
    bne basic_error
    inx
    jsr basic_spaces
    lda basic_line,x
    bne basic_error
    jsr remember_new
    lda #cont_complete
    sta continue_valid
    jmp basic_ready
basic_error:
    lda num_error
    cmp #6
    beq :+
    stz continue_valid
:
    lda #8
    jsr file_overlay
    jmp basic_ready

basic_execute:
    stz num_depth
    stz num_error
    jsr basic_spaces
    lda basic_hook_execute+1
    beq @builtin
    phx
    txa
    ldy #>basic_line
    jsr keyword_execute
    plx
    bcc @builtin
    sta num_error
    bvc @hook_success
    sec
    rts
@hook_success:
    clc
    rts
@builtin:
    lda crunch_hint
    beq @text_dispatch
    jsr crunch_statement
    jmp (statement_vector)
@text_dispatch:
    ; A one-letter assignment cannot match a statement keyword.
    lda basic_line+1,x
    cmp #'='
    bne :+
    lda basic_line,x
    cmp #'A'
    bcc :+
    cmp #'Z'+1
    bcs :+
    jmp assignment_target
:
    jsr extended_statement
    beq @core
    bpl @handled
    jmp (statement_vector)
@handled:
    rts
@core:
    lda basic_line,x
    cmp #'R'
    bne :+
    ldy basic_line+1,x
    cpy #'U'
    bne :+
    ldy basic_line+2,x
    cpy #'N'
    bne :+
    inx
    inx
    inx
    jmp run_argument
:
    cmp #'?'
    jeq @short_print
    cmp #'I'
    beq @i_word
    cmp #'O'
    bne @not_open
    ldy basic_line+1,x
    cpy #'P'
    jeq basic_open
@not_open:
    cmp #'C'
    bne @not_close
    ldy basic_line+1,x
    cpy #'L'
    jeq @c_word
@not_close:
    cmp #'G'
    bne @not_go
    ldy basic_line+1,x
    cpy #'O'
    jeq @g_word
    cpy #'E'
    jeq @g_word
@not_go:
    cmp #'L'
    jeq @let
    cmp #'P'
    jne @variable
    ldy basic_line+1,x
    cpy #'R'
    jne @variable
    phx
    ldy #0
@keyword:
    lda basic_line,x
    cmp basic_print_word,y
    bne @not_print
    inx
    iny
    cpy #5
    bne @keyword
    ply
    lda basic_line,x
    cmp #'#'
    beq @file_print
    jmp cmd_print
@not_print:
    plx
    bra @variable
@file_print:
    inx
    lda #14
    jmp file_overlay
@short_print:
    inx
    jmp cmd_print
@i_word:
    lda basic_line+1,x
    cmp #'N'
    bne :+
    lda basic_line+2,x
    cmp #'P'
    jne @variable
    lda basic_line+3,x
    cmp #'U'
    jne @variable
    lda basic_line+4,x
    cmp #'T'
    jne @variable
    jmp basic_input
:
    cmp #'F'
    jne @variable
    jmp basic_if
@c_word:
    lda basic_line+2,x
    cmp #'O'
    jeq basic_close
    bra @variable
@g_word:
    ; GE and GO alone are valid variable names.
    lda basic_line+2,x
    cmp #'T'
    bne @variable
    lda basic_line+1,x
    cmp #'E'
    jeq basic_get
    jmp basic_goto
@let:
    lda basic_line+1,x
    cmp #'E'
    bne @variable
    lda basic_line+2,x
    cmp #'T'
    bne @variable          ; LE is a valid variable name.
    inx
    inx
    inx
    jsr basic_spaces
@variable:
    jmp assignment_target
@invalid:
    sec
    rts

basic_spaces:
    lda basic_line,x
    cmp #' '
    bne @done
    inx
    bra basic_spaces
@done:
    rts

basic_read_number:
    stz basic_number
    stz basic_number+1
    ; The first digit needs no multiplication.
    lda basic_line,x
    sec
    sbc #'0'
    cmp #10
    bcs @invalid
    sta basic_number
    inx
@digits:
    lda basic_line,x
    sec
    sbc #'0'
    cmp #10
    bcs @end
    jsr sanctum_decimal_digit
    bcs @invalid
    inx
    bra @digits
@end:
    clc
    rts
@invalid:
    sec
    rts

basic_first:
    stz basic_number
    stz basic_number+1
    rts

basic_next:
    clc
    lda basic_candidate
    adc #1
    sta basic_number
    lda basic_candidate+1
    adc #0
    sta basic_number+1
    rts

; Dispatch colon-separated statements without changing the stored source.
basic_execute_line:
    stz basic_skip
    ldx basic_resume
    stz basic_resume
@statement:
    jsr basic_poll_statement
    jcs basic_before_statement_break
    jsr basic_spaces
    cmp #0
    jeq @ok
    cmp #'R'
    bne @scan
    lda basic_line+1,x
    cmp #'E'
    bne @scan
    lda basic_line+2,x
    cmp #'M'
    jeq @ok
@scan:
    stz basic_packed_mode
    stx basic_statement
    ldy #0
@find:
    lda basic_line,x
    jeq @split
    cmp #34
    bne @colon
    tya
    eor #1
    tay
    jmp @advance
@colon:
    cmp #':'
    bne @packed_math
    cpy #0
    jeq @split
    jmp @advance
@packed_math:
    cpy #0
    jne @advance
    ; Ignore punctuation, spaces and digits during the math scan.
    cmp #'A'
    jcc @advance
    cmp #'^'
    jeq @mark_packed
    cmp #'L'
    beq @l_function
    cmp #'E'
    beq @e_function
    cmp #'S'
    beq @s_function
    cmp #'C'
    beq @c_function
    cmp #'T'
    beq @t_function
    cmp #'A'
    bne @advance
    lda basic_line+1,x
    cmp #'T'
    bne @advance
    bra @ends_n
@l_function:
    lda basic_line+1,x
    cmp #'O'
    bne @advance
    lda basic_line+2,x
    cmp #'G'
    beq @opening
    bra @advance
@e_function:
    lda basic_line+1,x
    cmp #'X'
    bne @advance
    lda basic_line+2,x
    cmp #'P'
    beq @opening
    bra @advance
@t_function:
    lda basic_line+1,x
    cmp #'A'
    bne @advance
    bra @ends_n
@c_function:
    lda basic_line+1,x
    cmp #'O'
    bne @advance
    lda basic_line+2,x
    cmp #'S'
    beq @opening
    bra @advance
@s_function:
    lda basic_line+1,x
    cmp #'I'
    beq @ends_n
    cmp #'Q'
    bne @advance
    lda basic_line+2,x
    cmp #'R'
    bne @advance
    bra @opening
@ends_n:
    lda basic_line+2,x
    cmp #'N'
    bne @advance
@opening:
    lda basic_line+3,x
    cmp #'('
    bne @advance
@mark_packed:
    lda #$80
    sta basic_packed_mode
@advance:
    inx
    jmp @find
@split:
    stx basic_separator
    stz basic_more
    cmp #0
    beq :+
    inc basic_more
:
    pha
    stz basic_line,x
    ldx basic_statement
    jsr basic_execute
    pla
    ldx basic_separator
    sta basic_line,x
    bcs @done
    lda basic_jump
    ora basic_skip
    bne @ok
    lda basic_running
    bne @advance_statement
    lda basic_resume
    beq @advance_statement
    stz basic_resume
    tax
    jmp @statement
@advance_statement:
    lda basic_line,x
    beq @ok
    inx
    jmp @statement
@ok:
    clc
@done:
    rts
basic_before_statement_break:
    jsr basic_remember
    jmp basic_break_result

basic_poll_statement:
    jsr basic_clock_poll
    bcc @done
    jsr basic_mouse_tick
    lda basic_running
    ora loop_depth
    beq @quiet
    jmp keyboard_break_check
@quiet:
    clc
@done:
    rts

basic_cls_done:
    jsr basic_spaces
    cmp #0
    jne basic_command_error
    jsr console_clear_text
    clc
    rts

basic_goto:
    lda basic_line+1,x
    cmp #'O'
    jne basic_command_error
    lda basic_line+2,x
    cmp #'T'
    jne basic_command_error
    lda basic_line+3,x
    cmp #'O'
    jne basic_command_error
    txa
    clc
    adc #4
    tax
    jsr basic_spaces
basic_jump_number:
    jsr basic_read_number
    jcs basic_command_error
    jsr basic_spaces
    cmp #0
    jne basic_command_error
    inc basic_jump
    clc
    rts
basic_if:
    inx
    inx
    stz num_depth
    inc if_expression
    jsr if_numeric_condition
    stz if_expression
    bcs basic_command_error
    jsr basic_spaces
    cmp #'G'
    beq @goto
    ldy #0
@then:
    lda basic_line,x
    cmp basic_then_word,y
    bne basic_command_error
    inx
    iny
    cpy #4
    bne @then
    jsr basic_if_truth
    beq @false
    jsr basic_spaces
    cmp #0
    beq @done
    cmp #'0'
    bcc @inline
    cmp #'9'+1
    bcs @inline
    jmp basic_jump_number
@goto:
    jsr basic_if_truth
    beq @false
    jmp basic_goto
@inline:
    jmp basic_execute
@false:
    inc basic_skip
@done:
    clc
    rts
num_relation_operand:
    jsr basic_spaces
    cmp #34
    beq @string
    jsr basic_string_expression_check
    bcc @string
    jmp num_sum
@string:
    jmp string_condition

basic_command_error:
    sec
    rts

rom_gate screen_arguments, screen84_arguments, 11

basic_then_word: .byte "THEN"

basic_list_word: .byte "LIST"
basic_screen_word: .byte "SCREEN"

; A RUN from within the program redirects the existing interpreter loop.
; Never accumulate return addresses on repeated restarts.
rom_gate run_argument, run_argument_rom, 11
basic_run:
    jsr run_reset
    jsr basic_first
    lda basic_running
    beq run_start
    jsr basic_seek
    lda basic_candidate
    sta basic_number
    lda basic_candidate+1
    sta basic_number+1
run_start:
    lda basic_running
    beq @direct
    inc basic_jump
    clc
    rts
@direct:
    inc basic_running
    jmp basic_run_lines
run_reset:
    ; Only the execution cursor and bank selection are specific to RUN.
    lda basic_ram_bank
    sta basic_bank_register
    stz basic_jump
    stz basic_resume
    jmp basic_clr_state
; Direct GOTO and CONT both retain suspended frames. Only CONT uses a
; non-exact seek because STOP at end of line saves the line number + 1.
direct_resume:
    lda basic_jump
    bpl :+
    stz basic_jump
:
    lda #$ff
    sta basic_executing_line+1
    lda continue_valid
    cmp #cont_saved
    beq @frames
    stz gosub_depth
    bra @start
@frames:
    ldy continue_loop_depth
    sty loop_depth
@restore_loop:
    dey
    bmi @start
    lda continue_loops,y
    sta loop_stack,y
    bra @restore_loop
@start:
    stz continue_valid
    jsr run_start
    jcs basic_error
    jmp basic_ready

basic_run_lines:
    stz run_sequential
@line:
    jsr runtime_seek
    bcc @end
    lda basic_jump
    beq @copy_line
    lda basic_candidate
    cmp basic_number
    bne @missing
    lda basic_candidate+1
    cmp basic_number+1
    bne @missing
@copy_line:
    lda basic_candidate
    sta basic_executing_line
    lda basic_candidate+1
    sta basic_executing_line+1
    stz basic_jump
    lda (basic_record)
    sta run_next_record
    ldy #1
    lda (basic_record),y
    sta run_next_record+1
    jsr basic_record_body
    jsr crunch_flow
    bcs @done
    bne @line_done
    jsr resident_run_view
    bcs @done
    bne @line_done
    ; A restored frame may point at the decoded line terminator.
    ldy basic_resume
    beq @body
    lda basic_line,y
    bne @body
    stz basic_resume
    bra @advance_line
@body:
    jsr fn_capture_line
    jsr basic_execute_line
    bcs @done
@line_done:
    lda basic_running
    beq @reset
    lda basic_jump
    bne @line
@advance_line:
    jsr basic_next
    inc run_sequential
    bra @line
@end:
    lda basic_jump
    bne @missing
    lda #cont_complete
    sta continue_valid
    clc
    bra @done
@missing:
    lda #22
    sta num_error
    sec
@done:
    bcc @reset
    lda basic_executing_line
    sta basic_failed_line
    lda basic_executing_line+1
    sta basic_failed_line+1
@reset:
    stz basic_jump
    stz basic_running
    php
    lda continue_valid
    cmp #cont_saved
    beq :+
    stz loop_depth
    stz gosub_depth
:
    plp
    rts


; The native launch convention encodes the keywords but leaves the
; REM payload in PETSCII. A numbered program's RUN must not replace it.
.segment "LIST_UI"
rom_gate native_tail_spaces, basic_spaces, 0
rom_gate run_read_number, basic_read_number, 0
rom_gate run_first, basic_first, 0
rom_gate run_cleanup, run_reset, 0
rom_gate run_seek, basic_seek, 0
rom_gate run_at_line, run_start, 0
rom_gate run_from_first, basic_run, 0
run_argument_rom:
    jsr native_tail_spaces
    cmp #0
    beq @start
    cmp #':'
    beq @tail
    cmp #'0'
    bcc @zero
    cmp #'9'+1
    bcs @zero
    jsr run_read_number
    bcs @bad
    lda basic_number+1
    cmp #250
    bcs @bad
    bra @target
@tail:
    jsr native_run_tail_rom
@start:
    jmp run_from_first
@zero:
    jsr run_first
@target:
    jsr run_cleanup
    jsr run_seek
    bcc @missing
    lda basic_candidate
    cmp basic_number
    bne @missing
    lda basic_candidate+1
    cmp basic_number+1
    bne @missing
    jmp run_at_line
@missing:
    lda #22
    sta num_error
@bad:
    sec
    rts
native_run_tail_rom:
    lda basic_running
    bne @done
    inx
    jsr native_tail_spaces
    cmp #'R'
    bne @done
    lda basic_line+1,x
    cmp #'E'
    bne @done
    lda basic_line+2,x
    cmp #'M'
    bne @done
    inx
    inx
    inx
    lda #$8a                ; RUN
    sta native_command
    lda #':'
    sta native_command+1
    lda #$8f                ; REM
    sta native_command+2
    ldy #3
@copy:
    lda basic_line,x
    sta native_command,y
    beq @done
    inx
    iny
    cpy #native_command_limit
    bcc @copy
    lda basic_line,x
    beq @terminate
    stz native_command     ; An overlong argument must not select a partial name.
@terminate:
    lda #0
    sta native_command,y
@done:
    rts

.segment "CODE"
basic_print_word:
    .byte "PRINT"


sanctum_decimal_digit:
    sta basic_digit
    asl basic_number
    rol basic_number+1
    bcs @overflow
    lda basic_number
    sta basic_decimal
    lda basic_number+1
    sta basic_decimal+1
    asl basic_number
    rol basic_number+1
    bcs @overflow
    asl basic_number
    rol basic_number+1
    bcs @overflow
    clc
    lda basic_number
    adc basic_decimal
    sta basic_number
    lda basic_number+1
    adc basic_decimal+1
    sta basic_number+1
    bcs @overflow
    lda basic_number
    adc basic_digit
    sta basic_number
    bcc @limit
    inc basic_number+1
    beq @overflow
@limit:
    lda basic_number+1
    cmp #250
    rts
@overflow:
    sec
    rts

basic_clr:
    jsr video_end
    bcs basic_end_done
; CLR and every form of RUN use the same file, variable, DATA,
; continuation and control-stack reset. Only CLR parses a terminator.
basic_clr_state:
    lda #8
    jsr close_all
    stz continue_valid
    stz loop_depth
    stz gosub_depth
    jsr data_reset
    jsr num_clear_variables
    clc
    rts

basic_end:
    jsr video_end
    bcs basic_end_done
    jsr basic_remember_next
    stz basic_running
    inc basic_skip
    clc
basic_end_done:
    rts

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"

error_division_by_zero = 1
error_illegal_quantity = 7
error_overflow = 12
error_fm_depth = 13
error_map_type = 18

basic_error_overlay:
    stz cmd_active
    stz seq_emitting
    lda num_error
    cmp #6
    bne :+
    stz exec_active
:
    lda num_error
    cmp #19
    jcs @channel
    cmp #error_map_type
    jeq @type
    cmp #error_unopened
    jeq @unopened
    cmp #0
    jeq @syntax
    cmp #14
    jeq @device
    cmp #15
    jeq @file
    cmp #16
    jeq @verify
    cmp #error_undefined_function
    beq @undefined
    cmp #3
    beq @no_data
    cmp #error_return_without_gosub
    beq @return_error
    cmp #error_gosub_stack_full
    beq @stack_error
    cmp #10
    beq @stack_error
    cmp #6
    beq @break_message
    cmp #9
    beq @subscript
    cmp #8
    beq @continue
    cmp #error_illegal_quantity
    beq @quantity
    cmp #error_overflow
    beq @overflow
    cmp #error_fm_depth
    jeq @fm_depth
    ldx #0
@arithmetic:
    lda basic_divide_text,x
    jeq @where
    jsr file_call_console_putc
    inx
    bra @arithmetic
@undefined:
    ldx #0
@undefined_text:
    lda basic_undefined_text,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @undefined_text
@no_data:
    ldx #0
@data_message:
    lda basic_no_data,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @data_message
@return_error:
    ldx #0
@return_message:
    lda basic_return_error,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @return_message
@stack_error:
    ldx #0
@stack_message:
    lda basic_stack_error,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @stack_message
@break_message:
    ldx #0
@break_text:
    lda basic_break_text,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @break_text
@subscript:
    ldx #0
@subscript_text:
    lda basic_subscript_text,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @subscript_text
@continue:
    ldx #0
@continue_text:
    lda basic_continue_text,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @continue_text
@quantity:
    ldx #0
@quantity_text:
    lda basic_quantity_text,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @quantity_text
@overflow:
    ldx #0
@overflow_text:
    lda basic_overflow_text,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @overflow_text
@syntax:
    ldx #0
@message:
    lda basic_error_text,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @message
@where:
    lda basic_failed_line+1
    cmp #$ff
    beq @newline
    lda #' '
    jsr file_call_console_putc
    lda #'I'
    jsr file_call_console_putc
    lda #'N'
    jsr file_call_console_putc
    lda #' '
    jsr file_call_console_putc
    lda basic_failed_line
    sta num_value
    lda basic_failed_line+1
    sta num_value+1
    jsr file_call_num_print_unsigned
@newline:
    lda #13
    jsr file_call_console_putc
@ready:
    rts
@fm_depth:
    ldx #0
@depth_text:
    lda basic_fm_depth_text,x
    beq @where
    jsr file_call_console_putc
    inx
    bra @depth_text

@device:
    ldx #0
@device_loop:
    lda io_absent_text,x
    jeq @where
    jsr file_call_console_putc
    inx
    bra @device_loop
@type:
    ldx #0
@type_loop:
    lda @type_text,x
    jeq @where
    jsr file_call_console_putc
    inx
    bra @type_loop
@channel:
    ldx #0
    cmp #19
    beq @show_channel
    ldx #(@file_data-@illegal_direct)
    cmp #20
    beq @show_channel
    ldx #(@too_long-@illegal_direct)
    cmp #21
    beq @show_channel
    ldx #(@no_line-@illegal_direct)
    cmp #22
    beq @show_channel
    ldx #(@redim-@illegal_direct)
    cmp #23
    beq @show_channel
    ldx #(@bad_device-@illegal_direct)
    cmp #25
    beq @show_channel
    ldx #(@next_missing-@illegal_direct)
@show_channel:
    lda @illegal_direct,x
    jeq @where
    jsr file_call_console_putc
    inx
    bra @show_channel
@illegal_direct: .asciiz "?ILLEGAL DIRECT ERROR"
@file_data: .asciiz "?FILE DATA ERROR"
@too_long: .asciiz "?STRING TOO LONG ERROR"
@no_line: .asciiz "?UNDEF'D STATEMENT ERROR"
@redim: .asciiz "?REDIM'D ARRAY ERROR"
@bad_device: .asciiz "?ILLEGAL DEVICE NUMBER ERROR"
@next_missing: .asciiz "?NEXT WITHOUT FOR ERROR"
@type_text: .asciiz "?TYPE MISMATCH ERROR"
@unopened:
    ldx #0
@unopened_loop:
    lda @cmd_error_text,x
    jeq @where
    jsr file_call_console_putc
    inx
    bra @unopened_loop
@cmd_error_text: .asciiz "?FILE NOT OPEN ERROR"
@file:
    ldx #0
@file_loop:
    lda io_missing_text,x
    jeq @where
    jsr file_call_console_putc
    inx
    bra @file_loop
@verify:
    ldx #0
@verify_loop:
    lda io_verify_text,x
    jeq @where
    jsr file_call_console_putc
    inx
    bra @verify_loop
io_verify_text: .asciiz "?VERIFY ERROR"
io_absent_text: .asciiz "?DEVICE NOT PRESENT ERROR"
io_missing_text: .asciiz "?FILE NOT FOUND ERROR"

basic_undefined_text: .asciiz "?UNDEF'D FUNCTION ERROR"
basic_subscript_text: .asciiz "?BAD SUBSCRIPT ERROR"
basic_continue_text: .asciiz "?CAN'T CONTINUE ERROR"
basic_quantity_text: .asciiz "?ILLEGAL QUANTITY ERROR"
basic_error_text:
    .byte "?SYNTAX ERROR",0
basic_no_data: .asciiz "?OUT OF DATA ERROR"
basic_return_error: .asciiz "?RETURN WITHOUT GOSUB ERROR"
basic_stack_error: .asciiz "?OUT OF MEMORY ERROR"
basic_break_text: .asciiz "BREAK"
basic_divide_text: .asciiz "?DIVISION BY ZERO ERROR"

basic_overflow_text: .byte "?OVERFLOW ERROR",0

basic_fm_depth_text: .asciiz "?DEPTH ERROR"

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"
rom_gate input_keyboard_get_gate, keyboard_get, 0

; GET reads at most one character per target. Keyboard and assignment
; helpers must execute in their own ROM bank, including the break path.
basic_get_keyboard_rom:
    lda basic_running
    jeq input_direct_error
    stz ch_more
    stz ch_stop
    inx
    inx
    inx
@variable:
    jsr bank4_basic_spaces
    stz num_depth
    jsr string_check_rom
    bcs @numeric
    jsr string_reference_ext_rom
    jcs @bad
    phy
    jsr get_key
    ply
    cmp #3
    beq @break
    jsr basic_string_get_ext_rom
    bcs @bad
    bra @next
@numeric:
    jsr var_reference_ext_rom
    bcs @bad
    jsr get_key
    cmp #3
    beq @break
    cmp #0
    beq @value
    cmp #','
    beq @comma
    cmp #':'
    beq @colon
    cmp #'$'
    beq @zero
    cmp #'%'
    beq @zero
    ; The decimal reader accepts an isolated sign, exponent or point.
    cmp #' '
    beq @zero
    cmp #'+'
    beq @zero
    cmp #'-'
    beq @zero
    cmp #'.'
    beq @zero
    cmp #'E'
    beq @zero
    sec
    sbc #'0'
    cmp #10
    bcc @value
    ; R49 reports malformed keyboard data without a program location.
    lda #$ff
    sta basic_executing_line+1
    bra @bad
@comma:
    inc ch_more
    bra @zero
@colon:
    inc ch_stop
@zero:
    lda #0
@value:
    jsr basic_unsigned_byte_ext_rom
    jsr var_write_ext_rom
@next:
    jsr bank4_basic_spaces
    cmp #0
    beq @done
    cmp #','
    bne @bad
    inx
    jmp @variable
@done:
    jmp input_complete
@bad:
    sec
    rts
@break:
    jmp input_interrupted

; A comma in a numeric field supplies one additional empty field.
; A colon terminates just this field. Unused delimiters are extra data.
get_key:
    stz ch_stop
    lda ch_more
    beq :+
    stz ch_more
    lda #0
    rts
:
    phx
    jsr input_keyboard_get_gate
    plx
    rts

.segment "CODE"
basic_sleep:
    jsr basic_spaces
    cmp #0
    beq @zero
    jsr num_statement_value
    bcs @done
    lda num_value
    ldy num_value+1
    bra @set
@zero:
    tay
@set:
    sta sleep_left
    sty sleep_left+1
    ; Discard a stale polled frame, then wait on the shared jiffy clock.
    jsr basic_clock_poll
@next_frame:
    lda basic_jiffy
@wait:
    jsr basic_clock_poll
    cmp basic_jiffy
    beq @wait
    jsr basic_mouse_tick
    jsr keyboard_break_check
    bcs @break
    lda sleep_left
    bne @decrement
    lda sleep_left+1
    beq @complete
    dec sleep_left+1
@decrement:
    dec sleep_left
    bra @next_frame
@complete:
    clc
@done:
    rts
@break:
    jsr basic_remember_next
    jmp basic_break_result

sleep_left = native_workspace+$bc

.segment "BASIC_CORE"
string_asc:
    jsr string_function_operand
    bcs @done
    cmp #0
    beq @result
    lda $00
    pha
    lda string_payload_bank
    sta $00
    lda (string_pointer)
    tay
    pla
    sta $00
    tya
@result:
    jmp basic_unsigned_byte_ext_rom
@done:
    rts

basic_unsigned_byte_ext_rom:
    stz num_wide
    sta num_value
    stz num_value+1
    stz num_fraction
    stz num_fraction+1
    clc
    rts

.segment "BASIC_CORE"
basic_mouse_tick_ext_rom:
    lda mouse_enabled
    beq @done
    phx
    lda $9f25
    pha
    stz $9f25
    lda $9f20
    pha
    lda $9f21
    pha
    lda $9f22
    pha
    jsr extension_call_kernal_mouse_scan
    pla
    sta $9f22
    pla
    sta $9f21
    pla
    sta $9f20
    pla
    sta $9f25
    plx
@done:
    rts

; Return carry set for unrelated identifiers, without changing X.
basic_mouse_value_ext_rom:
    lda basic_line,x
    cmp #'M'
    bne @unmatched
    lda basic_line+2,x
    cmp #'0'
    bcc @match
    cmp #'9'+1
    bcc @unmatched
    cmp #'A'
    bcc @match
    cmp #'Z'+1
    bcc @unmatched
@match:
    lda basic_line+1,x
    cmp #'B'
    beq @buttons
    ldy #0
    cmp #'X'
    beq @position
    cmp #'Y'
    bne @unmatched
    ldy #2
@position:
    lda mouse_pos,y
    jsr basic_unsigned_byte_ext_rom
    lda mouse_pos+1,y
    sta num_value+1
    bra @advance
@buttons:
    lda mouse_buttons
    jsr basic_unsigned_byte_ext_rom
@advance:
    inx
    inx
    clc
    rts
@unmatched:
    sec
    rts

.segment "BASIC_CORE"
math_vpeek:
    jsr extension_call_num_enter_depth
    bcs @error
    txa
    clc
    adc #6
    tax
    jsr extension_call_num_expression
    bcs @depth_error
    lda num_value+1
    bne @depth_error
    lda num_value
    cmp #2
    bcs @depth_error
    pha
    jsr extension_call_basic_file_comma
    bcs @pop_error
    jsr extension_call_num_expression
    bcs @pop_error
    jsr bank4_basic_spaces
    cmp #')'
    bne @pop_error
    inx
    dec num_depth
    stz $9f25
    lda num_value
    sta $9f20
    lda num_value+1
    sta $9f21
    pla
    sta $9f22
    lda $9f23
    jmp basic_unsigned_byte_ext_rom
@pop_error:
    pla
@depth_error:
    dec num_depth
@error:
    sec
    rts

.segment "CODE"

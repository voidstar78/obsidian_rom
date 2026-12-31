; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

; BASIC executes in RAM bank 0, even when BANK selects another user bank.
gosub_stack = line_index+line_index_capacity*4
gosub_depth = loop_stack+loop_stride*loop_max
basic_executing_line = gosub_depth+1
.assert gosub_stack+gosub_frame_size*gosub_frames <= loop_stack, error, "GOSUB frames overlap FOR frames"
.assert basic_executing_line+2 <= continue_loops, error, "GOSUB state overlaps CONT frames"
gosub_frame_size = 4
gosub_frames = 16
error_return_without_gosub = 4
error_gosub_stack_full = 5

basic_gosub:
    lda basic_running
    beq basic_gosub_invalid
    ldy gosub_depth
    cpy #gosub_frames*gosub_frame_size
    bcs basic_gosub_full
    jsr basic_spaces
    jsr basic_jump_number
    bcs basic_gosub_invalid
    bra basic_gosub_frame

; The resident dispatcher has already parsed and validated the line number.
basic_gosub_target:
    lda gosub_depth
    cmp #gosub_frames*gosub_frame_size
    bcs basic_gosub_full
    inc basic_jump
basic_gosub_frame:
    ldy gosub_depth
    lda basic_executing_line
    sta gosub_stack,y
    lda basic_executing_line+1
    sta gosub_stack+1,y
    lda basic_separator
    clc
    adc basic_more
    sta gosub_stack+2,y
    lda loop_depth
    sta gosub_stack+3,y
    tya
    clc
    adc #gosub_frame_size
    sta gosub_depth
    clc
    rts
basic_gosub_full:
    lda #error_gosub_stack_full
    sta num_error
basic_gosub_invalid:
    sec
    rts

basic_return:
    jsr video_end
    bcs @invalid
    lda gosub_depth
    beq @empty
    sec
    sbc #gosub_frame_size
    sta gosub_depth
    tay
    lda gosub_stack,y
    sta basic_number
    lda gosub_stack+1,y
    sta basic_number+1
    lda gosub_stack+2,y
    sta basic_resume
    ; Drop loops opened by the subroutine. Never resurrect a consumed frame.
    lda gosub_stack+3,y
    cmp loop_depth
    bcs @resume
    sta loop_depth
@resume:
    inc basic_jump
    clc
    rts
@empty:
    lda #error_return_without_gosub
    sta num_error
@invalid:
    sec
    rts

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Frames live in SAVE staging while BASIC evaluates an expression.
; The first input page is the former single-function save page.
fn_nested_lines = $b000
fn_frame_state = $b300
.assert fn_nested_lines+(fn_max_frames-1)*$100 = fn_frame_state, error, "FN lines overlap frame state"
.assert fn_frame_state+fn_max_frames*16 +2 <= dos_workspace, error, "FN frames overlap DOS"

.segment "BASIC_CORE"
rom_gate fn_push_frame, fn_push_frame_rom, 12
rom_gate fn_pop_frame, fn_pop_frame_rom, 12

.segment "BANNEX"
fn_frame_offset:
    pha
    asl
    asl
    asl
    asl
    tax
    pla
    rts

fn_push_frame_rom:
    lda fn_busy
    jsr fn_frame_offset
    ldy #0
@binding:
    lda fn_formal,y
    sta fn_frame_state,x
    inx
    iny
    cpy #9
    bne @binding
    jsr fn_map_frame_line
@line:
    lda basic_line,y
    sta (md_source),y
    iny
    bne @line
    jmp fn_unmap_frame_line

fn_pop_frame_rom:
    dec fn_busy
    lda fn_busy
    jsr fn_frame_offset
    ldy #0
@binding:
    lda fn_frame_state,x
    sta fn_formal,y
    inx
    iny
    cpy #9
    bne @binding
    jsr fn_map_frame_line
@line:
    lda (md_source),y
    sta basic_line,y
    iny
    bne @line
    jmp fn_unmap_frame_line

; Leave the selected frame at (md_source). The caller's source pointer
; is saved in frame scratch for this non-reentrant copy.
fn_map_frame_line:
    lda a:md_source
    sta fn_frame_pointer_save
    lda a:md_source+1
    sta fn_frame_pointer_save+1
    ldx fn_busy
    lda fn_frame_pages,x
    sta a:md_source+1
    stz a:md_source
    ldy #0
    rts

fn_unmap_frame_line:
    lda fn_frame_pointer_save
    sta a:md_source
    lda fn_frame_pointer_save+1
    sta a:md_source+1
    rts

fn_frame_pages:
    .byte >fn_saved_line, >fn_nested_lines, >(fn_nested_lines+$100), >(fn_nested_lines+$200)
fn_frame_pointer_save = fn_frame_state+fn_max_frames*16

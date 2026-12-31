; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Function records refer to numbered BASIC source. They are cleared before
; program replacement or editing. Workspaces are in system RAM bank zero.
; SAVE borrows these scratch pages, so the definition list itself
; lives in the normal BASIC arena and consumes space only as needed.
fn_head = $b7f0
fn_line = fn_head+2
fn_key = $ac60
fn_formal = fn_key+2
fn_busy = fn_line+2
fn_argument = fn_formal+2
fn_saved_line = $ad00
fn_max_frames = 4
.assert save_old_chain+save_old_max*4 <= fn_head, error, "FN state overlaps SAVE chain"
.assert fn_busy+1 <= native_workspace, error, "FN state overlaps native workspace"
.assert fn_argument+7 <= fn_saved_line, error, "FN workspace overlaps saved input"
error_undefined_function = 11

.segment "CODE"
rom_gate basic_def, basic_def_rom, 4
; Tail entry keeps the packed evaluator at its original stack depth.
assignment_target:
    jsr rom_bridge_ram
    .word assignment_target_rom
    .byte 4
    beq variable_assignment_fallback_local
    rts
variable_assignment_fallback_local:
    jmp variable_assignment_rhs

fn_capture_line:
    lda basic_record
    sta fn_line
    lda basic_record+1
    sta fn_line+1
    rts

.segment "BASIC_CORE"
; Parse the significant first two letters/digits without allocating a
; scalar variable. Return the name in fn_key and X after the identifier.
fn_name:
    jsr bank4_basic_spaces
    cmp #'A'
    bcc @invalid
    cmp #'Z'+1
    bcs @invalid
    sta fn_key
    stz fn_key+1
    inx
@more:
    lda basic_line,x
    cmp #'0'
    bcc @done
    cmp #'9'+1
    bcc @keep
    cmp #'A'
    bcc @done
    cmp #'Z'+1
    bcs @done
@keep:
    ldy fn_key+1
    bne :+
    sta fn_key+1
:
    inx
    bra @more
@done:
    clc
    rts
@invalid:
    sec
    rts

fn_find:
    lda fn_head
    sta md_source
    lda fn_head+1
    sta md_source+1
@loop:
    lda md_source+1
    beq @missing
    ldy #2
    lda (md_source),y
    cmp fn_key
    bne @next
    iny
    lda (md_source),y
    cmp fn_key+1
    beq @match
@next:
    ldy #0
    lda (md_source),y
    pha
    iny
    lda (md_source),y
    sta md_source+1
    pla
    sta md_source
    bra @loop
@match:
    clc
    rts
@missing:
    sec
    rts

basic_def_rom:
    lda basic_running
    jeq fn_bad
    jsr bank4_basic_spaces
    cmp #'F'
    jne fn_bad
    lda basic_line+1,x
    cmp #'N'
    jne fn_bad
    inx
    inx
    jsr fn_name
    jcs fn_bad
    lda fn_key
    pha
    lda fn_key+1
    pha
    jsr bank4_basic_spaces
    cmp #'('
    jne @invalid
    inx
    jsr fn_name
    jcs @invalid
    jsr bank4_basic_spaces
    cmp #')'
    jne @invalid
    inx
    jsr bank4_basic_spaces
    cmp #'='
    bne @invalid
    inx
    jsr bank4_basic_spaces
    beq @invalid
    lda fn_key
    sta fn_formal
    lda fn_key+1
    sta fn_formal+1
    pla
    sta fn_key+1
    pla
    sta fn_key
    jsr fn_find
    bcc @record
    phx
    lda #9
    sta num_value
    stz num_value+1
    jsr extension_call_arena_alloc
    plx
    bcs fn_full
    lda arena_pointer
    sta md_source
    lda arena_pointer+1
    sta md_source+1
    ldy #0
    lda fn_head
    sta (md_source),y
    iny
    lda fn_head+1
    sta (md_source),y
    lda md_source
    sta fn_head
    lda md_source+1
    sta fn_head+1
@record:
    ldy #2
    lda fn_key
    sta (md_source),y
    iny
    lda fn_key+1
    sta (md_source),y
    iny
    lda fn_formal
    sta (md_source),y
    iny
    lda fn_formal+1
    sta (md_source),y
    iny
    lda fn_line
    sta (md_source),y
    iny
    lda fn_line+1
    sta (md_source),y
    iny
    txa
    sta (md_source),y
    clc
    rts
@invalid:
    pla
    pla
fn_bad:
    sec
    rts
fn_full:
    lda #10
    sta num_error
    sec
    rts

; Packed numeric factor. Parse arguments before switching the input page.
dp_fn:
    lda fn_busy
    cmp #fn_max_frames
    bcs fn_bad
    inx
    inx
    jsr fn_name
    bcs fn_bad
    jsr bank4_basic_spaces
    cmp #'('
    bne fn_bad
    jsr fn_find
    jcs fn_undefined
    lda md_source
    pha
    lda md_source+1
    pha
    inx
    stx dp_position
    ; An FN argument may use legacy-backed atoms such as PEEK.
    lda basic_packed_mode
    pha
    lda #$80
    sta basic_packed_mode
    jsr mb_if_or
    php
    pla
    tay
    pla
    sta basic_packed_mode
    pla
    sta md_source+1
    pla
    sta md_source
    phy
    plp
    bcs fn_bad
    jsr dp_peek
    cmp #')'
    bne fn_bad
    inx
    phx
    lda if_expression
    pha
    jsr fn_push_frame
    ldy #4
    lda (md_source),y
    sta fn_formal
    iny
    lda (md_source),y
    sta fn_formal+1
    iny
    jsr fn_expand_definition
    ldx #6
@argument:
    lda mb_fac,x
    sta fn_argument,x
    dex
    bpl @argument
    jsr fn_copy_definition
    stz dp_position
    inc fn_busy
    lda #1
    sta if_expression
    jsr mb_if_or
    bcs @restore
    jsr dp_peek
    cmp #1
@restore:
    php
    jsr fn_pop_frame
    pla
    tay
    pla
    sta if_expression
    plx
    stx dp_position
    phy
    plp
    rts
fn_undefined:
    lda #error_undefined_function
    sta num_error
    sec
    rts

fn_read_formal:
    lda fn_busy
    beq @miss
    phx
    jsr fn_name
    bcs @no
    lda fn_key
    cmp fn_formal
    bne @no
    lda fn_key+1
    cmp fn_formal+1
    bne @no
    lda basic_line,x
    cmp #'('
    beq @no
    cmp #'%'
    beq @no
    cmp #'$'
    beq @no
    stx dp_position
    pla
    ldx #6
@value:
    lda fn_argument,x
    sta mb_fac,x
    dex
    bpl @value
    clc
    rts
@no:
    plx
@miss:
    sec
    rts

; Entry from the fixed-point expression lane. C/Z follow keyword lookup.
fn_legacy:
    phx
    stz md_depth
    jsr dp_fn
    bcs @bad
    jsr mb_to_legacy
    bcs @bad
    pla
    ldx dp_position
    clc
    rts
@bad:
    plx
    lda #1
    sec
    rts

; TI assignment is distinct from TI$ and ordinary names beginning with TI.
.segment "BASIC_CORE"
; Classify the LHS and resolve a numeric slot without returning
; through the bank bridge between each probe. Z clear means completed.
assignment_target_rom:
    ; A single ordinary letter immediately before '=' has a fixed slot.
    lda basic_line+1,x
    cmp #'='
    bne @classify
    lda basic_line,x
    sec
    sbc #'A'
    cmp #26
    bcs @classify
    tay
    inx
    stz num_depth
    jsr scalar_address_fast
    bra @resolved
@classify:
    jsr ti_match_rom
    bcs @string
    jsr ti_assign_rom
    bra @done
@string:
    jsr string_check_rom
    bcs @numeric
    jsr basic_string_assign_ext_rom
@done:
    lda #1
    rts
@numeric:
    stz num_depth
    jsr var_reference_ext_rom
@resolved:
    bcs @done
    jsr bank4_basic_spaces
    cmp #'='
    bne @bad
    inx
    bit var_integer
    bmi @legacy
    ; Keep target resolution, packed evaluation and store in bank 4.
    ; Speculative evaluation can change the target and input position.
    lda var_pointer
    pha
    lda var_pointer+1
    pha
    lda var_integer
    pha
    phx
    jsr mb_assignment
    plx
    restore_assignment_target
    bcs @legacy
    ; Tail store preserves X (the nonzero offset just past '=').
    ; Its PLX clears Z, signaling completion to the caller.
    jmp mb_write_slot
@bad:
    sec
    bra @done
@legacy:
    lda #0
    rts
ti_match_rom:
    lda basic_line,x
    cmp #'T'
    bne @miss
    lda basic_line+1,x
    cmp #'I'
    bne @miss
    phx
    inx
    inx
    jsr bank4_basic_spaces
    cmp #'='
    bne @restore
    pla
    inx
    clc
    rts
@restore:
    plx
@miss:
    sec
    rts

.segment "BASIC_CORE"
ti_assign_rom:
    stx dp_position
    stz md_depth
    jsr dp_sum
    bcs @bad
    jsr dp_peek
    cmp #0
    bne @bad
    lda mb_fac
    beq @zero
    bit mb_fac+mb_sign_byte
    bmi @bad
    cmp #$99
    bcs @bad
    cmp #$81
    bcc @zero
    eor #$ff
    clc
    adc #$99
    tax
    bra @shift
@zero:
    stz mb_fac+1
    stz mb_fac+2
    stz mb_fac+3
    bra @write
@next:
    lsr mb_fac+1
    ror mb_fac+2
    ror mb_fac+3
@shift:
    dex
    bpl @next
@write:
    php
    sei
    lda mb_fac+3
    sta basic_jiffy
    lda mb_fac+2
    sta basic_jiffy+1
    lda mb_fac+1
    sta basic_jiffy_high
    plp
    clc
    rts
@bad:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

dp_ti:
    inx
    inx
    stx dp_position
    lda #$98
    sta mb_fac
    stz mb_fac+mb_sign_byte
    stz mb_fac+mb_guard
    stz mb_fac+4
    php
    sei
    lda basic_jiffy_high
    sta mb_fac+1
    lda basic_jiffy+1
    sta mb_fac+2
    lda basic_jiffy
    sta mb_fac+3
    plp
    jsr mb_normal
    jmp decimal_factor_success

; Unsigned radix literals for the packed evaluator. Each digit is added
; through the existing decimal-style shift helper; all accepted 24-bit
; values are exactly representable.
dp_hex:
    inx
    stx dp_position
    jsr mb_zero
    ldx dp_position
    jsr dp_hex_digit
    bcs @invalid
@digit:
    pha
    lda mb_fac
    beq :+
    clc
    adc #4
    bcs @overflow
    sta mb_fac
:
    jsr mb_fac_to_arg
    pla
    jsr mb_float
    jsr mb_add_arg
    inc dp_position
    ldx dp_position
    jsr dp_hex_digit
    bcc @digit
    jmp decimal_factor_success
@overflow:
    pla
@invalid:
    jmp decimal_factor_failed

dp_hex_digit:
    lda basic_line,x
    jsr md_as_digit
    bcc @done
    lda basic_line,x
    cmp #'A'
    bcc @bad
    cmp #'F'+1
    bcs @bad
    sec
    sbc #'A'-10
    clc
@done:
    rts
@bad:
    sec
    rts


; Adapt the existing numeric math functions when evaluating an FN body.
; Parse the argument in the packed lane so its formal is still in scope.
fn_math_factor:
    phy
    txa
    clc
    adc #4
    sta dp_position
    jsr mb_if_or
    ply
    bcs @bad
    phy
    jsr dp_peek
    cmp #')'
    bne @argument_error
    inc dp_position
    jsr mb_to_legacy
    ply
    bcs @bad
    lda math_targets_low,y
    sta math_function_vector
    lda math_targets_high,y
    sta math_function_vector+1
    jsr math_invoke
    bcs @bad
    jsr mb_from_legacy
    jmp decimal_factor_success
@argument_error:
    ply
@bad:
    jmp decimal_factor_failed

.segment "LIST_UI"
fn_expand_definition_rom:
    lda basic_pointer
    pha
    lda basic_pointer+1
    pha
    lda (md_source),y
    clc
    adc #4
    sta basic_pointer
    iny
    lda (md_source),y
    adc #0
    sta basic_pointer+1
    iny
    lda (md_source),y
    pha
    jsr resident_expand_rom
    pla
    tay
    pla
    sta basic_pointer+1
    pla
    sta basic_pointer
    rts

fn_copy_definition_rom:
    ldx #0
@copy:
    lda resident_text,y
    beq @end
    cmp #':'
    beq @end
    sta basic_line,x
    iny
    inx
    bne @copy
@end:
    stz basic_line,x
    rts

.segment "BASIC_CORE"
rom_gate fn_expand_definition, fn_expand_definition_rom, 11
rom_gate fn_copy_definition, fn_copy_definition_rom, 11

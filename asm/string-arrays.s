; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"

; Bank 0 metadata. Descriptors and payloads stay in the BASIC arena.
basic_chars = var_array_page+var_capacity
string_array_low = basic_chars+$80
string_array_high = string_array_low+$40
.assert string_array_high+$40 <= save_buffer, error, "String metadata overlaps SAVE staging"
string_payload_bank = $b635
string_source_bank = $b636

string_arrays_clear_ext_rom:
    open_variable_index
    lda #0
    ldy #127
@length:
    sta basic_chars,y
    dey
    bpl @length
    ldy #63
@descriptor:
    lda #0
    sta string_array_low,y
    sta string_array_high,y
    dey
    bpl @descriptor
    close_variable_index
    rts

string_dim:
    jsr basic_string_name
    bcs @bad
    jsr bank4_basic_spaces
    cmp #'('
    beq @array
    jsr dim_scalar_end
    bcs @done
    jmp extension_call_string_descriptor
@array:
    lda #3
    jmp array_dispatch
@bad:
    sec
@done:
    rts

.segment "BASIC_CORE"
string_reference_ext_rom:
    jsr basic_string_name
    bcs @done
    jsr bank4_basic_spaces
    cmp #'('
    bne @scalar
    lda #2
    jmp array_dispatch
@scalar:
    clc
@done:
    rts

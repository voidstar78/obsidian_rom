; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_FILES"
; Each arena block has a bound byte count, exclusive end address,
; inclusive 16-bit bounds in source order, then contiguous values.
; The leftmost subscript changes fastest.
ar_mode = array_indices+array_max_dimensions*2
ar_width = ar_mode+1
ar_factor = ar_width+1
ar_term = ar_factor+2
ar_default = ar_term+2
.assert ar_default < string_desc_high, error, "Array scratch overlaps scalar table"
rom_gate ar_alloc, arena_alloc_rom, 12
rom_gate ar_full, arena_full_rom, 12

array_finish_rom:
    phx
    jsr ar_resolve
    plx
    rts
ar_resolve:
    ldy array_slot
    lda ar_mode
    and #2
    beq @numeric
    lda #3
    sta ar_width
    lda string_array_low,y
    sta var_pointer
    lda string_array_high,y
    bra @address
@numeric:
    lda var_name1,y
    sta var_integer
    lda #5
    bit var_integer
    bpl :+
    lda #2
:
    sta ar_width
    lda var_array_low,y
    sta var_pointer
    lda var_array_page,y
@address:
    sta var_pointer+1
    beq @absent
    lda ar_mode
    and #1
    jeq ar_index
    lda #23
    bra ar_error
@absent:
    stz ar_default
    lda ar_mode
    and #1
    bne @allocate
    ; An implicit array uses a bound of 10 on each axis.
    ldy array_count
@check:
    dey
    lda array_indices,y
    bne ar_bounds
    dey
    lda array_indices,y
    cmp #11
    bcs ar_bounds
    cpy #0
    bne @check
    inc ar_default
@allocate:
    jsr ar_create
    bcs @done
    lda ar_default
    jne ar_index
    clc
@done:
    rts
ar_bounds:
    lda #9
ar_error:
    sta num_error
    sec
    rts

ar_bound:
    lda ar_default
    beq @explicit
    lda #10
    sta ar_factor
    stz ar_factor+1
    rts
@explicit:
    lda array_indices,x
    sta ar_factor
    lda array_indices+1,x
    sta ar_factor+1
    rts
ar_create:
    lda ar_width
    sta num_value
    stz num_value+1
    ldx #0
@size:
    jsr ar_bound
    jsr ar_scale
    jcs ar_full
    inx
    inx
    cpx array_count
    bne @size
    jsr ar_header
    jcs ar_full
    jsr ar_alloc
    bcs @done
    lda arena_pointer
    sta var_pointer
    lda arena_pointer+1
    sta var_pointer+1
    lda array_count
    sta (var_pointer)
    ldy #1
    lda arena_bottom
    sta (var_pointer),y
    iny
    lda arena_bottom+1
    sta (var_pointer),y
    ldx #0
@write:
    jsr ar_bound
    iny
    lda ar_factor
    sta (var_pointer),y
    iny
    lda ar_factor+1
    sta (var_pointer),y
    inx
    inx
    cpx array_count
    bne @write
    ldy array_slot
    lda ar_width
    cmp #3
    bne @numeric
    lda var_pointer
    sta string_array_low,y
    lda var_pointer+1
    sta string_array_high,y
    clc
    rts
@numeric:
    lda var_pointer
    sta var_array_low,y
    lda var_pointer+1
    sta var_array_page,y
    clc
@done:
    rts

ar_index:
    lda (var_pointer)
    cmp array_count
    jne ar_bounds
    tax
    stz num_value
    stz num_value+1
@axis:
    dex
    dex
    txa
    clc
    adc #3
    tay
    lda (var_pointer),y
    sta ar_factor
    iny
    lda (var_pointer),y
    sta ar_factor+1
    cmp array_indices+1,x
    jcc ar_bounds
    bne :+
    lda ar_factor
    cmp array_indices,x
    jcc ar_bounds
:
    lda num_value
    ora num_value+1
    beq @add
    jsr ar_scale
    jcs ar_bounds
@add:
    clc
    lda num_value
    adc array_indices,x
    sta num_value
    lda num_value+1
    adc array_indices+1,x
    sta num_value+1
    cpx #0
    bne @axis
    lda ar_width
    cmp #2
    bne @general_width
    asl num_value
    rol num_value+1
    jcs ar_bounds
    bra @header
@general_width:
    sta ar_factor
    stz ar_factor+1
    jsr ar_multiply
    jcs ar_bounds
@header:
    jsr ar_header
    jcs ar_bounds
    clc
    lda var_pointer
    adc num_value
    sta var_pointer
    lda var_pointer+1
    adc num_value+1
    sta var_pointer+1
    lda ar_width
    cmp #3
    bne @numeric
    lda var_pointer
    sta string_desc_low+64
    lda var_pointer+1
    sta string_desc_high+64
    ldy #64
    clc
    rts
@numeric:
    ldy array_slot
    lda var_name1,y
    sta var_integer
    clc
    rts
ar_header:
    lda array_count
    clc
    adc #3
    adc num_value
    sta num_value
    lda num_value+1
    adc #0
    sta num_value+1
    rts

; Shift/add with checked 16-bit partial products. Never publish a
; descriptor until the header plus data fits the current BASIC arena.
ar_scale:
    inc ar_factor
    bne ar_multiply
    inc ar_factor+1
ar_multiply:
    lda num_value
    sta ar_term
    lda num_value+1
    sta ar_term+1
    stz num_value
    stz num_value+1
@bit:
    lsr ar_factor+1
    ror ar_factor
    bcc @next
    clc
    lda num_value
    adc ar_term
    sta num_value
    lda num_value+1
    adc ar_term+1
    sta num_value+1
    bcs @overflow
@next:
    lda ar_factor
    ora ar_factor+1
    beq @done
    asl ar_term
    rol ar_term+1
    bcc @bit
@overflow:
    sec
    rts
@done:
    clc
    rts

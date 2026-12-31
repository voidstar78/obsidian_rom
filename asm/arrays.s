; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

var_capacity = 256
; Persistent variable metadata in system RAM bank 0.
scalar_low = $a000
scalar_high = scalar_low + var_capacity
var_array_low = scalar_high + var_capacity
var_name1 = var_array_low + var_capacity
var_name2 = var_name1 + var_capacity
var_array_page = var_name2 + var_capacity
.assert var_array_page+var_capacity <= basic_chars, error, "Variable directory overlaps string metadata"
; The former 64 array descriptor entries now serve as transient workspace.
; Slots 64 and 65 point at a live array element and an assignment target.
array_indices = string_desc_low+66
array_count = native_workspace+$b4
array_axis = native_workspace+$b5
array_item = native_workspace+$b6
array_slot = native_workspace+$b7
array_total = native_workspace+$b8
array_max_dimensions = 16
var_key1 = basic_low_workspace+11
var_key2 = basic_low_workspace+12
var_integer = basic_low_workspace+13

.segment "BASIC_CORE"
; Names have one or two significant characters, with a distinct % type.
; Return a slot in Y and leave X at the next token.
var_name:
    lda basic_line,x
    sec
    sbc #'A'
    cmp #26
    bcc :+
    rts
:
    ora #$20
    sta var_key1
    inx
    stz var_key2
@character:
    lda basic_line,x
    cmp #'0'
    bcc @suffix
    cmp #'9'+1
    bcc @more
    cmp #'A'
    bcc @suffix
    cmp #'Z'+1
    bcs @suffix
@more:
    ; A digit cannot start a BASIC keyword delimiter.
    cmp #'A'
    bcc :+
    ldy value_name_context
    beq :+
    jsr basic_name_boundary
    bcs @lookup
:
    ldy var_key2
    bne @extra
    sta var_key2
@extra:
    inx
    bra @character
@suffix:
    cmp #'$'
    bne @integer_suffix
    ; Extended string names keep the existing 0–63 descriptor indices.
    ldy var_key2
    beq @lookup
    lda #$40
    tsb var_key1
    bra @lookup
@integer_suffix:
    cmp #'%'
    bne @lookup
    inx
    lda #$80
    tsb var_key1
@lookup:
    ldy var_key2
    bne @extended
    lda var_key1
    bmi @extended
    and #$1f
    tay
    clc
    rts
@extended:
    ; The first 64 slots hold disposable hints. YM shadows and editor
    ; state use the rest of the page.
    ; Never trust the cached slot until both name bytes (including type)
    ; match the live directory. SAVE, CLR and spill may change either.
    ::var_hints = $a700
    .assert var_hints >= string_array_high+$40, error, "hint page overlaps strings"
    ::var_hint_count = 64
    open_variable_index
    lda var_key1
    asl
    asl
    asl
    asl
    eor var_key1
    eor var_key2
    ; Fold the high bit instead of dropping the integer type tag.
    bpl :+
    eor #$a5
:
    and #var_hint_count-1
    tay
    lda var_hints,y
    cmp #26
    bcc @miss
    tay
    lda var_name1,y
    cmp var_key1
    bne @miss
    lda var_name2,y
    cmp var_key2
    bne @miss
    close_variable_index
    clc
    rts
@miss:
    close_variable_index
    jmp extension_call_var_lookup

.segment "BANNEX"
var_lookup_rom:
    jsr var_check_reserved_rom
    bcs @bad
    open_variable_index
    ldy #var_capacity-1
    bit var_key1
    bvc @search
    ldy #63
@search:
    lda var_name1,y
    beq @create
    cmp var_key1
    bne @next
    lda var_name2,y
    cmp var_key2
    beq @found
@next:
    dey
    cpy #26
    bcs @search
    ; The fixed index is full. Exchange a movable scalar descriptor
    ; with its arena record. Values and POINTER addresses never move.
    phx
    jsr spill_lookup
    plx
    bcc @found
    close_variable_index
    jmp arena_full_rom
@bad:
    sec
    rts
@create:
    lda #0
    sta var_array_low,y
    lda var_key1
    sta var_name1,y
    lda var_key2
    sta var_name2,y
@found:
    phx
    lda var_key1
    asl
    asl
    asl
    asl
    eor var_key1
    eor var_key2
    ; Fold the high bit instead of dropping the integer type tag.
    bpl :+
    eor #$a5
:
    and #var_hint_count-1
    tax
    tya
    sta var_hints,x
    plx
    close_variable_index
    clc
    rts

.segment "BASIC_CORE"

; Most reads resolve an existing scalar. Allocate through bank 12 only
; on first use, and preserve the index and slot formats used there.
scalar_address_fast:
    open_variable_index
    lda scalar_high,y
    beq @allocate
    sta var_pointer+1
    lda scalar_low,y
    sta var_pointer
    lda var_name1,y
    sta var_integer
    close_variable_index
    clc
    rts
@allocate:
    close_variable_index
    jmp extension_call_scalar_address

; Array allocations start with a dimension count and one bound per axis.
var_reference_ext_rom:
    jsr var_name
    jcs var_bad
    jsr bank4_basic_spaces
    cmp #'('
    beq @array
    jmp scalar_address_fast
@array:
    jsr pin_numeric_slot
    lda #0
    jmp array_dispatch
.segment "BASIC_CORE"
rom_gate array_finish, array_finish_rom, 8
; A bit 0 = DIM, bit 1 = string. Keep the outer name off the scratch
; page until all potentially nested expressions have been evaluated.
array_dispatch:
    pha
    phy
    jsr array_parse_indices_keyword_rom
    ply
    pla
    bcs @bad
    sty array_slot
    sta ar_mode
    and #1
    beq @ready
    jsr extension_call_dim_delimiter
    bne @bad
@ready:
    jmp array_finish
@bad:
    sec
    rts

; Save the partially parsed indices across an expression that may itself
; contain an array reference.
array_parse_indices_keyword_rom:
    stz array_count
@next:
    lda array_count
    cmp #array_max_dimensions*2
    jcs @bounds
    lda num_depth
    cmp #16
    jcs @bounds
    lda basic_line+2,x
    cmp #','
    beq @token
    cmp #')'
    bne @general
@token:
    lda basic_line+1,x
    sec
    sbc #'0'
    cmp #10
    bcc @literal
    sec
    sbc #'A'-'0'
    cmp #26
    bcs @general
    tay
    lda scalar_high,y
    beq @general
    jsr scalar_address_fast
    jcs @invalid
    jsr var_read_ext_rom
    jcs @invalid
    inx
    inx
    bra @validate
@literal:
    sta num_value
    stz num_value+1
    inx
    inx
    bra @save
@general:
    phx
    tsx
    cpx #96
    plx
    bcc @bounds
    ldy array_count
@push:
    cpy #0
    beq @eval
    dey
    lda array_indices,y
    pha
    bra @push
@eval:
    lda array_count
    pha
    jsr extension_call_num_enter_depth
    bcs @restore
    inx
    jsr extension_call_num_expression
    dec num_depth
@restore:
    pla
    sta array_count
    ldy #0
    bcs @drop
@pop:
    cpy array_count
    beq @validate
    pla
    sta array_indices,y
    iny
    bra @pop
@drop:
    cpy array_count
    beq @invalid
    pla
    iny
    bra @drop
@validate:
    lda num_wide
    bne @range
    lda num_value+1
    bmi @range
@save:
    ldy array_count
    lda num_value
    sta array_indices,y
    lda num_value+1
    sta array_indices+1,y
    iny
    iny
    sty array_count
    jsr bank4_basic_spaces
    cmp #','
    jeq @next
    cmp #')'
    bne @invalid
    inx
    clc
    rts
@range:
    lda #error_illegal_quantity
    bra @error
@bounds:
    lda #9
@error:
    sta num_error
@invalid:
    sec
    rts

.segment "BANNEX"
basic_dim_rom:
    jsr dim_one_gate
    bcs @done
    lda basic_line,x
    cmp #','
    bne @end
    inx
    bra basic_dim_rom
@end:
    clc
@done:
    rts

.segment "CODE"
; A comma after the closing parenthesis starts another declaration.
dim_delimiter:
    jsr basic_spaces
    cmp #0
    beq @done
    cmp #','
@done:
    rts

.segment "BASIC_CORE"
basic_dim_one_ext_rom:
    stz num_depth
    jsr bank4_basic_spaces
    jsr string_check_rom
    jcc string_dim
    jsr var_name
    bcs var_bad
    jsr bank4_basic_spaces
    cmp #'('
    beq @array
    jsr dim_scalar_end
    bcs @done
    jmp scalar_address_fast
@array:
    jsr pin_numeric_slot
    lda #1
    jmp array_dispatch
@done:
    rts

; Bare declarations use the same separators as a completed array.
dim_scalar_end:
    jsr extension_call_dim_delimiter
    bne var_bad
    clc
    rts
var_bad:
    sec
    rts

; Numeric values are little-endian internally. Integer slots expose the
; high byte first through the public POINTER interface.
read_expression_variable:
    lda #1
    sta value_name_context
    jsr var_reference_ext_rom
    stz value_name_context
    bcs @done
    jsr var_read_ext_rom
@done:
    rts

var_read_ext_rom:
    ldy #0
    bit var_integer
    bmi @integer
    jmp mb_slot_to_legacy
@integer:
    lda (var_pointer),y
    sta num_value+1
    iny
    lda (var_pointer),y
    sta num_value
    stz num_fraction
    stz num_fraction+1
    clc
    jmp extension_call_wide_narrow

var_write_ext_rom:
    ldy #0
    bit var_integer
    bmi @integer
    jmp mb_legacy_to_slot
@integer:
    lda num_value+1
    sta (var_pointer),y
    iny
    lda num_value
    sta (var_pointer),y
    clc
    rts
.segment "CODE"

.segment "BASIC_CORE"
; Nested subscript and FOR expressions can resolve other variables
; while holding a slot number. Pin before descending. A real array
; pointer always has a nonzero high byte and is already immovable.
pin_numeric_slot:
    lda var_array_page,y
    bne :+
    lda #1
    sta var_array_low,y
:
    rts

.segment "BANNEX"
rom_gate spill_lookup, spill_lookup_rom, 2

.segment "DOS_CORE"
; Bank zero gap after the direct framebuffer cursor and before CONT.
spill_head = $bc78
.assert spill_head >= fb_row_start+3, error, "spill head overlaps cursor"
.assert spill_head+2 <= continue_loops, error, "spill head overlaps CONT"
rom_gate spill_allocate, arena_alloc_rom, 12
spill_lookup_rom:
    ldx #255
    bit var_key1
    bvc @victim
    ldx #63                 ; String descriptors require a low slot.
@victim:
    lda var_name1,x
    and #$40
    ora var_array_page,x
    ora var_array_low,x
    beq @selected
    dex
    cpx #26
    bcs @victim
    sec
    rts
@selected:
    ; Linked records hold next, key1, key2, pointer low, pointer high.
    lda spill_head
    sta a:arena_pointer
    lda spill_head+1
    sta a:arena_pointer+1
@lookup:
    lda a:arena_pointer+1
    beq @new
    ldy #2
    lda (arena_pointer),y
    cmp var_key1
    bne @next
    iny
    lda (arena_pointer),y
    cmp var_key2
    beq @swap
@next:
    ldy #1
    lda (arena_pointer)
    pha
    lda (arena_pointer),y
    sta a:arena_pointer+1
    pla
    sta a:arena_pointer
    bra @lookup
@new:
    phx
    lda num_value
    pha
    lda num_value+1
    pha
    lda #6
    sta num_value
    stz num_value+1
    jsr spill_allocate
    pla
    sta num_value+1
    pla
    sta num_value
    plx
    bcs @done
    lda spill_head
    sta (arena_pointer)
    ldy #1
    lda spill_head+1
    sta (arena_pointer),y
    lda a:arena_pointer
    sta spill_head
    lda a:arena_pointer+1
    sta spill_head+1
@swap:
    ldy #2
    lda var_name1,x
    sta (arena_pointer),y
    iny
    lda var_name2,x
    sta (arena_pointer),y
    lda var_key1
    sta var_name1,x
    lda var_key2
    sta var_name2,x
    iny
    lda (arena_pointer),y
    pha
    lda scalar_low,x
    sta (arena_pointer),y
    pla
    sta scalar_low,x
    iny
    lda (arena_pointer),y
    pha
    lda scalar_high,x
    sta (arena_pointer),y
    pla
    sta scalar_high,x
    txa
    tay
    clc
@done:
    rts

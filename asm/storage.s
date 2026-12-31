; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BANNEX"

basic_memtop = fixed_statement_workspace+$1e
basic_end_cap = $b71e
basic_mem_banks = $b720
arena_bottom = fixed_statement_workspace+$10
arena_top = fixed_statement_workspace+$12
arena_limit = fixed_statement_workspace+$14
string_count = fixed_statement_workspace+$16
string_new_length = fixed_statement_workspace+$17
arena_slot = fixed_statement_workspace+$18
arena_pointer = $c2
string_desc = $c4
string_desc_low = $be00
string_desc_high = $be80

.macro open_string_index
    lda $00
    pha
    stz $00
.endmacro
.macro close_string_index
    pla
    sta $00
.endmacro
string_slot = fixed_statement_workspace+$19

storage_reset_rom:
    open_string_index
    stz spill_head
    stz spill_head+1
    stz fn_head
    stz fn_head+1
    stz fn_busy
    ldy #127
    lda #0
@strings:
    sta string_desc_high,y
    dey
    bpl @strings
    close_string_index
    lda basic_program_end
    clc
    adc #2
    sta arena_bottom
    lda basic_program_end+1
    adc #0
    sta arena_bottom+1
    jmp memtop_apply

; Allocate and clear num_value bytes above the program and return a pointer.
; The real end pointer is committed only after checking the string boundary.
arena_alloc_rom:
    stz arena_retried
@retry:
    lda arena_bottom
    sta arena_pointer
    clc
    adc num_value
    sta arena_limit
    lda arena_bottom+1
    sta arena_pointer+1
    adc num_value+1
    sta arena_limit+1
    bcs @collect
    cmp arena_top+1
    bcc @claim
    bne @collect
    lda arena_limit
    cmp arena_top
    bcc @claim
    bne @collect
@claim:
    lda arena_pointer
    pha
    lda arena_pointer+1
    pha
    ldy #0
@clear:
    lda arena_pointer
    cmp arena_limit
    bne @byte
    lda arena_pointer+1
    cmp arena_limit+1
    beq @done
@byte:
    lda #0
    sta (arena_pointer),y
    inc arena_pointer
    bne @clear
    inc arena_pointer+1
    bra @clear
@done:
    lda arena_limit
    sta arena_bottom
    lda arena_limit+1
    sta arena_bottom+1
    pla
    sta arena_pointer+1
    pla
    sta arena_pointer
    clc
    rts
@collect:
    lda arena_retried
    bne arena_full_rom
    inc arena_retried
    jsr string_collect_rom
    bra @retry
arena_full_rom:
    lda #10
    sta num_error
    sec
    rts

scalar_address_rom:
    sty arena_slot
    open_variable_index
    lda var_name1,y
    sta var_integer
    lda scalar_high,y
    sta var_pointer+1
    close_variable_index
    lda var_pointer+1
    bne @existing
    lda #5
    bit var_integer
    bpl :+
    lda #2
:
    sta num_value
    stz num_value+1
    jsr arena_alloc_rom
    bcs @done
    ldy arena_slot
    open_variable_index
    lda arena_pointer
    sta scalar_low,y
    lda arena_pointer+1
    sta scalar_high,y
    sta var_pointer+1
    close_variable_index
@existing:
    open_variable_index
    lda scalar_low,y
    sta var_pointer
    close_variable_index
    clc
@done:
    rts

; Descriptors expose length, address low, and address high.
string_descriptor_rom:
    open_string_index
    sty string_slot
    lda string_desc_high,y
    bne @existing
    lda #3
    sta num_value
    stz num_value+1
    jsr arena_alloc_rom
    bcs @done
    ldy string_slot
    lda arena_pointer
    sta string_desc_low,y
    lda arena_pointer+1
    sta string_desc_high,y
@existing:
    sta string_desc+1
    lda string_desc_low,y
    sta string_desc
    close_string_index
    clc
    rts
@done:
    close_string_index
    sec
    rts

string_load_descriptor_rom:
    phy
    ldy #0
    lda (string_desc),y
    sta string_count
    iny
    lda (string_desc),y
    sta string_pointer
    iny
    lda (string_desc),y
    sta string_pointer+1
    stz string_payload_bank
    ply
    rts

.segment "BANNEX"
; Reuse a slot's allocation where possible. Only live descriptors are
; visible to BASIC. Reclaim its old allocation when it abuts the free gap.
string_slot_capacity = native_workspace+$ae

string_prepare_rom:
    sta string_new_length
    stz string_retried
@slot:
    jsr string_descriptor_rom
    jcs @done
    jsr string_load_descriptor_rom
    open_variable_index
    cpy #64
    bcc :+
    lda string_count
    bra @capacity
:
    lda basic_chars,y
@capacity:
    sta string_slot_capacity
    close_variable_index
    lda string_new_length
    cmp string_slot_capacity
    bcc @length
    beq @length
    lda arena_top
    sta arena_limit
    lda arena_top+1
    sta arena_limit+1
    lda string_pointer
    cmp arena_top
    bne @reserve
    lda string_pointer+1
    cmp arena_top+1
    bne @reserve
    lda arena_limit
    clc
    adc string_slot_capacity
    sta arena_limit
    bcc @reserve
    inc arena_limit+1
@reserve:
    sec
    lda arena_limit
    sbc string_new_length
    sta arena_limit
    lda arena_limit+1
    sbc #0
    sta arena_limit+1
    bcc @collect
    cmp arena_bottom+1
    bcc @collect
    bne @take
    lda arena_limit
    cmp arena_bottom
    bcc @collect
@take:
    open_variable_index
    lda string_new_length
    cpy #64
    bcs :+
    sta basic_chars,y
:
    close_variable_index
    lda arena_limit
    sta arena_top
    sta string_pointer
    lda arena_limit+1
    sta arena_top+1
    sta string_pointer+1
    ldy #1
    lda string_pointer
    sta (string_desc),y
    iny
    lda string_pointer+1
    sta (string_desc),y
@length:
    ldy #0
    lda string_new_length
    sta (string_desc),y
    clc
@done:
    rts
@collect:
    lda string_retried
    bne @full
    inc string_retried
    jsr string_collect_rom
    ldy string_slot
    jmp @slot
@full:
    jmp arena_full_rom

.segment "BASIC_CORE"
storage_function_keyword_rom:
    lda basic_line,x
    cmp #'P'
    beq @pointer
    cmp #'S'
    bne @miss
    ldy #8
    bra @scan
@pointer:
    ldy #0
@scan:
    phx
@word:
    lda storage_names,y
    cmp basic_line,x
    bne @restore
    inx
    iny
    cmp #'('
    bne @word
    pla
    cpy #8
    bne @strptr
    jsr bank4_basic_spaces
    jsr string_check_rom
    bcc @string
    jsr var_reference_ext_rom
    bcs @invalid
    lda var_pointer
    ldy var_pointer+1
    bra @result
@string:
    jsr string_reference_ext_rom
    bcs @invalid
    jsr keyword_call_string_descriptor
    bcs @invalid
    lda string_desc
    ldy string_desc+1
    bra @result
@strptr:
    jsr bank4_basic_spaces
    jsr string_reference_ext_rom
    bcs @invalid
    jsr keyword_call_string_descriptor
    bcs @invalid
    jsr keyword_call_string_load_descriptor
    lda string_pointer
    ldy string_pointer+1
@result:
    sta num_value
    sty num_value+1
    jsr bank4_basic_spaces
    cmp #')'
    bne @invalid
    inx
    jmp keyword_integer_keyword_rom
@restore:
    plx
@miss:
    lda #0
    sec
    rts
@invalid:
    lda #1
    sec
    rts
storage_names: .byte "POINTER(","STRPTR("

.segment "CODE"
string_concat_buffer = statement_string_buffer
; The SAVE staging page is idle while BASIC evaluates string expressions.
numeric_string_buffer = save_buffer
concat_length = fixed_statement_workspace+$1a
concat_total = fixed_statement_workspace+$1b
hex_length = fixed_statement_workspace+$1c

; Materialize concatenations before allocating the destination, including
; self assignments such as A$="X"+A$.
string_concat:
    jsr basic_spaces
    cmp #'+'
    bne @success
    lda string_first_length
    stz concat_total
    ldy #0
@first:
    cpy string_first_length
    beq @append
    lda (string_source),y
    sta string_concat_buffer,y
    iny
    bra @first
@append:
    sty concat_total
    inx
    jsr string_operand
    bcs @error
    sta concat_length
    clc
    adc concat_total
    bcs @error
    ldy #0
    phx
    ldx concat_total
@copy:
    cpy concat_length
    beq @next
    lda (string_pointer),y
    sta string_concat_buffer,x
    inx
    iny
    bra @copy
@next:
    txa
    tay
    plx
    sty concat_total
    jsr basic_spaces
    cmp #'+'
    beq @append
    lda concat_total
    sta string_first_length
    lda #<string_concat_buffer
    sta string_source
    lda #>string_concat_buffer
    sta string_source+1
    stz string_source_bank
@success:
    clc
    rts
@error:
    sec
    rts

string_numeric:
    pha
    jsr string_numeric_value
    pla
    bcs @done
    jmp string_format_numeric
@done:
    rts

; Enter at the first byte of the five-character function prefix in X.
string_numeric_value:
    jsr num_enter_depth
    bcs @done
    txa
    clc
    adc #5
    tax
    jsr num_expression
    dec num_depth
    bcs @done
    jsr basic_spaces
    cmp #')'
    bne @bad
    inx
    clc
@done:
    rts
@bad:
    sec
    rts

arena_retried = fixed_statement_workspace+$0e
; Reuse the obsolete descriptor slots above scalar 63. These do not
; overlap array_indices, even during an allocation-triggered collection.
gc_saved = string_desc_high+66
gc_end = gc_saved+2
gc_table = gc_end+2
.segment "BANNEX"

; Compact live payloads from high to low. This ordering makes each
; destination greater than or equal to its old address. Copy backward
; and repair a current assignment's source view when it points inside.
gc_record = $c6
gc_source = $c8
gc_bound = fixed_statement_workspace+$02
gc_best = fixed_statement_workspace+$04
gc_index = fixed_statement_workspace+$06
gc_length = fixed_statement_workspace+$07
gc_delta = fixed_statement_workspace+$08
string_retried = fixed_statement_workspace+$0a

string_collect_rom:
    phx
    open_string_index
    ; Use the active ceiling until CLR applies a pending MEMTOP change.
    lda basic_end_cap
    clc
    adc #1
    sta gc_bound
    sta arena_top
    lda basic_end_cap+1
    adc #0
    sta gc_bound+1
    sta arena_top+1
@next:
    stz gc_best
    stz gc_best+1
    lda #$ff
    sta gc_index
    ldx #63
@scan:
    lda string_desc_high,x
    beq @skip
    sta gc_record+1
    lda string_desc_low,x
    sta gc_record
@inspect:
    ldy #0
    lda (gc_record),y
    beq @empty
    pha
    ldy #2
    lda (gc_record),y
    cmp gc_bound+1
    bcc @candidate
    bne @discard
    dey
    lda (gc_record),y
    cmp gc_bound
    bcs @discard
@candidate:
    ldy #2
    lda (gc_record),y
    cmp gc_best+1
    bcc @discard
    bne @keep
    dey
    lda (gc_record),y
    cmp gc_best
    bcc @discard
@keep:
    ldy #1
    lda (gc_record),y
    sta gc_best
    iny
    lda (gc_record),y
    sta gc_best+1
    stx gc_index
    lda gc_record
    sta gc_saved
    lda gc_record+1
    sta gc_saved+1
    pla
    sta gc_length
    bra @skip
@discard:
    pla
    bra @skip
@empty:
    ; The collector selects bank 0 for its descriptor index.
    ldy #variable_index_bank
    sty $00
    stz basic_chars,x
    stz $00
@skip:
    cpx #64
    beq @advance
    dex
    bpl @scan
    ; Visit all arena descriptors, including elements never referenced
    ; since their last assignment. Slot 64 marks an array winner.
    ldx #64
    stx gc_table
@array:
    dec gc_table
    bmi @selected
    ldy gc_table
    lda string_array_high,y
    beq @array
    sta gc_record+1
    lda string_array_low,y
    sta gc_record
    ldy #1
    lda (gc_record),y
    sta gc_end
    iny
    lda (gc_record),y
    sta gc_end+1
    lda (gc_record)
    clc
    adc #3
    bra @step
@element:
    lda (gc_record)
    jne @inspect
@advance:
    lda #3
@step:
    clc
    adc gc_record
    sta gc_record
    bcc :+
    inc gc_record+1
:
    lda gc_record+1
    cmp gc_end+1
    bne @element
    lda gc_record
    cmp gc_end
    bne @element
    bra @array
@selected:
    ldx gc_index
    bmi @done
    lda gc_best
    sta gc_bound
    sta gc_source
    lda gc_best+1
    sta gc_bound+1
    sta gc_source+1
    sec
    lda arena_top
    sbc gc_length
    sta arena_top
    sta arena_pointer
    lda arena_top+1
    sbc #0
    sta arena_top+1
    sta arena_pointer+1
    sec
    lda string_source
    sbc gc_source
    sta gc_delta
    lda string_source+1
    sbc gc_source+1
    bne @move
    lda gc_delta
    cmp gc_length
    bcs @move
    clc
    adc arena_pointer
    sta string_source
    lda arena_pointer+1
    adc #0
    sta string_source+1
@move:
    ldy gc_length
@byte:
    dey
    lda (gc_source),y
    sta (arena_pointer),y
    cpy #0
    bne @byte
    lda gc_saved
    sta gc_record
    lda gc_saved+1
    sta gc_record+1
    iny
    lda arena_pointer
    sta (gc_record),y
    iny
    lda arena_pointer+1
    sta (gc_record),y
    cpx #64
    jeq @next
    ldy #variable_index_bank
    sty $00
    lda gc_length
    sta basic_chars,x
    stz $00
    jmp @next
@done:
    close_string_index
    plx
    rts

.segment "CODE"

; Native applications read the last direct launch command here.
native_command = $0200
native_command_limit = 80
.assert native_command+native_command_limit < rom_read_ram, error, "Command buffer overlaps ROM reader"

; The fixed bridge switches into ROM 0 for frame construction, then
; enters the target bank. Nested calls keep all bank state on the stack.
rom_read_ram = $0251
rom_bridge_ram = $026a
rom_far_ptr = $d2

install_rom_bridge:
    stz native_command
    ldx #rom_read_end-rom_read_inline-1
@reader:
    lda rom_read_inline,x
    sta rom_read_ram,x
    dex
    bpl @reader
    ldx #rom_bridge_end-rom_bridge-1
@copy:
    lda rom_bridge,x
    sta rom_bridge_ram,x
    dex
    bpl @copy
    ldx #far_enter_end-far_enter-1
@public_entry:
    lda far_enter,x
    sta jsrfar_enter_ram,x
    dex
    bpl @public_entry
    ldx #far_leave_end-far_leave-1
@public_exit:
    lda far_leave,x
    sta jsrfar_leave_ram,x
    dex
    bpl @public_exit
    rts

rom_gate storage_reset, storage_reset_rom, 12
rom_gate arena_alloc, arena_alloc_rom, 12
rom_gate arena_full, arena_full_rom, 12
rom_gate scalar_address, scalar_address_rom, 12
rom_gate string_descriptor, string_descriptor_rom, 12
rom_gate string_load_descriptor, string_load_descriptor_rom, 12
rom_gate string_prepare, string_prepare_rom, 12
rom_gate string_collect, string_collect_rom, 12

; Read one inline operand from the caller's bank and return to ROM 0.
rom_read_inline:
    sta $01
    lda (rom_far_ptr),y
    stz $01
    rts
rom_read_end:
.assert rom_read_ram+rom_read_end-rom_read_inline <= edit_charset, error, "ROM reader overlaps charset state"

; No instructions after a ROM-bank write can live in switched ROM.
rom_bridge:
    php
    pha
    sei
    phx
    phy
    lda $01
    pha
    stz $01
    jmp rom_bridge_prepare

rom_bridge_enter:
    pla
    sta $01
    ply
    plx
    pla
    rti

rom_bridge_return:
    php
    pha
    phx
    tsx
    bra rom_bridge_return_bank
    ; cc65 stores the native program's exit status here. Keep it
    ; out of the executable bridge, like the native input bytes.
    .res $0286-rom_bridge_ram-(*-rom_bridge), $ea
rom_bridge_exit_status:
    .byte 0
    .res $0289-rom_bridge_ram-(*-rom_bridge), $ea
    .byte 0
    .res $028d-rom_bridge_ram-(*-rom_bridge), $ea
native_input_state:
    .byte 0
rom_bridge_return_bank:
    lda $0104,x
    sta $01
    ; BIT immediate consumes the mutable device byte without using it.
    ; The saved status is restored by PLP before returning.
    .byte $89
rom_bridge_device:
    .byte 8
    lda $0103,x
    sta $0104,x
    plx
    pla
    plp
    plp
    rts
rom_bridge_end:
.assert rom_bridge_ram+rom_bridge_exit_status-rom_bridge = $0286, error, "Native exit status moved"
.assert rom_bridge_ram+rom_bridge_device-rom_bridge = default_disk_device, error, "Default device moved"
.assert rom_bridge_ram+native_input_state-rom_bridge = $028d, error, "Native input state moved"
.assert rom_bridge_ram+rom_bridge_end-rom_bridge <= basload_call_ram, error, "ROM bridge overlaps BASLOAD"

; With IRQ masked and ROM 0 mapped, expand the saved state into:
; target bank, Y, X, A, P, target PC, fixed return PC, caller bank,
; and the caller PC advanced past its three-byte inline operand.
rom_bridge_prepare:
    cld
    tsx
    .repeat 5
        dex
    .endrepeat
    txs
    ldy #4
@registers:
    lda $0107,x
    sta $0102,x
    inx
    dey
    bne @registers
    tsx
    lda $0106,x
    sta $010a,x
    lda $010b,x
    sta rom_far_ptr
    lda $010c,x
    sta rom_far_ptr+1
    ldy #1
    lda $010a,x
    jsr rom_read_ram
    sta $0106,x
    iny
    lda $010a,x
    jsr rom_read_ram
    sta $0107,x
    iny
    lda $010a,x
    jsr rom_read_ram
    sta $0101,x
    lda #<(rom_bridge_ram+rom_bridge_return-rom_bridge-1)
    sta $0108,x
    lda #>(rom_bridge_ram+rom_bridge_return-rom_bridge-1)
    sta $0109,x
    tya
    clc
    adc rom_far_ptr
    sta $010b,x
    bcc :+
    inc $010c,x
:
    jmp rom_bridge_ram+rom_bridge_enter-rom_bridge

.segment "BANNEX"
bannex_nmi:
    rti
.segment "BANNEX_VECTORS"
    .word bannex_nmi, reset, irq_entry
.segment "CODE"

.segment "BASIC_CORE"
rom_gate string_numeric_keyword, string_numeric_keyword_rom, 12
rom_gate string_format_numeric_ext_rom, string_format_numeric_rom, 12

.segment "BANNEX"
; Match HEX$(, BIN$( or CHR$( and return its format index.
string_numeric_keyword_rom:
    ldy #0
    lda basic_line,x
    cmp #'H'
    beq @match
    ldy #5
    cmp #'B'
    beq @match
    ldy #10
    cmp #'C'
    bne @miss
@match:
    phx
    tya
    pha
@character:
    lda basic_line,x
    cmp numeric_string_names,y
    bne @discard
    inx
    iny
    lda numeric_string_names-1,y
    cmp #'('
    bne @character
    pla
    plx
    clc
    rts
@discard:
    pla
    plx
@miss:
    sec
    rts
numeric_string_names: .byte "HEX$(BIN$(CHR$("


string_format_numeric_rom:
    ldy #0
    cmp #10
    beq @character
    cmp #0
    bne @binary
    lda num_value+1
    beq @hex_low
    jsr hex_octet
@hex_low:
    lda num_value
    jsr hex_octet
    bra @result
@binary:
    lda num_wide
    bne @invalid
    lda num_value+1
    beq @bin_low
    jsr bin_octet
@bin_low:
    lda num_value
    jsr bin_octet
    bra @result
@character:
    lda num_wide
    ora num_value+1
    bne @invalid
    lda num_value
    sta numeric_string_buffer
    iny
@result:
    lda #<numeric_string_buffer
    sta string_pointer
    lda #>numeric_string_buffer
    sta string_pointer+1
    stz string_payload_bank
    tya
    clc
    rts
@invalid:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

bin_octet:
    phx
    ldx #8
@bit:
    asl
    pha
    lda #'0'
    adc #0
    sta numeric_string_buffer,y
    iny
    pla
    dex
    bne @bit
    plx
    rts

hex_octet:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr hex_digit
    pla
    and #15
hex_digit:
    cmp #10
    bcc :+
    adc #6
:
    adc #'0'
    sta numeric_string_buffer,y
    iny
    rts

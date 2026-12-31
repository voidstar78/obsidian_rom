; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"

string_pointer = $ab
string_source = $ad
string_target = console_state+$1e
string_length = console_state+$20
string_store = $a000

; Keep an indexed destination stable when a later expression also
; references a string array (assignment RHS or LINPUT# delimiter).
string_destination_rom:
    stz num_depth
    jsr string_reference_ext_rom
    bcs string_error
    cpy #64
    bne :+
    lda string_desc_low+64
    sta string_desc_low+65
    lda string_desc_high+64
    sta string_desc_high+65
    iny
:
    clc
    rts

basic_string_assign_ext_rom:
    jsr string_destination_rom
    bcs string_error
    phy
    jsr bank4_basic_spaces
    cmp #'='
    bne @failed
    inx
    jsr string_save_operand
    bcs @failed
    jsr extension_call_string_concat
    bcs @failed
    jsr bank4_basic_spaces
    cmp #0
    bne @failed
    ply
    lda string_first_length
    jsr extension_call_string_prepare
    bcs string_error
    lda $00
    pha
    ldy #0
@copy:
    cpy string_first_length
    beq @done
    lda string_source_bank
    sta $00
    lda (string_source),y
    pha
    lda string_payload_bank
    sta $00
    pla
    sta (string_pointer),y
    iny
    bra @copy
@done:
    bra string_restore_bank
@failed:
    ply
string_error:
    sec
    rts

basic_string_name:
    jsr var_name
    bcs string_error
    lda basic_line,x
    cmp #'$'
    bne string_error
    inx
    clc
    rts

basic_string_print_ext_rom:
    stz num_depth
    jsr string_operand_ext_rom
    bcs string_error
    sta string_length
    lda $00
    pha
    lda string_payload_bank
    sta $00
    ldy #0
@character:
    cpy string_length
    beq @done
    lda (string_pointer),y
    jsr extension_call_basic_print_character
    iny
    bra @character
@done:
string_restore_bank:
    pla
    sta $00
    clc
    rts

; GET and GET# replace the variable with a byte or the empty string.
basic_string_get_ext_rom:
    pha
    cmp #0
    beq :+
    lda #1
:
    jsr extension_call_string_prepare
    pla
    bcs @done
    cmp #0
    beq @success
    sta (string_pointer)
@success:
    clc
@done:
    rts

.segment "BASIC_CORE"

.segment "BASIC_CORE"
; In expressions, a radix prefix after a compact operator is not a suffix.
string_expression_check_rom:
    inc value_name_context
    jsr string_check_rom
    stz value_name_context
    rts

; Recognize a string name without changing X or allocating a slot.
string_check_rom:
    phx
    lda basic_line,x
    cmp #'A'
    bcc @numeric
    cmp #'Z'+1
    bcs @numeric
@next:
    inx
    lda basic_line,x
    cmp #'$'
    beq @string
    cmp #'0'
    bcc @numeric
    cmp #'9'+1
    bcc @next
    cmp #'A'
    bcc @numeric
    cmp #'Z'+1
    bcs @numeric
    ldy value_name_context
    beq @next
    jsr decimal_name_boundary
    bcc @next
@numeric:
    plx
    sec
    rts
@string:
    plx
    clc
    rts

.segment "BASIC_CORE"
string_first_length = $b630
string_not_equal = $b632
string_saved_bank = $b633

; Return a bounded string view in pointer, bank, and length A.
string_operand_ext_rom:
    jsr bank4_basic_spaces
    cmp #34
    beq @literal
    cmp #'D'
    bne @time
    lda basic_line+1,x
    cmp #'A'
    bne @functions
    lda basic_line+2,x
    cmp #'$'
    bne @functions
    inx
    inx
    inx
    jmp string_read_date
@time:
    cmp #'T'
    bne @functions
    lda basic_line+1,x
    cmp #'I'
    bne @functions
    lda basic_line+2,x
    cmp #'$'
    bne @functions
    inx
    inx
    inx
    jmp string_read_time
@functions:
    jsr string_str_match
    jcc string_str
    jsr string_numeric_keyword
    jcc extension_call_string_numeric
    jsr string_mid_keyword
    jcc string_mid
    jsr string_edge_keyword
    jcc string_edge
    jsr extension_call_rpt_match
    jcc extension_call_string_repeat
    jsr string_reference_ext_rom
    bcs @error
    jsr extension_call_string_descriptor
    bcs @error
    jsr extension_call_string_load_descriptor
    lda string_count
    clc
    rts
@literal:
    stz string_payload_bank
    inx
    stx string_pointer
    lda #>basic_line
    sta string_pointer+1
    ldy #0
@scan:
    lda basic_line,x
    beq @error
    inx
    cmp #34
    beq @done
    iny
    bra @scan
@done:
    tya
    clc
    rts
@error:
    sec
    rts

string_save_operand:
    jsr string_operand_ext_rom
    bcs @done
    sta string_first_length
    lda string_payload_bank
    sta string_source_bank
    lda string_pointer
    sta string_source
    lda string_pointer+1
    sta string_source+1
@done:
    rts

string_condition_ext_rom:
    jsr string_save_operand
    bcs @bad
    stz string_not_equal
    jsr bank4_basic_spaces
    cmp #'='
    beq @rhs
    cmp #'<'
    bne @bad
    inx
    lda basic_line,x
    cmp #'>'
    bne @bad
    inc string_not_equal
@rhs:
    inx
    jsr string_operand_ext_rom
    bcs @bad
    cmp string_first_length
    bne @different
    lda $00
    sta string_saved_bank
    ldy #0
@compare:
    cpy string_first_length
    beq @restore
    lda string_source_bank
    sta $00
    lda (string_source),y
    pha
    lda string_payload_bank
    sta $00
    pla
    cmp (string_pointer),y
    bne @restore
    iny
    bra @compare
@restore:
    php
    lda string_saved_bank
    sta $00
    plp
    bne @different
    lda #1
    bra @value
@different:
    lda #0
@value:
    eor string_not_equal
    beq @store
    lda #$ff
@store:
    sta num_value
    sta num_value+1
    stz num_fraction
    stz num_fraction+1
    clc
    jmp extension_call_wide_narrow
@bad:
    sec
    rts

.segment "BASIC_CORE"
string_len:
    jsr string_function_operand
    bcs @done
    sta num_value
    stz num_value+1
    stz num_fraction
    stz num_fraction+1
@done:
    rts

; LEN and VAL both require exactly one string operand and a closing paren.
string_function_operand:
    jsr extension_call_num_enter_depth
    bcs @done
    inx
    inx
    inx
    inx
    jsr string_function_join
    dec num_depth
    bcs @done
    pha
    jsr bank4_basic_spaces
    cmp #')'
    bne @invalid
    inx
    pla
    clc
@done:
    rts
@invalid:
    pla
    sec
    rts

string_mid_keyword:
    phx
    ldy #0
@next:
    lda basic_line,x
    cmp mid_word,y
    bne @missing
    inx
    iny
    cpy #5
    bne @next
    pla
    clc
    rts
@missing:
    plx
    sec
    rts
mid_word: .byte "MID$("

string_mid:
    jsr extension_call_num_enter_depth
    bcs @done
    jsr @slice
    dec num_depth
@done:
    rts

@slice:
    jsr string_operand_ext_rom
    bcs @bad
    pha
    lda string_payload_bank
    pha
    lda string_pointer+1
    pha
    lda string_pointer
    pha
    jsr extension_call_video_comma
    bcs @discard_operand
    jsr string_mid_byte
    bcs @discard_operand
    cmp #0
    beq @zero_position
    dec a
    pha
    jsr bank4_basic_spaces
    cmp #','
    bne @remaining
    inx
    jsr string_mid_byte
    bcs @discard_start
    bra @count
@remaining:
    lda #255
@count:
    tay
    jsr bank4_basic_spaces
    cmp #')'
    bne @discard_start
    inx
    pla
    sta string_slice_start
    pla
    sta string_pointer
    pla
    sta string_pointer+1
    pla
    sta string_payload_bank
    pla
    sec
    sbc string_slice_start
    bcc @empty
    cmp #0
    beq @empty
    sta string_slice_length
    clc
    lda string_pointer
    adc string_slice_start
    sta string_pointer
    bcc :+
    inc string_pointer+1
:
    tya
    cmp string_slice_length
    bcc @valid
    lda string_slice_length
@valid:
    clc
    rts
@empty:
    lda #0
    clc
    rts
@zero_position:
    lda #error_illegal_quantity
    sta num_error
    bra @discard_operand
@discard_start:
    pla
@discard_operand:
    pla
    pla
    pla
    pla
@bad:
    sec
    rts

string_edge_keyword:
    phx
    ldy #0
    lda basic_line,x
    cmp #'L'
    beq @scan
    cmp #'R'
    bne @miss
    ldy #7
@scan:
    lda string_edge_names,y
    beq @matched
    cmp basic_line,x
    bne @miss
    inx
    iny
    bra @scan
@matched:
    pla
    cpy #7
    lda #0
    rol a
    clc
    rts
@miss:
    plx
    sec
    rts
string_edge_names: .byte "LEFT$(",0,"RIGHT$(",0

string_edge:
    pha
    jsr extension_call_num_enter_depth
    bcs @exit
    jsr @operand
    dec num_depth
@exit:
    tay
    pla
    tya
    rts
@operand:
    jsr string_operand_ext_rom
    bcs @bad
    pha
    lda string_payload_bank
    pha
    lda string_pointer+1
    pha
    lda string_pointer
    pha
    jsr extension_call_video_comma
    bcs @discard
    jsr string_mid_byte
    bcs @discard
    tay
    jsr bank4_basic_spaces
    cmp #')'
    bne @discard
    inx
    pla
    sta string_pointer
    pla
    sta string_pointer+1
    pla
    sta string_payload_bank
    pla
    phx
    tsx
    pha
    lda $0104,x             ; Direction below saved X and return address.
    beq @left
    pla
    sta string_slice_length
    tya
    cmp string_slice_length
    bcs @whole
    tya
    eor #$ff
    sec
    adc string_slice_length
    clc
    adc string_pointer
    sta string_pointer
    bcc :+
    inc string_pointer+1
:
    tya
    bra @valid
@left:
    pla
    sta string_slice_length
    tya
    cmp string_slice_length
    bcc @valid
@whole:
    lda string_slice_length
@valid:
    plx
    clc
    rts
@discard:
    pla
    pla
    pla
    pla
@bad:
    sec
    rts

string_slice_start = $b638
string_slice_length = $b639

string_mid_byte:
    jsr extension_call_num_expression
    bcs @done
    lda num_value+1
    bne @bad
    lda num_value
    clc
@done:
    rts
@bad:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts

.segment "DOS_CORE"
rom_gate normal_string_check, string_expression_check_rom, 4
rom_gate rpt_quantity, keyword_quantity, 0
string_check_spacing:
    phx
    jsr rpt_match
    plx
    bcs normal_string_check
    rts

; A identifies RPT$, SPC or TAB. Only accept the entire function prefix.
rpt_match:
    ldy #rpt_word-io_names
    jsr io_match
    bcc @repeat
    ldy #spc_word-io_names
    jsr io_match
    bcc @space
    ldy #tab_word-io_names
    jsr io_match
    bcs @done
    lda #2
    rts
@space:
    lda #1
    rts
@repeat:
    lda #0
@done:
    rts

rpt_buffer = save_buffer+$300
string_repeat:
    cmp #0
    bne @spacing
    jsr rpt_byte
    bcs @done
    pha
    jsr file_call_basic_file_comma
    bcs @bad
    jsr rpt_byte
    bcs @bad
    bra @count
@spacing:
    pha
    jsr rpt_byte
    bcs @bad
    tay
    pla
    cmp #2
    tya
    bcc @spaces
    sec
    sbc screen_column
    bcs @spaces
    lda #0
@spaces:
    ldy #32
    phy
@count:
    tay
    jsr file_call_basic_spaces
    cmp #')'
    bne @bad
    inx
    sty string_count
    pla
@fill:
    dey
    cpy #$ff
    beq @view
    sta rpt_buffer,y
    bra @fill
@view:
    stz string_pointer
    lda #>rpt_buffer
    sta string_pointer+1
    stz string_payload_bank
    lda string_count
    clc
@done:
    rts
@bad:
    pla
    sec
    rts

rpt_byte:
    jsr bsave_address
    bcs @done
    lda num_value+1
    ora num_wide
    ora num_fraction
    ora num_fraction+1
    bne @invalid
    lda num_value
    clc
@done:
    rts
@invalid:
    jmp rpt_quantity

.segment "BASIC_CORE"
string_str_match:
    ldy #0
@byte:
    lda basic_line,x
    cmp string_str_word,y
    bne @miss
    inx
    iny
    cpy #5
    bne @byte
    clc
    rts
@miss:
    sty num_digit
    txa
    sec
    sbc num_digit
    tax
    sec
    rts
string_str_word: .byte "STR$("

string_str:
    phx
    stx dp_position
    stz a:md_depth
    jsr dp_sum
    bcs @legacy
    jsr dp_peek
    cmp #')'
    bne @legacy
    pla
    bra @format
@legacy:
    plx
    jsr keyword_call_num_expression
    bcs @error
    jsr bank4_basic_spaces
    cmp #')'
    bne @error
    phx
    jsr mb_from_legacy
    plx
@format:
    inx
    phx
    jsr mb_fout
    ldy #0
@copy:
    lda md_buffer,y
    beq @done
    sta numeric_string_buffer,y
    iny
    bra @copy
@done:
    lda #<numeric_string_buffer
    sta string_pointer
    lda #>numeric_string_buffer
    sta string_pointer+1
    stz string_payload_bank
    tya
    plx
    clc
    rts
@error:
    sec
    rts

.segment "BASIC_CORE"

.segment "BANNEX"
time_string_buffer = $b4e6
time_second_check = time_string_buffer+8
.assert time_second_check < basload_active, error, "RTC string overlaps BASLOAD state"

string_read_date_rom:
    phx
    ldx #0
    lda #$20
    jsr time_write_pair
    ldy #6
    jsr time_read_register
    bcs @missing
    jsr time_write_pair
    ldy #5
    jsr time_read_register
    bcs @missing
    and #$1f
    jsr time_write_pair
    ldy #4
    jsr time_read_register
    bcs @missing
    and #$3f
    jsr time_write_pair
    bra @date
@missing:
    ldx #8
    jsr time_clear_string
@date:
    lda #8
    bra time_return_string

; Read the MCP7940N's BCD registers individually. Recheck seconds to
; avoid combining fields from opposite sides of a minute boundary.
string_read_time_rom:
    phx
@snapshot:
    ldx #4
    ldy #0
    jsr time_read_register
    bcs @unavailable
    and #$7f
    pha
    jsr time_write_pair
    ldx #2
    ldy #1
    jsr time_read_register
    bcs @discard
    and #$7f
    jsr time_write_pair
    ldy #2
    jsr time_read_register
    bcs @discard
    bit #$40
    beq @hours_24
    ; Convert a 12-hour BCD hour and PM flag to 24-hour BCD.
    tax
    and #$20
    beq @morning
    txa
    and #$1f
    cmp #$12
    bne @add_pm
    bra @write_hours
@add_pm:
    sed
    clc
    adc #$12
    cld
    bra @write_hours
@morning:
    txa
    and #$1f
    cmp #$12
    bne @write_hours
    lda #0
    bra @write_hours
@hours_24:
    and #$3f
@write_hours:
    ldx #0
    jsr time_write_pair
    ldy #0
    jsr time_read_register
    bcs @discard
    and #$7f
    sta time_second_check
    pla
    cmp time_second_check
    bne @snapshot
    bra @return
@discard:
    pla
@unavailable:
    ldx #6
    jsr time_clear_string
@return:
    lda #6
time_return_string:
    ldx #<time_string_buffer
    stx string_pointer
    ldx #>time_string_buffer
    stx string_pointer+1
    stz string_payload_bank
    plx
    clc
    rts

time_read_register:
    phx
    lda #$de
    jsr system_i2c_read_rom
    plx
    rts

time_clear_string:
    lda #'0'
@zero:
    dex
    sta time_string_buffer,x
    bne @zero
    rts

time_write_pair:
    pha
    lsr
    lsr
    lsr
    lsr
    ora #'0'
    sta time_string_buffer,x
    inx
    pla
    and #15
    ora #'0'
    sta time_string_buffer,x
    inx
    rts

.segment "CLOCK_GET_JUMP"
    jmp clock_get

.segment "ENTROPY_JUMP"
    jmp entropy_get

.segment "BANNEX"
clock_get_rom:
    php
    sei
    cld
@read:
    ldy #0
    jsr time_read_register
    bcs @missing
    and #$7f
    pha
    jsr rtc_binary
    sta $07
    ldx #5
@field:
    ldy rtc_field,x
    jsr time_read_register
    bcs @discard
    cpx #3
    bne @binary
    bit #$40
    beq @binary
    pha
    and #$1f
    jsr rtc_binary
    cmp #12
    bne :+
    lda #0
:
    tay
    pla
    and #$20
    beq @am
    tya
    clc
    adc #12
    bra @store
@am:
    tya
    bra @store
@binary:
    and rtc_mask,x
    jsr rtc_binary
    cpx #0
    bne @store
    clc
    adc #100
@store:
    ldy rtc_target,x
    sta $02,y
    dex
    bpl @field
    ldy #0
    jsr time_read_register
    bcs @discard
    and #$7f
    tay
    pla
    sta $08
    cpy $08
    bne @read
    stz $08
    plp
    rts
@discard:
    pla
@missing:
    ldx #7
@zero:
    stz $02,x
    dex
    bpl @zero
    plp
    rts

; RTC field indexes, masks and corresponding offsets in r0–r3.
rtc_field:  .byte 6,5,4,2,1,3
rtc_mask:   .byte $ff,$1f,$3f,$3f,$7f,$07
rtc_target: .byte 0,1,2,3,4,7

rtc_binary:
    pha
    lsr
    lsr
    lsr
    lsr
    sta $08
    asl
    asl
    adc $08
    asl
    sta $08
    pla
    and #15
    adc $08
    rts

; Mix live timer high bytes and jiffies with a changing software seed.
; This is for program PRNG seeds, with no cryptographic guarantee.
.segment "LIST_UI"
; Cold startup clears this system RAM page before handing off to a cart.
entropy_seed = dos_workspace+$1f
.assert entropy_seed >= dos_workspace+$10, error, "Entropy seed overlaps FAT state"
.assert entropy_seed < dir_lfn_name, error, "Entropy seed overlaps directory name"
entropy_get_rom:
    php
    sei
    open_variable_index
    inc entropy_seed
    lda entropy_seed
    eor $9f05
    eor basic_jiffy
    ror
    eor basic_jiffy_high
    tax
    eor $9f09
    rol
    eor basic_jiffy+1
    tay
    eor $9f05
    eor entropy_seed
    ; Stack holds result X/A, caller bank, then entry P. Reuse the
    ; bank slot for P after restoring the caller's mapping.
    pha
    phx
    tsx
    lda $0103,x
    sta $00
    lda $0104,x
    sta $0103,x
    plx
    pla
    plp
    plp
    rts

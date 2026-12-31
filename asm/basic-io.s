; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "DOS_CORE"
rom_gate io_read_reg, single_read_rom, 12
rom_gate io_write_reg, system_i2c_write_rom, 12
rom_gate io_expression, num_expression, 0
rom_gate io_enter, num_enter_depth, 0
rom_gate io_byte_result, basic_unsigned_byte_ext_rom, 4

; Match without consuming input on a miss. Y indexes the name table.
io_match:
    phx
@next:
    lda io_names,y
    beq @hit
    cmp basic_line,x
    bne @miss
    inx
    iny
    bra @next
@miss:
    plx
    sec
    rts
@hit:
    pla
    clc
    rts

io_byte:
    jsr io_expression
    bcs @end
    lda num_value+1
    ora num_wide
    ora num_fraction
    ora num_fraction+1
    bne @bad
    lda num_value
    clc
@end:
    rts
@bad:
    sec
    rts

io_next_byte:
    jsr file_call_basic_file_comma
    bcc io_byte
    rts

peek_i2c_rom:
    ldy #0
    jsr io_match
    bcs @bad
    jsr io_enter
    bcs @bad
    jsr io_byte
    bcs @leave
    cmp #128
    bcs @leave
    pha
    jsr io_next_byte
    bcs @drop
    pha
    jsr file_call_basic_spaces
    cmp #')'
    bne @drop2
    inx
    dec num_depth
    stx video_parse_offset
    ply
    plx
    jsr io_read_reg
    ldx video_parse_offset
    bcs io_absent
    jmp io_byte_result
@drop2:
    pla
@drop:
    pla
@leave:
    dec num_depth
@bad:
    sec
    rts

poke_i2c_rom:
    stz num_depth
    jsr io_byte
    bcs @bad
    cmp #128
    bcs @bad
    pha
    jsr io_next_byte
    bcs @drop
    pha
    jsr io_next_byte
    bcs @drop2
    pha
    jsr file_call_video_end
    pla
    ply
    plx
    bcs @bad
    jsr io_write_reg
    bcs io_absent
    rts
@drop2:
    pla
@drop:
    pla
@bad:
    sec
    rts

io_absent:
    lda #14
    sta num_error
    sec
    rts
io_names:
    .asciiz "I2CPEEK("
io_poke_word: .asciiz "I2CPOKE"
io_bload: .asciiz "BLOAD"
io_bverify: .asciiz "BVERIFY"
io_bvload: .asciiz "BVLOAD"
io_verify: .asciiz "VERIFY"
io_vload: .asciiz "VLOAD"
io_on: .asciiz "ON"
io_go: .asciiz "GOTO"
io_sub: .asciiz "GOSUB"
io_wait: .asciiz "WAIT"
io_binary: .asciiz "BINPUT#"
io_linput: .asciiz "LINPUT"
rpt_word: .asciiz "RPT$("
spc_word: .asciiz "SPC("
tab_word: .asciiz "TAB("

io_cmd: .asciiz "CMD"
io_exec: .asciiz "EXEC"
io_new: .asciiz "NEW"
io_list: .asciiz "LIST"
io_lst: .asciiz "LST"
io_map: .asciiz "KEYMAP"
io_off: .asciiz "POWEROFF"
io_mon: .asciiz "MON"
rom_gate basic_monitor, monitor_rom, 3

; A zero result means no keyword matched. Otherwise return handler carry.
extra_statement_rom:
    lda basic_line,x
    cmp #'M'
    bne :+
    ldy #io_mon-io_names
    jsr io_match
    jcs @miss
    jsr file_call_video_end
    jcs @result
    jsr basic_monitor
    clc
    jmp @result
:
    cmp #'K'
    bne :+
    ldy #io_map-io_names
    jsr io_match
    jcs @miss
    jsr do_keymap
    jmp @result
:
    cmp #'P'
    bne :+
    ldy #io_off-io_names
    jsr io_match
    jcs @miss
    jsr do_poweroff
    jmp @result
:
    cmp #'C'
    bne :+
    ldy #io_cmd-io_names
    jsr io_match
    bcs @miss
    jsr do_cmd
    jmp @result
:
    cmp #'E'
    bne :+
    ldy #io_exec-io_names
    jsr io_match
    bcs @miss
    jsr do_exec
    jmp @result
:
    cmp #'N'
    bne :+
    ldy #io_new-io_names
    jsr io_match
    bcs @miss
    jsr io_end
    bcs @miss_new
    jsr io_new_program
    clc
@miss_new:
    jmp @result
:
    cmp #'I'
    beq @i
    cmp #'B'
    beq @b
    cmp #'V'
    beq @v
    cmp #'O'
    beq @on
    cmp #'W'
    beq @wait
    cmp #'L'
    bne @miss
    ldy #io_list-io_names
    jsr io_match
    bcs :+
    jsr basic_list_overlay
    jmp @result
:
    ldy #io_lst-io_names
    jsr io_match
    bcs :+
    jsr basic_lst
    jmp @result
:
    ldy #io_linput-io_names
    jsr io_match
    bcs @miss
    jsr line_input
    jmp @result
@miss:
    lda #0
    rts
@i:
    ldy #io_poke_word-io_names
    jsr io_match
    bcs @miss
    jsr poke_i2c_rom
    bra @result
@on:
    ldy #io_on-io_names
    jsr io_match
    bcs @miss
    jsr io_branch
    bra @result
@wait:
    ldy #io_wait-io_names
    jsr io_match
    bcs @miss
    jsr io_wait_rom
    bra @result
@b:
    ldy #io_binary-io_names
    jsr io_match
    bcs :+
    jsr block_input
    bra @result
:
    ldy #io_bload-io_names
    jsr io_match
    bcc @load
    ldy #io_bverify-io_names
    jsr io_match
    bcc @verify
    ldy #io_bvload-io_names
    jsr io_match
    jcs @miss
    lda #2
    bra @transfer
@v:
    ldy #io_verify-io_names
    jsr io_match
    bcs :+
    jsr verify_program
    bra @result
:
    ldy #io_vload-io_names
    jsr io_match
    jcs @miss
    lda #3
    bra @transfer
@verify:
    jsr verify_binary_program
    bra @result
@load:
    lda #0
@transfer:
    jsr io_load
@result:
    lda #1
    rts

.segment "DOS_TAIL"
rom_gate io_kernal_load, binary_transfer, 12
rom_gate io_filename, disk_filename, 8
rom_gate io_gosub, basic_gosub, 0
rom_gate io_jump, basic_jump_number, 0
rom_gate io_bank_read, bank_read_rom, 12
rom_gate io_break, keyboard_break_check, 0
.segment "DOS_CORE"
io_mode = $b669
io_load_prg = 4
io_load_addressed:
    lda #io_load_prg
io_load:
    sta io_mode
    jsr file_call_basic_spaces
    cmp #'0'
    bcc @name
    cmp #'9'+1
    jcc line_type
    cmp #'A'
    bcc @name
    cmp #'Z'+1
    bcs @name
    jsr file_call_string_check
    jcs line_type
@name:
    jsr io_filename
    jcs line_bad
    lda bsave_length
    bne :+
    lda #'*'
    sta bsave_name
    inc bsave_length
:
    lda io_mode
    cmp #io_load_prg
    bne @parse_device
    ldx basic_file_sa
    lda #8
    bra @device_ready
@parse_device:
    jsr io_load_byte
    jcs line_bad
@device_ready:
    pha
    jsr io_load_byte
    jcs @drop
    sta bsave_bank
    lda io_mode
    cmp #io_load_prg
    bne @address
    jsr file_call_basic_spaces
    cmp #','
    jne @secondary
@address:
    jsr file_call_basic_file_comma
    jcs @drop
    jsr line_number
    jcs @drop
    lda num_wide
    jne @range
    jsr file_call_video_end
    jcs @drop
    pla
    cmp #8
    bne @device
    jsr io_load_setname
    ldy #2                  ; raw BLOAD/BVLOAD
    lda io_mode
    cmp #3
    bcc :+
    ldy #0                  ; VLOAD and addressed LOAD skip the PRG header
:
    lda #1
    ldx #8
    jsr file_call_kernal_setlfs
    lda bsave_bank
    sta disk_transfer_bank
    lda io_mode
    and #3                  ; Both CPU LOAD modes use KERNAL operation 0.
    beq @call
    lda bsave_bank
    and #1
    ora #2
@call:
    ldx num_value
    ldy num_value+1
    jsr io_kernal_load
    bcs @failed
    stx sys_x
    sty sys_y
    lda io_mode
    and #3
    bne @done
    lda disk_transfer_bank
    sta basic_ram_bank
    sta basic_bank_register
@done:
    clc
    jmp basic_transfer_end
@failed:
    cmp #4
    bne @bounds
    lda #$42
    sta basic_io_status
    lda #15
    jmp line_input_error
@device:
    cmp #0
    beq @illegal
    lda #$80
    sta basic_io_status
    jmp io_absent
@illegal:
    stz basic_io_status
    lda #25
    jmp line_input_error
@secondary:
    jsr file_call_video_end
    bcs @drop
    pla
    jsr io_load_setname
    lda bsave_bank
    cmp #2
    bcc :+
    lda #2                   ; As on R49, all higher secondary values are raw.
:
    jsr load_program_secondary
    jmp load_basic_status
@range:
    pla
@bounds:
    lda #error_illegal_quantity
    jmp line_input_error
@drop:
    pla
    sec
    rts
io_load_setname:
    lda bsave_length
    ldx #<bsave_name
    ldy #>bsave_name
    jmp file_call_kernal_setnam
io_load_byte:
    jsr file_call_basic_file_comma
    bcc :+
    rts
:
    jmp line_byte

; BASIC uses its extended name matching and VRAM wrap policy. Native
; callers share the open-reader transaction with their usual LOAD policy.
.segment "BANNEX"
rom_gate binary_load_shared, load_with_reader_rom, 11
basic_binary_read = 19
binary_transfer:
    sta load_operation
    lda file_operation
    pha
    lda #basic_binary_read
    sta file_operation
    lda load_operation
    jsr binary_load_shared
    sta bsave_bank
    pla
    sta file_operation
    lda bsave_bank
    rts

.segment "LIST_UI"
rom_gate binary_kernal_load, kernal_load, 0
rom_gate load_swap_reader, stream_swap_rom, 12
rom_gate load_reload_reader, stream_reload_rom, 12

; Park the sole ordinary reader while LOAD borrows the shared sector cache.
; Restore its cursor and the LOAD result, including carry and its endpoint.
load_with_reader_rom:
    pha
    lda stream_lfn
    beq @unshared
    lda parked_lfn
    bne @busy
    phx
    jsr load_swap_reader
    plx
    pla
    jsr binary_kernal_load
    php
    pha
    phx
    phy
    jsr load_swap_reader
    jsr load_reload_reader
    ply
    plx
    bcs @refill_error
    pla
    plp
    rts
@refill_error:
    pla
    plp
    bra @io_error
@busy:
    pla
@io_error:
    lda #2
    sec
    rts
@unshared:
    pla
    jmp binary_kernal_load

.segment "DOS_CORE"

; Reuse the ordinary GOTO/GOSUB paths with a temporary terminator.
io_branch:
    ; A compact selector may touch GOTO or GOSUB, as in ONXGOTO10.
    inc if_expression
    jsr io_byte
    stz if_expression
    bcs @bad
    sta io_mode
    jsr file_call_basic_spaces
    ldy #io_go-io_names
    jsr io_match
    bcc @goto
    ldy #io_sub-io_names
    jsr io_match
    bcs @bad
    lda #1
    bra @save
@goto:
    lda #0
@save:
    sta bsave_bank
@next:
    jsr file_call_basic_spaces
    stx video_parse_offset
    jsr file_call_basic_read_number
    bcs @bad
    jsr file_call_basic_spaces
    dec io_mode
    beq @select
    cmp #0
    beq @none
    cmp #','
    bne @bad
    inx
    bra @next
@select:
    phx
    pha
    stz basic_line,x
    ldx video_parse_offset
    lda bsave_bank
    beq @jump
    jsr io_gosub
    bra @restore
@jump:
    jsr io_jump
@restore:
    pla
    plx
    sta basic_line,x
    rts
@none:
    clc
    rts
@bad:
    sec
    rts

io_wait_rom:
    jsr bsave_address
    bcs @bad
    lda num_wide
    ora num_fraction
    ora num_fraction+1
    bne @bad
    lda num_value
    sta bsave_start
    lda num_value+1
    sta bsave_start+1
    jsr io_next_byte
    bcs @bad
    sta bsave_bank
    stz io_mode
    jsr file_call_basic_spaces
    cmp #0
    beq @poll
    jsr io_next_byte
    bcs @bad
    sta io_mode
    jsr file_call_video_end
    bcs @bad
@poll:
    lda bsave_start
    sta basic_memory_pointer
    lda bsave_start+1
    sta basic_memory_pointer+1
    jsr io_bank_read
    eor io_mode
    and bsave_bank
    bne @done
    jsr io_break
    bcc @poll
    lda #6
    sta num_error
@bad:
    sec
    rts
@done:
    clc
    rts

.segment "DOS_CORE"
rom_gate line_console_read, input_read_unprompted, 4
rom_gate line_destination, string_destination_rom, 4

; LINPUT and LINPUT# both accept a string variable or indexed element.
; Distinguish a numeric destination from a missing or malformed one.
line_target:
    jsr file_call_basic_spaces
    cmp #'A'
    bcc line_bad
    cmp #'Z'+1
    bcs line_bad
    stz num_depth
    jsr file_call_string_check
    bcs line_type
    jmp line_destination
line_type:
    lda #error_map_type
line_input_error:
    sta num_error
line_bad:
    sec
    rts

; Read from the editor in either direct or numbered mode. An empty
; editor line denotes a space. A preceding PRINT already occupies it.
line_input:
    lda basic_line,x
    cmp #'#'
    beq line_input_file
    jsr line_target
    bcs line_bad
    phy
    stx input_source_index
    lda screen_column
    pha
    jsr line_console_read
    pla
    ldy ch_end
    bne @store
    cmp #0
    bne @store
    lda #' '
    sta input_field_buffer
    iny
@store:
    sty input_field_length
    stz input_field_start
    ply
    jsr file_call_input_store_string
    bcs line_bad
    ldx input_source_index
    jmp file_call_video_end

; Evaluate byte arguments once. Fractional arguments use the integer part.
line_number:
    jsr file_call_basic_spaces
    cmp #34
    beq line_type
    jsr file_call_string_check
    bcc line_type
    stz num_depth
    jmp io_expression
line_byte:
    jsr line_number
    bcs line_bad
    lda num_value+1
    ora num_wide
    beq @byte
    lda #error_illegal_quantity
    bra line_input_error
@byte:
    lda num_value
    clc
    rts

; Reuse statement scratch. Both forms protect the destination across
; argument evaluation and use the same binary-safe channel cursor.
block_input:
    lda #1
    bra file_string_input
line_input_file:
    inx
    lda #0
file_string_input:
    sta io_mode
    jsr line_byte
    bcs line_bad
    sta basic_file_lfn
    jsr file_call_basic_file_comma
    bcs line_bad
    jsr line_target
    bcs line_bad
    phy
    jsr file_call_basic_spaces
    cmp #0
    beq @default
    cmp #','
    jne @drop
    inx
    jsr line_byte
    jcs @drop
    sta basic_input_flags
    jsr file_call_video_end
    bcs @drop
    bra @select
@default:
    lda io_mode
    jne @drop
    lda #13
    sta basic_input_flags
@select:
    jsr channel_select
    bcc @start
    lda #error_unopened
    sta num_error
    bra @drop
@start:
    lda io_mode
    beq @begin
    lda basic_input_flags
    bne @begin
    lda #error_illegal_quantity
    bra @error
@begin:
    stz input_field_length
@read:
    jsr file_call_directory_chrin
    bcs @failed
    ldx dir_status
    stx basic_io_status
    ; A read beyond EOF has no payload. A real final byte, including
    ; NUL, belongs to this line unless it is the delimiter.
    cpx #$42
    beq @finish
    ldy io_mode
    bne @save
    cmp basic_input_flags
    beq @finish
@save:
    ldy input_field_length
    sta input_field_buffer,y
    inc input_field_length
    cpx #$40
    beq @finish
    lda io_mode
    beq @line
    lda input_field_length
    cmp basic_input_flags
    bne @read
    bra @finish
@line:
    cpy #254
    bcc @read
    lda #ch_too_long
    bra @error
@finish:
    stz input_field_start
    ply
    jsr file_call_input_store_string
    php
    jsr channel_clear
    plp
    rts
@failed:
    lda #ch_bad_data
@error:
    sta num_error
    jsr channel_clear
@drop:
    ply
    sec
    rts

.segment "DIRECT_EXTRA"
rom_gate cmd_ready, cmd_ready_rom, 2
rom_gate cmd_print, cmd_print_rom, 2
rom_gate exec_line, exec_line_rom, 2

.segment "DOS_CORE"
rom_gate io_new_program, remember_new, 0
rom_gate io_end, basic_end, 0
cmd_active = spill_head+2
exec_active = cmd_active+1
exec_ptr = exec_active+1
exec_bank = exec_ptr+2
.assert exec_bank < continue_loops, error, "EXEC overlaps CONT"
error_unopened = 17

; Route interpreter output only. Keep keyboard editing on the screen.
do_cmd:
    jsr file_call_basic_file_byte
    bcs @bad
    cmp seq_lfn
    bne @missing
    cmp #0
    beq @missing
    jsr file_call_basic_spaces
    cmp #0
    beq @start
    jsr file_call_basic_file_comma
    bcs @bad
@start:
    lda #$c0
    sta cmd_active
    bra cmd_print_rom
@missing:
    lda #error_unopened
    sta num_error
@bad:
    sec
    rts

cmd_enable:
    lda cmd_active
    sta seq_emitting
    rts
cmd_print_rom:
    jsr cmd_enable
    jsr file_call_basic_print
    stz seq_emitting
    bcs @done
    lda cmd_active
    beq @done
    lda seq_error
    cmp #1
@done:
    rts

rom_gate ready_text_position, console_position, 0

cmd_ready_rom:
    jsr cmd_enable
    ldx #0
    bit cmd_active
    bmi :+
    lda screen_column
    beq @same_row
    bit screen_mode
    bmi :+
    jsr ready_blank_row
    bcs :+
@same_row:
    inx
:
    lda cmd_prompt,x
    beq @end
    jsr file_call_console_putc
    inx
    bra :-
@end:
    stz seq_emitting
    rts
cmd_prompt: .byte 13,"READY.",13,0

; An application can position the cursor above a prepared command line.
; Use the current row for READY when it is blank, even after a cursor-up
; that kept a nonzero column. Leave mid-line output on its original row.
ready_blank_row:
    pha
    stz screen_column
    jsr ready_text_position
    ldy screen_width
@scan:
    lda $9f23
    cmp #' '
    bne @occupied
    lda $9f23                ; Skip the color cell.
    dey
    bne @scan
    pla
    clc
    rts
@occupied:
    pla
    sta screen_column
    sec
    rts

; Commit the source only after both expressions parse. The editor is
; entered between direct commands, never during RUN or INPUT.
do_exec:
    jsr bsave_address
    bcs @bad
    lda num_wide
    ora num_fraction
    ora num_fraction+1
    bne @bad
    lda num_value
    sta exec_ptr
    lda num_value+1
    sta exec_ptr+1
    lda basic_ram_bank
    sta exec_bank
    jsr file_call_basic_spaces
    cmp #0
    beq @start
    jsr io_next_byte
    bcs @bad
    sta exec_bank
    jsr file_call_video_end
    bcs @bad
@start:
    lda #1
    sta exec_active
    clc
    rts
@bad:
    sec
    rts

exec_line_rom:
    lda exec_active
    beq @keyboard
    jsr io_break
    bcc :+
    stz exec_active
    sec
    rts
:
    stz editor_edited_row
    ldx #0
@next:
    lda exec_ptr
    sta z:bsave_source
    lda exec_ptr+1
    sta z:bsave_source+1
    cmp #$9f
    bcc @fetch
    beq @eof
    cmp #$c0
    bcs @eof
    lda exec_bank
    sta $00
@fetch:
    lda (bsave_source)
    stz $00
    cmp #0
    beq @eof
    inc exec_ptr
    bne @char
    inc exec_ptr+1
    ldy exec_ptr+1
    cpy #$c0
    bne @char
    ldy #$a0
    sty exec_ptr+1
    inc exec_bank
@char:
    cmp #13
    beq @finish
    cmp #10
    beq @finish
    cpx #255
    bcs @eof
    sta basic_line,x
    jsr file_call_console_putc
    inx
    bra @next
@eof:
    stz exec_active
    cpx #0
    beq @keyboard
@finish:
    stz basic_line,x
    jsr file_call_console_end_statement
    clc
    rts
@keyboard:
    sec
    rts

; R49 file lookup. A selects LA or encoded SA. The table contains
; active channels only. Preserve caller RAM bank and Y on failure.
.segment "DIRECT_EXTRA"
rom_gate lookup_la, lookup_la_rom, 11
rom_gate lookup_sa, lookup_sa_rom, 11
.segment "BASIC_CORE"
rom_gate basic_lookup_la, lookup_la_rom, 11
rom_gate basic_lookup_sa, lookup_sa_rom, 11

.segment "LIST_UI"
lookup_key = native_workspace+$ce
lookup_field = lookup_key+1
seq_secondary = native_workspace+$d3
console_secondary = $acf6
.assert console_secondary+console_channel_count <= fn_saved_line, error, "Lookup overlaps FN"
lookup_la_rom:
    ldx #0
    bra lookup_start
lookup_sa_rom:
    ldx #1
lookup_start:
    phy
    ldy $00
    phy
    stz $00
    sta lookup_key
    stx lookup_field
    jsr lookup_scan
    bcs @miss
    ; Bank and original Y lie below the result. Reuse their stack slots.
    phx
    pha
    tsx
    lda $0103,x
    sta $00
    lda $0101,x
    sta $0103,x
    lda $0102,x
    sta $0104,x
    inx
    inx
    txs
    pla
    plx
    rts
@miss:
    plx
    stx $00
    ply
    ldx #$ff
    rts

lookup_scan:
    lda browse_lfn
    ldy browse_secondary
    jsr lookup_match
    bcc @found
    lda dir_open_file
    ldy position_secondary
    jsr lookup_match
    bcc @found
    lda parked_lfn
    ldy parked_secondary
    jsr lookup_match
    bcc @found
    lda seq_lfn
    ldy seq_secondary
    jsr lookup_match
    bcc @found
    lda fat_cmd_lfn
    ldy #15
    jsr lookup_match
    bcc @found
    ldx #console_channel_count-1
@loop:
    lda console_channels,x
    ldy console_secondary,x
    jsr lookup_match
    bcc @console
    dex
    bpl @loop
    lda lookup_key
    sec
@found:
    ldx #8
    rts
@console:
    pha
    lda console_devices,x
    tax
    pla
    rts

lookup_match:
    cmp #1
    bcc @fail
    pha
    tya
    ora #$60
    tay
    lda lookup_field
    beq @logical
    pla
    cpy lookup_key
    bra @compare
@logical:
    pla
    cmp lookup_key
@compare:
    bne @fail
    clc
    rts
@fail:
    sec
    rts

.segment "DOS_CORE"
rom_gate map_expression, string_function_join_rom, 12
rom_gate map_apply, keymap_rom, 8
do_keymap:
    jsr map_expression
    bcs @type
    cmp #1
    bcc @bad
    cmp #map_size
    bcs @bad
    jsr file_call_video_end
    bcs @done
    ldy #0
    ldx string_payload_bank
@copy:
    stx $00
    lda (string_pointer),y
    stz $00
    cmp #0
    beq @bad
    sta bsave_name,y
    iny
    cpy string_first_length
    bne @copy
    lda #0
    sta bsave_name,y
    ldx #<bsave_name
    ldy #>bsave_name
    clc
    jsr map_apply
    bcc @done
@bad:
    lda #error_illegal_quantity
    bra @error
@type:
    lda #error_map_type
@error:
    sta num_error
    sec
@done:
    rts

do_poweroff:
    jsr file_call_video_end
    bcs @done
    ldx #$42
    ldy #1
    lda #0
    jsr io_write_reg
    jcs io_absent
@done:
    rts

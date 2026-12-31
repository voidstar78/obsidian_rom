; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; The console table lives outside BASIC LoRAM and stores only LFNs.
console_channels = $b4b0
console_channel_count = 10
console_devices = console_channels+console_channel_count
console_input_length = console_devices+console_channel_count
console_input_pos = console_input_length+1
console_input_buffer = statement_string_buffer
console_input_capacity = 80

.segment "CODE"
rom_gate console_close_gate, console_close_rom, 12
.segment "CODE"
rom_gate console_chkout_gate, console_chkout_rom, 12

.segment "CODE"
rom_gate console_chkin_gate, console_chkin_rom, 12
rom_gate console_chrin_gate, console_chrin_rom, 12

.segment "BANNEX"
rom_gate console_disk_chkin, directory_chkin, 0
rom_gate console_disk_chrin, directory_chrin, 0
rom_gate console_key_get, editor_fetch_line, 8
rom_gate console_key_echo, kernal_chrout, 0
rom_gate console_disk_open, directory_open, 0
rom_gate console_disk_close, directory_close, 0
rom_gate console_disk_clear, directory_clrchn, 0

console_channels_clear:
    stz device8_bus_state
    stz console_input_length
    lda #0
    ldy #console_channel_count-1
@next:
    sta console_channels,y
    dey
    bpl @next
    rts

kernal_clall_rom:
    jsr console_channels_clear
    stz command_length
    stz command_reply
    stz fat_cmd_lfn
    stz dir_open_file
    stz stream_lfn
    stz parked_lfn
    stz browse_lfn
    jmp console_disk_clear

console_open_rom:
    lda load_logical_file
    beq @disk
    jsr console_channel_find
    bcc @duplicate
    ldx load_device
    cpx #3
    beq @console
    cpx #0
    bne @disk
@console:
    cmp dir_open_file
    beq @duplicate
    cmp parked_lfn
    beq @duplicate
    cmp browse_lfn
    beq @duplicate
    cmp fat_cmd_lfn
    beq @duplicate
    cmp seq_lfn
    beq @duplicate
    ldy #console_channel_count-1
@slot:
    ldx console_channels,y
    beq @save
    dey
    bpl @slot
    lda #1
    sec
    rts
@save:
    sta console_channels,y
    lda load_device
    sta console_devices,y
    lda load_secondary
    sta console_secondary,y
    clc
    rts
@duplicate:
    lda #2
    sec
    rts
@disk:
    jmp console_disk_open

console_close_rom:
    jsr console_channel_find
    bcs @disk
    lda #0
    sta console_channels,y
    clc
    rts
@disk:
    jmp console_disk_close

console_chkout_rom:
    phy
    txa
    jsr console_channel_find
    bcs @missing
    lda console_devices,y
    ply
    cmp #3
    bne @not_output
    stz edit_write_selected
    stz dir_status
    lda #0
    clc
    rts
@missing:
    ply
    lda #3
    sec
    rts
@not_output:
    lda #7
    sec
    rts

console_chkin_rom:
    phy
    txa
    jsr console_channel_find
    bcs @disk
    lda console_devices,y
    ply
    bne @not_input
    stz dir_selected
    stz dir_status
    clc
    rts
@disk:
    ply
    jmp console_disk_chkin
@not_input:
    lda #6
    sec
    rts

; GETIN still returns a key immediately. CHRIN queues one edited line.
console_chrin_rom:
    lda dir_selected
    bne @disk
    phy
    lda $00
    pha
    stz $00
    lda console_input_length
    bne @emit
    stz console_input_pos
@key:
    jsr console_key_get
    cmp #0
    beq @key
    ldx console_input_length
    cmp #13
    beq @submit
    cmp #$14
    beq @erase
    cmp #$20
    bcc @key
    cpx #console_input_capacity
    bcs @key
    sta console_input_buffer,x
    inc console_input_length
    jsr console_key_echo
    bra @key
@erase:
    cpx #0
    beq @key
    dec console_input_length
    bra @key
@submit:
    sta console_input_buffer,x
    inc console_input_length
    jsr console_key_echo
@emit:
    ldx console_input_pos
    lda console_input_buffer,x
    inc console_input_pos
    cmp #13
    bne @done
    stz console_input_length
@done:
    stz dir_status
    tay
    pla
    sta $00
    tya
    ply
    ora #0
    clc
    rts
@disk:
    jmp console_disk_chrin

; A is retained on a miss so CLOSE can forward the original LFN.
console_channel_find:
    cmp #0
    beq @missing
    ldy #console_channel_count-1
@next:
    cmp console_channels,y
    beq @found
    dey
    bpl @next
@missing:
    sec
    rts
@found:
    clc
    rts

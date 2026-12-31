; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; A device-8 command can be sent after OPEN via CHKOUT/CHROUT.
; These bytes can live across KERNAL calls and do not share the SD cache.
command_output = $b663
command_length = $b664
command_reply = $b665
command_buffer = $b670
command_capacity = 80

.segment "CODE"
rom_gate command_finish, command_finish_session_rom, 12
rom_gate command_write, command_write_rom, 12

.segment "BANNEX"
rom_gate command_execute, directory_execute_command, 0

command_write_rom:
    ldx command_length
    cmp #13
    bne @append
    ; A CR can be the binary channel in TELL or a byte in POSITION.
    cpx #6
    bcs @carriage_return
    cpx #0
    beq @carriage_return
    ldx command_buffer
    cpx #'P'
    beq @binary
    cpx #'F'
    beq @fl_argument
    cpx #'T'
    bne @carriage_return
    ldx command_length
    cpx #1
    bne @carriage_return
    bra @binary
@fl_argument:
    cpx #2
    bne @carriage_return
    ldx command_buffer+1
    cpx #'L'
    bne @carriage_return
@binary:
    ldx command_length
@append:
    cpx #command_capacity
    beq @overflow
    bcs @done
    sta command_buffer,x
    inc command_length
@done:
    clc
    rts
@carriage_return:
    lda command_output
    pha
    jsr command_finish_rom
    pla
    sta command_output
    clc
    rts
@overflow:
    lda #$80
    sta command_length
    clc
    rts

command_finish_rom:
    phx
    phy
    stz command_output
    lda command_length
    beq @done
    bmi @syntax
    lda load_name_bank
    pha
    lda load_name_pointer
    pha
    lda load_name_pointer+1
    pha
    lda load_name_length
    pha
    stz load_name_bank
    lda #<command_buffer
    sta load_name_pointer
    lda #>command_buffer
    sta load_name_pointer+1
    lda command_length
    sta load_name_length
    jsr command_execute
    bcc @restore
    lda command_buffer
    and #$5f
    cmp #'C'
    bne :+
    lda #3
    bra @failed
:
    lda #1
@failed:
    sta command_reply
@restore:
    pla
    sta load_name_length
    pla
    sta load_name_pointer+1
    pla
    sta load_name_pointer
    pla
    sta load_name_bank
    bra @reset
@syntax:
    lda #2
@reply:
    sta command_reply
@reset:
    stz command_length
@done:
    ply
    plx
    clc
    rts

; Raw peripheral-bus output for the SD command channel.
device8_bus_state = $b667
device8_waiting = 1
device8_command = 2
device8_rejected = $ff
rom_gate device8_channel_output, kernal_chrout, 0

command_finish_session_rom:
    stz device8_bus_state
    jmp command_finish_rom

device8_listen_rom:
    pha
    jsr command_finish_session_rom
    pla
    cmp #8
    bne @absent
    lda fat_enabled
    beq @absent
    stz dir_status
    lda #device8_waiting
    sta device8_bus_state
    clc
    rts
@absent:
    lda #$80                  ; Device not present.
    sta dir_status
    lda #device8_rejected
    sta device8_bus_state
    sec
    rts

device8_second_rom:
    pha
    lda device8_bus_state
    cmp #device8_waiting
    bne @invalid
    pla
    cmp #$6f                  ; IEC DATA secondary 15.
    beq @select
    cmp #15                   ; Unencoded secondary accepted as well.
    bne device8_bad_secondary
@select:
    lda #device8_command
    sta device8_bus_state
    clc
    rts
@invalid:
    pla
    lda dir_status
    bne @error
    bra device8_bad_secondary
@error:
    sec
    rts

device8_bad_secondary:
    lda #$02                  ; Output channel unavailable.
    sta dir_status
    lda #device8_rejected
    sta device8_bus_state
    sec
    rts

device8_ciout_rom:
    phx
    ldx device8_bus_state
    beq @channel
    cpx #device8_command
    beq @write
    plx
    sec
    rts
@write:
    jsr command_write_rom
    plx
    rts
@channel:
    plx
    jmp device8_channel_output

device8_unlisten_rom:
    lda device8_bus_state
    stz device8_bus_state
    cmp #device8_command
    bne @done
    jmp command_finish_rom
@done:
    clc
    rts

; Command-channel input. Keep raw progress separate from CHKIN's cursor.
device8_talk_wait = 3
device8_status = 4
device8_cursor = $b668


device8_talk_rom:
    jsr device8_listen_rom       ; Same mount check and output flush.
    bcs @done
    lda #device8_talk_wait
    sta device8_bus_state
@done:
    rts

device8_tksa_rom:
    ; Compare the state without losing the requested secondary.
    pha
    lda device8_bus_state
    cmp #device8_talk_wait
    bne @invalid
    pla
    cmp #$6f
    beq @start
    cmp #15
    bne device8_bad_secondary
@start:
    stz device8_cursor
    lda #device8_status
    sta device8_bus_state
    clc
    rts
@invalid:
    pla
    lda dir_status
    beq device8_bad_secondary
    sec
    rts

device8_acptr_rom:
    lda device8_bus_state
    beq @channel
    cmp #device8_status
    bne @invalid
    lda dir_status
    bne @past_end
    lda basload_status_cursor
    pha
    lda device8_cursor
    sta basload_status_cursor
    jsr basload_status_read_rom
    ldx basload_status_cursor
    stx device8_cursor
    plx
    stx basload_status_cursor
    rts
@channel:
    jmp console_chrin_rom
@past_end:
    lda #$42
    sta dir_status
    bra @empty
@invalid:
    lda dir_status
    bne @empty
    jsr device8_bad_secondary
@empty:
    lda #0
    sec
    rts

device8_untalk_rom:
    stz device8_bus_state
    clc
    rts

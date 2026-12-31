; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; The two new public entries are also callable with the BASIC ROM mapped.
.segment "CLOSE_CLOCK"
    jmp close_all
    jmp clock_set
.segment "CODE"
rom_gate close_all, close_all_rom, 8
rom_gate clock_set, clock_set_rom, 8
.segment "BASIC_CLOSE_CLOCK"
    jmp basic_close_all
    jmp basic_clock_set
    jmp basic_clock_get
.segment "BASIC_DEVICE_GATES"
rom_gate basic_close_all, close_all_rom, 8
rom_gate basic_clock_set, clock_set_rom, 8
.segment "BASIC_CORE"
rom_gate basic_clock_get, clock_get_rom, 12

.segment "DOS_FILES"
rom_gate close_one, basload_close_dispatch_rom, 12
rom_gate rtc_read_one, single_read_rom, 12
rom_gate rtc_write_one, system_i2c_write_rom, 12

; A = device. The KERNAL channel state lives in RAM bank zero.
; R49 ends its search with A unchanged, X=$ff and carry set.
close_all_rom:
    cld
    pha
    lda $00
    pha
    stz $00
    phy
    tsx
    lda $0103,x
    cmp #8
    beq close_sd
    cmp #3
    beq close_console
    cmp #0
    jne close_unchanged
close_console:
    ldx #console_channel_count-1
    ldy #0
@loop:
    cmp console_devices,x
    bne @next
    pha
    lda console_channels,x
    beq @empty
    stz console_channels,x
    iny
@empty:
    pla
@next:
    dex
    bpl @loop
    cpy #0
    beq close_unchanged
    cmp #0
    bne close_count
    stz console_input_length
    stz console_input_pos
    bra close_count
close_sd:
    ; Retire parked first to avoid reloading it when closing the live
    ; reader. CLOSE handles stream publication and command completion.
    ldy #0
    lda basload_active
    beq @edit
    ldx #0
@slots:
    lda bas_file_lfn,x
    phx
    jsr close_if_open
    plx
    txa
    clc
    adc #bas_slot_size
    tax
    bne @slots
@edit:
    bit edit_charset
    bvc @normal
    lda edit_write_lfn
    jsr close_if_open
@normal:
    lda browse_lfn
    jsr close_if_open
    lda parked_lfn
    jsr close_if_open
    lda dir_open_file
    jsr close_if_open
    lda seq_lfn
    jsr close_if_open
    lda fat_cmd_lfn
    jsr close_if_open
    cpy #0
    beq close_unchanged
close_count:
    ply
    ldy #0
    ldx #console_channel_count-1
@remaining:
    lda console_channels,x
    beq :+
    iny
:
    dex
    bpl @remaining
    lda dir_open_file
    beq :+
    iny
:
    lda parked_lfn
    beq :+
    iny
:
    lda browse_lfn
    beq :+
    iny
:
    lda seq_lfn
    beq :+
    iny
:
    lda fat_cmd_lfn
    beq close_return
    iny
    bra close_return
close_unchanged:
    ply
close_return:
    pla
    sta $00
    pla
    ldx #$ff
    sec
    rts
close_if_open:
    cmp #0
    beq :+
    phy
    jsr close_one
    ply
    iny
:
    rts

; RTC at $6f. Input bytes in r0-r3 are binary. Write the seconds
; register last with the oscillator enabled. r3L is not implemented.
clock_set_rom:
    php
    sei
    cld
    ldx #$6f
    ldy #3
    jsr rtc_read_one
    bcs @failed
    and #$f8
    pha
    lda $09
    and #7
    tsx
    ora $0101,x
    plx
    ldx #$6f
    jsr rtc_write_one
    bcs @failed
    lda $02
    sec
    sbc #100
    ldy #6
    jsr clock_write_bcd
    bcs @failed
    lda $03
    ldy #5
    jsr clock_write_bcd
    bcs @failed
    lda $04
    ldy #4
    jsr clock_write_bcd
    bcs @failed
    lda $05
    ldy #2
    jsr clock_write_bcd
    bcs @failed
    lda $06
    dey
    jsr clock_write_bcd
    bcs @failed
    lda $07
    dey
    jsr clock_write_bcd
    bcs @failed
    plp
    lda #1
    clc
    rts
@failed:
    plp
    sec
    rts

clock_write_bcd:
    ; Keep the low two decimal digits including unsigned year wrap.
    cmp #100
    bcc @tens
    sbc #100
    bra clock_write_bcd
@tens:
    ldx #0
@divide:
    cmp #10
    bcc @pack
    sbc #10
    inx
    bra @divide
@pack:
    pha
    txa
    asl
    asl
    asl
    asl
    tsx
    ora $0101,x
    plx
    ldx #$6f
    cpy #0
    bne :+
    ora #$80
:
    jmp rtc_write_one

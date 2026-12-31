; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "FONTS"
uart_mcr = 4
uart_msr = 6
uart_scr = 7
uart_stride = 8
uart_dtr = $01
uart_loop = $10
uart_ri = $40
uart_found_lower = $01
uart_found_upper = $02
uart_found_midi = $04
uart_pair_midi = uart_found_lower|uart_found_upper|uart_found_midi

; Internal probe ABI, reusable by HELP or a terminal via a bank-6 gate.
; A: low address byte of a 16-byte pair in $9F60..$9FFF.
; Returns A = UART presence/class bits above. X/Y and N/Z/C are scratch.
; The caller's address pointer, interrupt mask, SCR and MCR are preserved.
expansion_uart_pair:
    cmp #$60
    bcc @none
    pha
    and #$0f
    bne @unaligned
    pla
    php
    sei
    pha
    lda save_src
    pha
    lda save_src+1
    pha
    tsx
    lda $0103,x
    sta save_src
    lda #$9f
    sta save_src+1
    ldy #uart_scr
    jsr uart_scratch_probe
    lda #0
    rol
    pha
    ldy #uart_stride+uart_scr
    jsr uart_scratch_probe
    pla
    bcc @restore
    ora #uart_found_upper
    cmp #uart_found_lower|uart_found_upper
    bne @restore
    jsr uart_midi_probe
@restore:
    tax
    pla
    sta save_src+1
    pla
    sta save_src
    pla
    plp
    txa
    rts
@unaligned:
    pla
@none:
    lda #0
    rts

; Carry set only if both scratch writes read back correctly.
uart_scratch_probe:
    lda (save_src),y
    pha
    lda #$55
    sta (save_src),y
    lda (save_src),y
    cmp #$55
    bne @absent
    lda #$aa
    sta (save_src),y
    lda (save_src),y
    cmp #$aa
    beq @restore
@absent:
    clc
@restore:
    pla
    sta (save_src),y
    rts

; TexElec dual-MIDI wiring routes each DTR to RI on the opposite UART.
; Exclude local loopback, verify low and high in both directions, then
; restore the modem outputs. No receive or transmit data register is used.
uart_midi_probe:
    ldy #uart_mcr
    lda (save_src),y
    pha
    and #$ff ^ (uart_dtr|uart_loop)
    sta (save_src),y
    ldy #uart_stride+uart_mcr
    lda (save_src),y
    pha
    and #$ff ^ (uart_dtr|uart_loop)
    sta (save_src),y

    ldx #uart_found_lower|uart_found_upper
    ldy #uart_stride+uart_msr
    jsr uart_ring
    bne @restore
    ldy #uart_mcr
    lda (save_src),y
    ora #uart_dtr
    sta (save_src),y
    ldy #uart_stride+uart_msr
    jsr uart_ring
    beq @restore

    ldy #uart_mcr
    lda (save_src),y
    and #$ff ^ uart_dtr
    sta (save_src),y
    ldy #uart_msr
    jsr uart_ring
    bne @restore
    ldy #uart_stride+uart_mcr
    lda (save_src),y
    ora #uart_dtr
    sta (save_src),y
    ldy #uart_msr
    jsr uart_ring
    beq @restore
    ldx #uart_pair_midi
@restore:
    pla
    ldy #uart_stride+uart_mcr
    sta (save_src),y
    pla
    ldy #uart_mcr
    sta (save_src),y
    txa
    rts

uart_ring:
    lda (save_src),y
    and #uart_ri
    rts

; Report all matching pairs in the expansion windows. An unmatched UART
; has a serial register interface, regardless of the board behind it.
help_uart_seen = save_scratch
help_uart_base = save_scratch+1
help_uart_bits = save_scratch+2
help_uart_report:
    stz help_uart_seen
    lda #$60
    sta help_uart_base
@pair:
    lda help_uart_base
    jsr expansion_uart_pair
    cmp #uart_pair_midi
    beq @midi
    cmp #0
    beq @next
    sta help_uart_bits
    lda #1
    tsb help_uart_seen
    lda help_uart_bits
    and #uart_found_lower
    beq @upper
    panel_text help_serial_uart
    lda help_uart_base
    jsr help_uart_address
    jsr help_uart_cr
@upper:
    lda help_uart_bits
    and #uart_found_upper
    beq @next
    panel_text help_serial_uart
    lda help_uart_base
    ora #uart_stride
    jsr help_uart_address
    jsr help_uart_cr
    bra @next
@midi:
    lda #2
    tsb help_uart_seen
    panel_text help_midi_uart
    lda help_uart_base
    jsr help_uart_address
    lda #'/'
    jsr panel_console_putc
    lda help_uart_base
    ora #uart_stride
    jsr help_uart_address
    jsr help_uart_cr
@next:
    lda help_uart_base
    clc
    adc #16
    sta help_uart_base
    bcc @pair
    lda help_uart_seen
    and #1
    bne @check_midi
    panel_text help_serial_uart
    panel_text help_card_none
    jsr help_uart_cr
@check_midi:
    lda help_uart_seen
    and #2
    bne @done
    panel_text help_midi_uart
    panel_text help_card_none
    jsr help_uart_cr
@done:
    clc
    rts

help_uart_address:
    pha
    panel_text help_uart_prefix
    pla
    jmp panel_hex
help_uart_cr:
    lda #13
    jmp panel_console_putc

help_serial_uart: help_info_label "SERIAL UART:"
    .byte 0
help_midi_uart: help_info_label "MIDI CARD:"
    .byte 0
help_card_none: .asciiz "NONE"
help_uart_prefix: .asciiz "$9F"

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "I2C_WRITE_JUMP"
    jmp kernal_i2c_write

.segment "I2C_WRITE_GATE"
rom_gate kernal_i2c_write, system_i2c_write_rom, 12

.segment "BANNEX"
; Public byte write. X is the seven-bit device address, Y the device
; register, and A the data. Mask IRQ for the entire bus transaction.
; Every address/register/data NACK takes the common STOP path.
system_i2c_write_rom:
    php
    sei
    phx
    phy
    pha
    txa
    asl
    sta system_i2c_address
    sty system_i2c_register
    jsr i2c_start
    lda system_i2c_address
    jsr i2c_send
    bcs @discard_data
    lda system_i2c_register
    jsr i2c_send
    bcs @discard_data
    pla
    jsr i2c_send
    bra @stop
@discard_data:
    pla
@stop:
    ; Save ACK/NACK across STOP. After restoring the caller's processor
    ; status, LSR puts the bus result back in carry.
    php
    jsr i2c_stop
    plp
    lda #0
    rol
    ply
    plx
    plp
    lsr
    rts

.segment "I2C_BATCH_JUMPS"
    jmp public_i2c_batch_read
    jmp public_i2c_batch_write
.segment "I2C_READ_JUMP"
    jmp public_i2c_read

.segment "CODE"
rom_gate public_i2c_read, single_read_rom, 12
rom_gate public_i2c_batch_read, batch_read_rom, 12
rom_gate public_i2c_batch_write, batch_write_rom, 12
rom_gate basic_i2c_peek, peek_i2c_rom, 2

.segment "BANNEX"
; The private byte reader expects the eight-bit write address. Reject
; a public address with bit 7 already set before calling it.
single_read_rom:
    phx
    phy
    txa
    asl
    bcs @done
    jsr system_i2c_read_rom
@done:
    ply
    plx
    rts

; Keep caller RAM mapped. Save r0/r1 and incoming carry on the stack.
; Interrupts are masked for one transaction, as in the single-byte writer.
.macro batch_transfer reading
    php
    sei
    cld
    phx
    .repeat 4, i
        lda $02+i
        pha
    .endrepeat
    .if !reading
        stz $06
        stz $07
    .endif
    lda $04
    ora $05
    beq @success
    txa
    asl
    bcs @failure
    .if reading
        ora #1
    .endif
    pha
    jsr i2c_start
    pla
    jsr i2c_send
    bcs @nack
@next:
    lda $04
    bne :+
    dec $05
:
    dec $04
    .if reading
        lda $04
        ora $05
        cmp #1
        ; ACK all but the last byte.
        bcc @last
        clc
        jsr i2c_receive_byte
        bra @store
@last:
        jsr i2c_receive
@store:
        sta ($02)
    .else
        lda ($02)
        jsr i2c_send
        bcs @nack
        inc $06
        bne :+
        inc $07
:
    .endif
    lda $04
    ora $05
    beq @stop
    ; Incoming carry selects a fixed CPU-side address for an I/O data port.
    ; The loop tests it from the saved processor status on the stack.
    tsx
    lda $0106,x
    and #1
    bne @next
    inc $02
    bne @next
    inc $03
    bra @next
@stop:
    jsr i2c_stop
@success:
    ldy #0
    bra @restore
@nack:
    jsr i2c_stop
@failure:
    ldy #1
@restore:
    .repeat 4, i
        pla
        sta $05-i
    .endrepeat
    plx
    plp
    cpy #1
    rts
.endmacro
batch_read_rom:
    batch_transfer 1
batch_write_rom:
    batch_transfer 0

.include "basic-io.s"

; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "FAT_CORE"

SPI_DATA = $9f3e
SPI_CTRL = $9f3f
SPI_CTRL_SELECT = $01
SPI_CTRL_SLOW = $02
SPI_CTRL_AUTO_TX = $04
sd_burst_flags = $acf2
DATA_TOKEN = $fe

ZP_LBA_LOW = $80
ZP_LBA_HIGH = $81
SD_LBA_EXT = $b466
SD_BUFFER = $b900 ; System RAM bank 0
SD_BUFFER_END = SD_BUFFER + $200
sd_mode = $82
sd_attempts = $83

; Packet table: command, argument in wire order, CRC and end bit.
sd_packets:
sd_cmd0 = * - sd_packets
    .byte $40, $00, $00, $00, $00, $95
sd_cmd8 = * - sd_packets
    .byte $48, $00, $00, $01, $aa, $87
sd_cmd55 = * - sd_packets
    .byte $77, $00, $00, $00, $00, $01
sd_acmd41 = * - sd_packets
    .byte $69, $40, $00, $00, $00, $01
sd_cmd58 = * - sd_packets
    .byte $7a, $00, $00, $00, $00, $01

sd_init_rom:
    lda #SPI_CTRL_SLOW
    sta sd_mode
    sta SPI_CTRL
    ldx #10
@startup_clocks:
    jsr sd_read_byte
    dex
    bne @startup_clocks

    ldx #sd_cmd0
    jsr sd_send_cmd
    cmp #1
    bne @fail
    ldx #sd_cmd8
    jsr sd_send_cmd
    cmp #1
    bne @fail
    jsr sd_read_byte
    jsr sd_read_byte
    jsr sd_read_byte
    cmp #1
    bne @fail
    jsr sd_read_byte
    cmp #$aa
    bne @fail

    lda #100
    sta sd_attempts
@initialize:
    ldx #sd_cmd55
    jsr sd_send_cmd
    cmp #2
    bcs @fail
    ldx #sd_acmd41
    jsr sd_send_cmd
    cmp #0
    beq @initialized
    cmp #1
    bne @fail
    dec sd_attempts
    bne @initialize
    bra @fail

@initialized:
    ldx #sd_cmd58
    jsr sd_send_cmd
    cmp #0
    bne @fail
    jsr sd_read_byte
    ; Require both power-up complete and block-addressing bits.
    and #$c0
    cmp #$c0
    bne @fail
    ldx #3
@ocr:
    jsr sd_read_byte
    dex
    bne @ocr
    jsr sd_release
    stz sd_mode
    stz SPI_CTRL
    clc
    rts
@fail:
    jsr sd_release
    sec
    rts

sd_read_rom:
    stz SD_LBA_EXT
    stz SD_LBA_EXT+1
sd_read_wide_rom:
    jsr sd_begin_read
    bcc :+
    rts
:
    lda sd_burst_flags
    and #1
    bne sd_read_auto_rom
    ; Feed one byte ahead while storing the previous result. Each data
    ; register read waits for BUSY to clear, including the first CRC byte.
    ldx #$ff
    stx SPI_DATA
    ldy #0
@first:
    bit SPI_CTRL
    bmi @first
    lda SPI_DATA
    stx SPI_DATA
    sta SD_BUFFER,y
    iny
    bne @first
@second:
    bit SPI_CTRL
    bmi @second
    lda SPI_DATA
    stx SPI_DATA
    sta SD_BUFFER+$100,y
    iny
    bne @second
@crc:
    bit SPI_CTRL
    bmi @crc
    lda SPI_DATA
    jmp sd_finish_last_crc
sd_read_auto_rom:
    lda sd_mode
    ora #SPI_CTRL_SELECT|SPI_CTRL_AUTO_TX
    sta SPI_CTRL
    lda #$ff
    sta SPI_DATA
    ldy #0
    ; Fixed addresses remove all index and loop overhead. Still wait
    ; before every receive, including on slower cards or faster CPUs.
sd_auto_payload:
    .repeat 512, offset
:
        bit SPI_CTRL
        bmi :-
        lda SPI_DATA
        sta SD_BUFFER+offset
    .endrepeat
sd_auto_payload_end:
    ; The last read started the first CRC transfer. Disable automatic
    ; transmission before receiving it, then consume the second CRC.
    lda sd_mode
    ora #SPI_CTRL_SELECT
    sta SPI_CTRL
@crc:
    bit SPI_CTRL
    bmi @crc
    lda SPI_DATA
    bra sd_finish_last_crc

sd_finish_read:
    jsr sd_read_byte
sd_finish_last_crc:
    jsr sd_read_byte
    jsr sd_release
    clc
    rts

sd_begin_read:
    lda #$51
    jsr sd_lba_command
    cmp #0
    bne sd_read_fail
    ldy #0
    ldx #16
@token:
    jsr sd_read_byte
    cmp #DATA_TOKEN
    beq sd_read_ready
    cmp #$ff
    bne sd_read_fail
    dey
    bne @token
    dex
    bne @token
sd_read_fail:
    jsr sd_release
    sec
    rts
sd_read_ready:
    clc
    rts

; CMD24 writes the 512-byte sector buffer in system RAM bank 0 to the selected SDHC LBA.
; The caller owns partition validation and all filesystem metadata.
sd_write_wide_rom:
    ; Any write can change allocation. Never reuse a count after it.
    stz fat_kib_valid
    lda #$58
    jsr sd_lba_command
    cmp #0
    bne @fail
    jsr sd_read_byte
    lda #DATA_TOKEN
    jsr sd_transfer
    lda sd_burst_flags
    and #2
    bne @fast
    ldy #0
@first:
    lda SD_BUFFER,y
    jsr sd_transfer
    iny
    bne @first
@second:
    lda SD_BUFFER+$100,y
    jsr sd_transfer
    iny
    bne @second
    bra @crc
@fast:
    ldy #0
@fast_first:
    lda SD_BUFFER,y
    sta SPI_DATA
@wait_first:
    bit SPI_CTRL
    bmi @wait_first
    iny
    bne @fast_first
@fast_second:
    lda SD_BUFFER+$100,y
    sta SPI_DATA
@wait_second:
    bit SPI_CTRL
    bmi @wait_second
    iny
    bne @fast_second
@crc:
    ; CRC is disabled in the SPI initialization used by this driver.
    jsr sd_read_byte
    jsr sd_read_byte
    ldy #0
    ldx #0
@response:
    jsr sd_read_byte
    cmp #$ff
    beq @reread
    and #$1f
    cmp #$0b
    beq @fail
    cmp #$0d
    beq @fail
    dey
    bne @response
    dex
    bne @response
@fail:
    jsr sd_release
    sec
    rts
@reread:
    ; Compare streaming readback with the intact sector buffer.
    jsr sd_begin_read
    bcs @done
    ldy #0
@verify_first:
    jsr sd_read_byte
    cmp SD_BUFFER,y
    bne @verify_failed
    iny
    bne @verify_first
@verify_second:
    jsr sd_read_byte
    cmp SD_BUFFER+$100,y
    bne @verify_failed
    iny
    bne @verify_second
    jmp sd_finish_read
@verify_failed:
    jmp sd_read_fail
@done:
    rts

sd_lba_command:
    pha
    jsr sd_select
    pla
    jsr sd_transfer
    lda SD_LBA_EXT+1
    jsr sd_transfer
    lda SD_LBA_EXT
    jsr sd_transfer
    lda ZP_LBA_HIGH
    jsr sd_transfer
    lda ZP_LBA_LOW
    jsr sd_transfer
    lda #$01
    jsr sd_transfer
    jmp sd_wait_r1

sd_send_cmd:
    jsr sd_select
    ldy #6
@packet:
    lda sd_packets,x
    jsr sd_transfer
    inx
    dey
    bne @packet
    ; Fall through to R1 polling, leaving chip select asserted.

sd_wait_r1:
    ldx #32
@poll:
    jsr sd_read_byte
    bpl @done
    dex
    bne @poll
@done:
    rts

sd_select:
    jsr sd_release
    lda sd_mode
    ora #SPI_CTRL_SELECT
    sta SPI_CTRL
    bra sd_read_byte

sd_release:
    lda sd_mode
    sta SPI_CTRL

sd_read_byte:
    lda #$ff
sd_transfer:
    sta SPI_DATA
@busy:
    bit SPI_CTRL
    bmi @busy
    lda SPI_DATA
    rts

.segment "CODE"

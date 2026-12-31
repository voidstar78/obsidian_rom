; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BANNEX"

system_bank = $025e
system_base = $025f
system_saved = $0260
system_limit = $b719
system_register = $b71a
system_device = $b71b

; Probe the three expansion boundaries, restoring the bank and test bytes.
; A value of zero in X denotes all 256 banks.
system_ram_banks_rom:
    lda $00
    sta system_bank
    stz $00
    stz ext_mirror
    lda $a000
    sta system_base
    ldx #64
@probe:
    stx $00
    lda $a000
    sta system_saved
    lda system_base
    eor #$ff
    sta $a000
    cmp $a000
    bne @end
    stz $00
    lda system_base
    cmp $a000
    bne @alias
    stx $00
    lda system_saved
    sta $a000
    txa
    clc
    adc #64
    tax
    bne @probe
    bra @finish
@alias:
    cpx #64
    bne :+
    inc ext_mirror
:
    lda system_base
    sta $a000
    bra @finish
@end:
    lda system_saved
    sta $a000
@finish:
    lda system_bank
    sta $00
    rts


system_ym_id = $acf4      ; 0 untested, 1 YM2151, 2 YM2164, 3 unknown
system_ym_ticks = $acf5

; Convert the cached count of eight-KiB banks to a 16-bit KiB count.
system_ram_kib_rom:
    lda basic_mem_banks
    stz num_value+1
    bne :+
    inc num_value+1
:
    sta num_value
    .repeat 3
        asl num_value
        rol num_value+1
    .endrepeat
    rts

; Configured LoRAM capacity. FRE(0) reports currently available bytes.
system_loram_capacity_rom:
    sec
    lda basic_memtop
    sbc #<basic_program_start
    sta num_value
    lda basic_memtop+1
    sbc #>basic_program_start
    sta num_value+1
    rts

; XBA is $EB on 65C816 and a one-byte NOP on the target 65C02.
; The two samples distinguish them while preserving the 816's B byte.
system_cpu_rom:
    lda #0
    .byte $eb
    pha
    lda #1
    .byte $eb
    beq @c816
    pla
    lda #0
    rts
@c816:
    pla
    .byte $eb
    lda #1
    rts


system_ym_rom:
    lda system_ym_id
    bne @return
    ; The timers are write-only. Defer if either timer has flagged.
    lda $9f41
    and #3
    beq @probe
    lda #3
    rts
@probe:
    php
    sei
    jsr system_ym_probe
    plp
    lda system_ym_id
@return:
    rts

; Probe once on demand. Timer A
; expires every 32,768 YM clocks. With B=$7c, B expires after 4.125 A
; periods on YM2151 and 8.25 on YM2164. The expected A counts are 4/8.
system_ym_probe:
    lda #3
    sta system_ym_id
    stz system_ym_ticks
    ldx #$14
    lda #$30
    jsr system_ym_write
    bcs @stop
    ldx #$10
    lda #$80
    jsr system_ym_write
    bcs @stop
    ldx #$11
    lda #0
    jsr system_ym_write
    bcs @stop
    ldx #$12
    lda #$7c
    jsr system_ym_write
    bcs @stop
    ldx #$14
    lda #$0f
    jsr system_ym_write
    bcs @stop
@restart_wait:
    ldx #0
    ldy #0
@poll:
    lda $9f41
    lsr
    lsr
    bcs @finished
    lda $9f41
    and #1
    bne @tick
    dex
    bne @poll
    dey
    bne @poll
    bra @stop
@tick:
    inc system_ym_ticks
    lda system_ym_ticks
    cmp #12
    bcs @stop
    ldx #$14
    lda #$1f
    jsr system_ym_write
    bcc @restart_wait
    bra @stop
@finished:
    lda system_ym_ticks
    cmp #4
    bne :+
    lda #1
    sta system_ym_id
    bra @stop
:
    cmp #8
    bne @stop
    lda #2
    sta system_ym_id
@stop:
    ldx #$14
    lda #$30
    jmp system_ym_write

; Bounded wait prevents a missing chip or a stuck bus from hanging boot.
system_ym_write:
    ldy #0
@busy:
    bit $9f41
    bpl @write
    dey
    bne @busy
    sec
    rts
@write:
    stx $9f40
    sta $9f41
    clc
    rts

